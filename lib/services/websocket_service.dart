// lib/services/websocket_service.dart
// WebSocket client for LAN communication with the CredaERP desktop app.
// Handles connection, authentication (PIN), auto-reconnect, and message streaming.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../models/ws_message.dart';

enum ConnectionState {
  disconnected,
  connecting,
  pairing,
  connected,
}

class WebSocketService extends ChangeNotifier {
  static const int scannerProtocolVersion = 2;
  WebSocket? _socket;
  Timer? _reconnectTimer;
  Timer? _pingTimer;

  ConnectionState _state = ConnectionState.disconnected;
  String? _host;
  int _port = 9090;
  String? _pin;
  String? _deviceId;
  String _deviceName = 'CredaERP Scanner';
  bool _secure = false;

  int _reconnectAttempts = 0;
  static const int _maxReconnectAttempts = 10;

  // Public stream of inbound messages from desktop
  final StreamController<WsMessage> _messageController =
      StreamController<WsMessage>.broadcast();
  Stream<WsMessage> get messageStream => _messageController.stream;

  ConnectionState get state => _state;
  bool get isConnected => _state == ConnectionState.connected;
  bool get isConnecting =>
      _state == ConnectionState.connecting || _state == ConnectionState.pairing;
  String? get host => _host;
  int get port => _port;

  static String? protocolMismatchReason(Map<String, dynamic> payload) {
    final serverProtocol = payload['protocolVersion'];
    if (serverProtocol is num &&
        serverProtocol.toInt() != scannerProtocolVersion) {
      return 'Scanner app is incompatible with this desktop. Update the mobile app and retry.';
    }
    return null;
  }

  // ── Connection ────────────────────────────────────────────────────────────

  Future<void> connect({
    required String host,
    required int port,
    required String pin,
    required String deviceId,
    String? deviceName,
    bool secure = false,
  }) async {
    _host = host;
    _port = port;
    _pin = pin;
    _deviceId = deviceId;
    _deviceName = deviceName ?? 'CredaERP Scanner';
    _secure = secure;
    _reconnectAttempts = 0;

    await _doConnect();
  }

  Future<void> _doConnect() async {
    if (_host == null || _pin == null) return;

    _setState(ConnectionState.connecting);
    _cancelTimers();

    try {
      final uri = '${_secure ? 'wss' : 'ws'}://$_host:$_port';
      debugPrint('[WS] Connecting to $uri');

      _socket = await WebSocket.connect(uri).timeout(
        const Duration(seconds: 8),
        onTimeout: () => throw TimeoutException('Connection timed out'),
      );

      _socket!.listen(
        _onMessage,
        onDone: _onDisconnected,
        onError: _onError,
        cancelOnError: false,
      );

      _setState(ConnectionState.pairing);
      _sendRaw({
        'type': 'PAIR',
        'pin': _pin,
        'deviceId': _deviceId,
        'deviceName': _deviceName,
        'protocolVersion': scannerProtocolVersion,
      });

      _reconnectAttempts = 0;
    } catch (e) {
      debugPrint('[WS] Connection error: $e');
      // A transport failure happens before the desktop can send PAIR_REJECTED,
      // so publish it through the same channel used by the UI for pairing
      // errors. This prevents an apparently endless spinner with no diagnosis.
      _messageController.add(WsMessage.fromJson({
        'type': 'PAIR_REJECTED',
        'reason': _connectionErrorMessage(e),
      }));
      // A manually requested connection should stop here and let the user
      // correct the IP/PIN/network. Retrying ten times while the screen only
      // shows a spinner hid the actual transport failure.
      disconnect();
    }
  }

  String _connectionErrorMessage(Object error) {
    final text = error.toString().replaceFirst('Exception: ', '').trim();
    if (text.contains('Connection refused')) {
      return 'Cannot reach CredaERP at $_host:$_port. Keep the desktop open and use the IP shown in its Scanner Pairing window.';
    }
    if (text.contains('timed out') || text.contains('Timeout')) {
      return 'CredaERP did not respond at $_host:$_port. Check that both devices are on the same Wi-Fi and that port 9090 is allowed.';
    }
    return 'Could not connect to CredaERP at $_host:$_port. Check the desktop IP, port, Wi-Fi, and pairing PIN.';
  }

  void disconnect() {
    _cancelTimers();
    _socket?.close();
    _socket = null;
    _setState(ConnectionState.disconnected);
    _reconnectAttempts = _maxReconnectAttempts; // Suppress auto-reconnect
  }

