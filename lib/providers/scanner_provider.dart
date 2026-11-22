// lib/providers/scanner_provider.dart
// Manages scan results from the paired desktop POS.

import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/product.dart';
import '../models/ws_message.dart';
import '../services/websocket_service.dart';

enum ScanResult { found, notFound, disconnected, none, shiftClosed, error }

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
  LastScanInfo? _lastScan;
  bool _isProcessing = false;

  StreamSubscription<WsMessage>? _msgSub;

  ScannerProvider({required WebSocketService ws}) : _ws = ws {
    _msgSub = _ws.messageStream.listen(_onMessage);
  }

  LastScanInfo? get lastScan => _lastScan;
  bool get isProcessing => _isProcessing;

  // ── Scan Entry Point ─────────────────────────────────────────────────────

  /// Called when the camera detects a barcode.
  Future<void> processScan(String barcode, {int qty = 1, String? batchNo, int looseQty = 0}) async {
    if (_isProcessing) return;
    _isProcessing = true;
    notifyListeners();

    try {
      if (!_ws.isConnected) {
        _lastScan = LastScanInfo(
          barcode: barcode,
          result: ScanResult.disconnected,
          qty: qty,
          errorMessage:
              'Desktop POS is not connected. Connect to the POS before scanning.',
        );
        notifyListeners();
        _scheduleClear();
        return;
      }

      // Scans are accepted only while the desktop POS is connected.
      _ws.sendScan(barcode, qty, batchNo: batchNo, looseQty: looseQty);
      // Result will arrive via ITEM_FOUND / ITEM_NOT_FOUND message.
    } finally {
      _isProcessing = false;
      notifyListeners();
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

  @override
  void dispose() {
    _msgSub?.cancel();
    super.dispose();
  }
}
