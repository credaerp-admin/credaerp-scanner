// lib/providers/connection_provider.dart
// Manages WebSocket connection state and reconnects.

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
  bool _businessAssistantEnabled = false;

  // Role-based access control — least-privilege defaults until PAIR_OK received
  String _userRole = 'CASHIER';
  String _username = '';
  bool _canViewReports = false;
  bool _canViewProfits = false;
  bool _canViewPurchases = false;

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
  bool get businessAssistantEnabled => _businessAssistantEnabled;
  WebSocketService get ws => _wsService;

  /// Role of the currently logged-in desktop user (e.g. "CASHIER", "MANAGER").
  String get userRole => _userRole;

  /// Username of the currently logged-in desktop user.
  String get username => _username;

  /// True when the desktop session allows access to audit reports.
  bool get canViewReports => _canViewReports;

  /// True when the desktop session allows viewing profit/margin data.
  bool get canViewProfits => _canViewProfits;

  /// True when the desktop session allows viewing purchase/supplier data.
  bool get canViewPurchases => _canViewPurchases;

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
    _resetRoleToLeastPrivilege();
    notifyListeners();
  }

  // ── Message Handling ──────────────────────────────────────────────────────

  void _onMessage(WsMessage msg) {
    if (msg.type == WsMessageType.pairOk) {
      _businessAssistantEnabled = msg.payload['businessAssistantEnabled'] == true;
      _applyRolePayload(msg.payload);
      notifyListeners();
    } else if (msg.type == WsMessageType.sessionUpdate) {
      // Desktop user logged in or out while mobile is paired
      _applyRolePayload(msg.payload);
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

  /// Parse role and permission booleans from a PAIR_OK or SESSION_UPDATE payload.
  void _applyRolePayload(Map<String, dynamic> payload) {
    _userRole = (payload['userRole'] as String? ?? 'CASHIER').toUpperCase();
    _username = payload['username'] as String? ?? '';
    _canViewReports = payload['canViewReports'] == true;
    _canViewProfits = payload['canViewProfits'] == true;
    _canViewPurchases = payload['canViewPurchases'] == true;
  }

  /// Reset all role-dependent flags to least-privilege (CASHIER equivalent).
  void _resetRoleToLeastPrivilege() {
    _userRole = 'CASHIER';
    _username = '';
    _canViewReports = false;
    _canViewProfits = false;
    _canViewPurchases = false;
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
                'packSize': int.tryParse(m['packSize']?.toString() ?? '') ??
                    int.tryParse(m['packCount']?.toString() ?? '') ??
                    0,
                'allowLooseSale': m['allowLooseSale'] ?? m['allow_loose_sale'],
                'packingDisplay': m['packingDisplay'] ?? m['packing_display'] ?? '',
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
    if (!_wsService.isConnected) {
      _businessAssistantEnabled = false;
      _resetRoleToLeastPrivilege();
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _wsService.removeListener(_onWsStateChange);
    _msgSub?.cancel();
    super.dispose();
  }
}