  void _onMessage(dynamic raw) {
    if (raw is! String) return;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final msg = WsMessage.fromJson(json);

      if (msg.type == WsMessageType.pairOk) {
        final protocolMismatch = protocolMismatchReason(msg.payload);
        if (protocolMismatch != null) {
          debugPrint(
              '[WS] Protocol mismatch: desktop=${msg.payload['protocolVersion']} mobile=$scannerProtocolVersion');
          disconnect();
          _messageController.add(WsMessage.fromJson({
            'type': 'PAIR_REJECTED',
            'reason': protocolMismatch,
          }));
          return;
        }
        _setState(ConnectionState.connected);
        _startPingTimer();
        // Request catalog sync immediately after pairing
        sendMessage({'type': 'REQUEST_CATALOG'});
      } else if (msg.type == WsMessageType.pairRejected) {
        debugPrint('[WS] Pairing rejected: ${msg.getString('reason')}');
        disconnect();
      } else if (msg.type == WsMessageType.kicked) {
        // Operator disconnected us from the desktop pairing dialog
        debugPrint('[WS] Kicked by operator: ${msg.getString('reason')}');
        disconnect();
        // Publish the kicked message so the UI can show a dialog
      }

      _messageController.add(msg);
    } catch (e) {
      debugPrint('[WS] Failed to parse message: $e');
    }
  }

  void _onDisconnected() {
    debugPrint('[WS] Disconnected');
    _socket = null;
    _stopPingTimer();
    if (_state != ConnectionState.disconnected) {
      _setState(ConnectionState.disconnected);
      _scheduleReconnect();
    }
  }

  void _onError(Object error) {
    debugPrint('[WS] Error: $error');
  }

  // ── Sending ───────────────────────────────────────────────────────────────

  /// Sends a scan to the desktop POS.
  void sendScan(String barcode, int qty,
      {String? batchNo, int looseQty = 0, int? variantId}) {
    final payload = <String, dynamic>{
      'type': 'SCAN',
      'barcode': barcode,
      'qty': qty
    };
    if (batchNo != null && batchNo.trim().isNotEmpty) {
      payload['batchNo'] = batchNo.trim();
    }
    if (looseQty > 0) payload['looseQty'] = looseQty;
    if (variantId != null && variantId > 0) payload['variantId'] = variantId;
    sendMessage(payload);
  }

  /// Sends a barcode to the barcode field of the active desktop item form.
  void sendBarcodeToItemForm(String barcode) {
    sendMessage({'type': 'ITEM_BARCODE_INPUT', 'barcode': barcode});
  }

  /// Sends a barcode to the active desktop procurement item selector.
  void sendBarcodeToProcurement(String barcode) {
    sendMessage({'type': 'PROCUREMENT_BARCODE_INPUT', 'barcode': barcode});
  }

  void sendProcurementUpload(
      {required String requestId,
      required String fileName,
      required Uint8List bytes}) {
    sendMessage({
      'type': 'PROCUREMENT_UPLOAD',
      'requestId': requestId,
      'fileName': fileName,
      'contentBase64': base64Encode(bytes),
    });
  }

  void updateProcurementLine(
      {required String draftId,
      required int lineIndex,
      required Map<String, dynamic> line}) {
    sendMessage({
      'type': 'PROCUREMENT_UPDATE_LINE',
      'draftId': draftId,
      'lineIndex': lineIndex,
      'line': line
    });
  }

  void updateProcurementHeader(
      {required String draftId, required String invoiceNumber}) {
    sendMessage({
      'type': 'PROCUREMENT_UPDATE_HEADER',
      'draftId': draftId,
      'invoiceNumber': invoiceNumber
    });
  }

  void createProcurementItem(
      {required String draftId, required int lineIndex}) {
    sendMessage({
      'type': 'PROCUREMENT_CREATE_ITEM',
      'draftId': draftId,
      'lineIndex': lineIndex
    });
  }

  void cancelProcurement(String draftId) {
    sendMessage({'type': 'PROCUREMENT_CANCEL', 'draftId': draftId});
  }

  void commitProcurement(String draftId) {
    sendMessage({'type': 'PROCUREMENT_COMMIT', 'draftId': draftId});
  }

  void searchProcurementVendors(String requestId, String query) {
    sendMessage({
      'type': 'PROCUREMENT_VENDOR_SEARCH',
      'requestId': requestId,
      'query': query
    });
  }

  void setProcurementVendor(String draftId, int vendorId) {
    sendMessage({
      'type': 'PROCUREMENT_SET_VENDOR',
      'draftId': draftId,
      'vendorId': vendorId
    });
  }

  /// Sends a remove-item request.
  void sendRemoveItem(String barcode, {int? variantId}) {
    final payload = <String, dynamic>{
      'type': 'REMOVE_ITEM',
      'barcode': barcode
    };
    if (variantId != null && variantId > 0) payload['variantId'] = variantId;
    sendMessage(payload);
  }

  /// Sends a clear-cart request.
  void sendClearCart() {
    sendMessage({'type': 'CLEAR_CART'});
  }

  void sendDismissWarning() {
    sendMessage({'type': 'DISMISS_WARNING'});
  }

  /// Sends a checkout request.
  void sendCheckout(
    String paymentMode, {
    String? customerPhone,
    String? customerName,
    String? doctorName,
    double? discountAmount,
    String? creditNoteNo,
  }) {
    final payload = <String, dynamic>{
      'type': 'CHECKOUT',
      'paymentMode': paymentMode
    };
    if (customerPhone != null && customerPhone.isNotEmpty) {
      payload['customerPhone'] = customerPhone;
    }
    if (customerName != null && customerName.isNotEmpty) {
      payload['customerName'] = customerName;
    }
    if (doctorName != null && doctorName.isNotEmpty) {
      payload['doctorName'] = doctorName;
    }
    if (discountAmount != null && discountAmount > 0) {
      payload['discountAmount'] = discountAmount;
    }
    if (creditNoteNo != null && creditNoteNo.isNotEmpty) {
      payload['creditNoteNo'] = creditNoteNo;
    }
    sendMessage(payload);
  }

  /// Sends a request to lookup/validate a Credit Note.
  void sendLookupCreditNote(String creditNoteNo) {
    sendMessage({'type': 'LOOKUP_CREDIT_NOTE', 'creditNoteNo': creditNoteNo});
  }

  /// Sends a request to fetch report data for a given type and date range.
  void sendReportQuery(String reportType,
      {String? startDate, String? endDate}) {
    final payload = <String, dynamic>{
      'type': 'REPORT_QUERY',
      'reportType': reportType
    };
    if (startDate != null && startDate.isNotEmpty) {
      payload['startDate'] = startDate;
    }
    if (endDate != null && endDate.isNotEmpty) payload['endDate'] = endDate;
    sendMessage(payload);
  }

  /// Sends a request to create an Advance Order / Advance Invoice.
  void sendCreateAdvanceOrder({
    required String customerName,
    required String customerPhone,
    String? doctorName,
    String? prescriptionNo,
    String? requiredByDate,
    double? advanceAmountPaid,
    String? paymentMode,
    String? notes,
    List<Map<String, dynamic>>? items,
  }) {
    final payload = <String, dynamic>{
      'type': 'CREATE_ADVANCE_ORDER',
      'customerName': customerName,
      'customerPhone': customerPhone,
      'paymentMode': paymentMode ?? 'Cash',
    };
    if (doctorName != null && doctorName.isNotEmpty) {
      payload['doctorName'] = doctorName;
    }
    if (prescriptionNo != null && prescriptionNo.isNotEmpty) {
      payload['prescriptionNo'] = prescriptionNo;
    }
    if (requiredByDate != null && requiredByDate.isNotEmpty) {
      payload['requiredByDate'] = requiredByDate;
    }
    if (advanceAmountPaid != null && advanceAmountPaid > 0) {
      payload['advanceAmountPaid'] = advanceAmountPaid;
    }
    if (notes != null && notes.isNotEmpty) payload['notes'] = notes;
    if (items != null && items.isNotEmpty) payload['items'] = items;
    sendMessage(payload);
  }

  /// Sends any raw JSON message.
  void sendMessage(Map<String, dynamic> payload) {
    if (_socket == null || _socket!.readyState != WebSocket.open) {
      debugPrint(
          '[WS] Not connected \u2014 dropping message: ${payload['type']}');
      return;
    }
    _sendRaw(payload);
  }

  void sendChatQuery(String question, String requestId) {
    sendMessage(
        {'type': 'CHAT_QUERY', 'question': question, 'requestId': requestId});
  }

  void _sendRaw(Map<String, dynamic> payload) {
    try {
      _socket?.add(jsonEncode(payload));
    } catch (e) {
      debugPrint('[WS] Send error: $e');
    }
  }

  // ── Keepalive ─────────────────────────────────────────────────────────────

  void _startPingTimer() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      sendMessage({'type': 'PING'});
    });
  }

  void _stopPingTimer() {
    _pingTimer?.cancel();
    _pingTimer = null;
  }

  // ── Auto-Reconnect ────────────────────────────────────────────────────────

  void _scheduleReconnect() {
    if (_reconnectAttempts >= _maxReconnectAttempts) {
      debugPrint('[WS] Max reconnect attempts reached');
      return;
    }

    final delay = Duration(
      seconds: _reconnectDelay(_reconnectAttempts),
    );
    debugPrint(
        '[WS] Reconnecting in ${delay.inSeconds}s (attempt ${_reconnectAttempts + 1})');

    _reconnectTimer = Timer(delay, () {
      _reconnectAttempts++;
      _doConnect();
    });
  }

  int _reconnectDelay(int attempt) {
    // Exponential backoff: 2, 4, 8, 16, 30, 30, 30...
    return [2, 4, 8, 16, 30, 30, 30, 30, 30, 30][attempt.clamp(0, 9)];
  }

  void _cancelTimers() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _stopPingTimer();
  }

  void _setState(ConnectionState newState) {
    if (_state == newState) return;
    _state = newState;
    notifyListeners();
  }

  @override
  void dispose() {
    _cancelTimers();
    _socket?.close();
    _messageController.close();
    super.dispose();
  }
}
