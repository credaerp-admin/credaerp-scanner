// lib/providers/scanner_provider.dart
// Manages scan results and the pending scan queue display.

import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/product.dart';
import '../models/ws_message.dart';
import '../services/database_service.dart';
import '../services/websocket_service.dart';

enum ScanResult { found, notFound, queued, none, shiftClosed, error }

class LastScanInfo {
  final String barcode;
  final Product? product;
  final ScanResult result;
  final int qty;
  final String? errorMessage;

  const LastScanInfo({
    required this.barcode,
    this.product,
    required this.result,
    required this.qty,
    this.errorMessage,
  });
}

class ScannerProvider extends ChangeNotifier {
  final WebSocketService _ws;
  final DatabaseService _db;

  LastScanInfo? _lastScan;
  int _pendingScanCount = 0;
  bool _isProcessing = false;

  StreamSubscription<WsMessage>? _msgSub;

  ScannerProvider({required WebSocketService ws, required DatabaseService db})
      : _ws = ws,
        _db = db {
    _msgSub = _ws.messageStream.listen(_onMessage);
    _loadPendingCount();
  }

  LastScanInfo? get lastScan => _lastScan;
  int get pendingScanCount => _pendingScanCount;
  bool get isProcessing => _isProcessing;

  // ── Scan Entry Point ─────────────────────────────────────────────────────

  /// Called when the camera detects a barcode.
  Future<void> processScan(String barcode, {int qty = 1, String? batchNo}) async {
    if (_isProcessing) return;
    _isProcessing = true;
    notifyListeners();

    try {
      if (_ws.isConnected) {
        // Online: send to desktop immediately
        _ws.sendScan(barcode, qty, batchNo: batchNo);
        // Result will arrive via ITEM_FOUND / ITEM_NOT_FOUND message
      } else {
        // Offline: look up locally and queue
        final product = await _db.getProductByBarcode(barcode);
        await _db.queueScan(barcode, qty);
        _pendingScanCount = await _db.getPendingScanCount();

        _lastScan = LastScanInfo(
          barcode: barcode,
          product: product,
          result: ScanResult.queued,
          qty: qty,
        );
        notifyListeners();
      }
    } finally {
      _isProcessing = false;
    }
  }

  Timer? _clearTimer;

  void _onMessage(WsMessage msg) {
    switch (msg.type) {
      case WsMessageType.itemFound:
        _lastScan = LastScanInfo(
          barcode: msg.getString('barcode') ?? '',
          product: Product(
            barcode: msg.getString('barcode') ?? '',
            name: msg.getString('itemName') ?? 'Unknown',
            mrp: msg.getDouble('mrp') ?? 0.0,
            taxPercent: 0.0,
          ),
          result: ScanResult.found,
          qty: (msg.payload['qty'] as num?)?.toInt() ?? 1,
        );
        _scheduleClear();
        notifyListeners();
      case WsMessageType.itemNotFound:
        _lastScan = LastScanInfo(
          barcode: msg.getString('barcode') ?? '',
          result: ScanResult.notFound,
          qty: 1,
        );
        _scheduleClear();
        notifyListeners();
      case WsMessageType.shiftClosed:
        _lastScan = const LastScanInfo(
          barcode: '',
          result: ScanResult.shiftClosed,
          qty: 0,
        );
        _scheduleClear();
        notifyListeners();
      case WsMessageType.error:
        _lastScan = LastScanInfo(
          barcode: '',
          result: ScanResult.error,
          qty: 0,
          errorMessage: msg.getString('message') ?? 'Unknown error',
        );
        _scheduleClear();
        notifyListeners();
      default:
        break;
    }
  }

  void _scheduleClear() {
    _clearTimer?.cancel();
    _clearTimer = Timer(const Duration(seconds: 2), clearLastScan);
  }

  void clearLastScan() {
    _lastScan = null;
    notifyListeners();
  }

  Future<void> _loadPendingCount() async {
    _pendingScanCount = await _db.getPendingScanCount();
    notifyListeners();
  }

  Future<void> refreshPendingCount() => _loadPendingCount();

  @override
  void dispose() {
    _msgSub?.cancel();
    super.dispose();
  }
}
