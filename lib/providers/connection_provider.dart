// lib/providers/connection_provider.dart
// Manages WebSocket connection state, reconnects, and pending scan sync.

import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/websocket_service.dart';
import '../services/database_service.dart';
import '../models/ws_message.dart';

class ConnectionProvider extends ChangeNotifier {
  final WebSocketService _wsService;
  WebSocketService get wsService => _wsService;
  final DatabaseService _dbService;

  StreamSubscription<WsMessage>? _msgSub;
  String? _lastError;
  bool _isSyncingPending = false;
  bool _businessAssistantEnabled = false;

  static const String _prefHost = 'scanner_host';
  static const String _prefPort = 'scanner_port';
  static const String _prefPin = 'scanner_pin';
  static const String _prefDeviceId = 'scanner_device_id';

  ConnectionProvider({
    required WebSocketService wsService,
    required DatabaseService dbService,
  })  : _wsService = wsService,
        _dbService = dbService {
    _wsService.addListener(_onWsStateChange);
    _msgSub = _wsService.messageStream.listen(_onMessage);
    _initDeviceId();
  }

  // ── Accessors ─────────────────────────────────────────────────────────────

  ConnectionState get state => _wsService.state;
  bool get isConnected => _wsService.isConnected;
  bool get isConnecting => _wsService.isConnecting;
  String? get lastError => _lastError;
  bool get isSyncingPending => _isSyncingPending;
  bool get businessAssistantEnabled => _businessAssistantEnabled;
  WebSocketService get ws => _wsService;

  // ── Init ──────────────────────────────────────────────────────────────────

  Future<void> _initDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    if (!prefs.containsKey(_prefDeviceId)) {
      // Generate stable device ID based on platform
      final id =
          'flutter-${Platform.operatingSystem}-${DateTime.now().millisecondsSinceEpoch}';
      await prefs.setString(_prefDeviceId, id);
    }
  }

  /// Attempts to reconnect using saved credentials.
  Future<bool> reconnectSaved() async {
    final prefs = await SharedPreferences.getInstance();
    final host = prefs.getString(_prefHost);
    final port = prefs.getInt(_prefPort) ?? 9090;
    final pin = prefs.getString(_prefPin);
    final deviceId =
        prefs.getString(_prefDeviceId) ?? 'flutter-unknown';

    if (host == null || pin == null) return false;

    await connect(host: host, port: port, pin: pin, deviceId: deviceId);
    return true;
  }

  Future<void> connect({
    required String host,
    required int port,
    required String pin,
    required String deviceId,
  }) async {
    _lastError = null;
    // Save credentials
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefHost, host);
    await prefs.setInt(_prefPort, port);
    await prefs.setString(_prefPin, pin);
    await prefs.setString(_prefDeviceId, deviceId);

    await _wsService.connect(
      host: host,
      port: port,
      pin: pin,
      deviceId: deviceId,
    );
    notifyListeners();
  }

  void disconnect() {
    _wsService.disconnect();
    _businessAssistantEnabled = false;
    notifyListeners();
  }

  // ── Message Handling ──────────────────────────────────────────────────────

  void _onMessage(WsMessage msg) {
    if (msg.type == WsMessageType.pairOk) {
      _businessAssistantEnabled = msg.payload['businessAssistantEnabled'] == true;
      notifyListeners();
    } else if (msg.type == WsMessageType.pairRejected) {
      _lastError = msg.getString('reason') ?? 'Pairing rejected';
      notifyListeners();
    } else if (msg.type == WsMessageType.kicked) {
      _lastError = '🚫 ${msg.getString('reason') ?? 'Disconnected by operator'}';
      notifyListeners();
    } else if (msg.type == WsMessageType.chatResult &&
        msg.getString('intent') == 'premium_required') {
      // The desktop is authoritative if a license changes while this device
      // is already paired.
      _businessAssistantEnabled = false;
      notifyListeners();
    } else if (msg.rawType == 'CATALOG_INVALIDATED') {
      // Desktop item create/update/archive invalidates the previous mobile
      // snapshot. Request a complete replacement so deleted items disappear.
      _wsService.sendMessage({'type': 'REQUEST_CATALOG'});
    } else if (msg.type == WsMessageType.catalogSync) {
      // Save catalog items to local SQLite so offline search works
      _saveCatalog(msg);
    }
  }

  Future<void> _saveCatalog(WsMessage msg) async {
    try {
      final items = msg.getList('items');
      if (items == null) return;

      final products = items
          .whereType<Map<String, dynamic>>()
          .map((m) => {
                'barcode': (m['barcode'] as String? ?? '').isNotEmpty
                    ? m['barcode'] as String
                    : null,
                'name': m['name'] as String? ?? '',
                'mrp': double.tryParse(m['mrp']?.toString() ?? '0') ?? 0.0,
                'taxPercent':
                    double.tryParse(m['taxPercent']?.toString() ?? '0') ?? 0.0,
                'unitCode': m['unitCode'] as String? ?? '',
                'category': m['category'] as String? ?? '',
                'availableNetQty': m['availableNetQty'] ?? m['currentStock'] ?? 0,
              })
          .where((p) => p['barcode'] != null)
          .toList();

      await _dbService.bulkInsertProducts(products);
      debugPrint('[ConnectionProvider] Catalog saved: ${products.length} items');
    } catch (e) {
      debugPrint('[ConnectionProvider] Error saving catalog: $e');
    }
  }

  void _onWsStateChange() {
    if (!_wsService.isConnected) _businessAssistantEnabled = false;
    if (_wsService.isConnected) {
      _syncPendingScans();
    }
    notifyListeners();
  }

  // ── Pending Scan Sync ────────────────────────────────────────────────────

  /// When reconnected, flush the pending scan queue to the desktop.
  Future<void> _syncPendingScans() async {
    if (_isSyncingPending) return;
    _isSyncingPending = true;
    notifyListeners();

    try {
      final pending = await _dbService.getPendingScans();
      if (pending.isEmpty) return;

      debugPrint('[ConnectionProvider] Syncing ${pending.length} pending scans');

      for (final scan in pending) {
        if (!_wsService.isConnected) break;
        _wsService.sendScan(scan.barcode, scan.qty);
        // Small delay between scans to avoid overwhelming the server
        await Future.delayed(const Duration(milliseconds: 200));
        await _dbService.markScanSynced(scan.id!);
      }

      debugPrint('[ConnectionProvider] Pending scans synced');
    } catch (e) {
      debugPrint('[ConnectionProvider] Error syncing pending scans: $e');
    } finally {
      _isSyncingPending = false;
      notifyListeners();
    }
  }

  Future<int> getPendingScanCount() => _dbService.getPendingScanCount();

  @override
  void dispose() {
    _wsService.removeListener(_onWsStateChange);
    _msgSub?.cancel();
    super.dispose();
  }
}
