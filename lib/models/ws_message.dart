// lib/models/ws_message.dart
// Parsed WebSocket message from the desktop POS server

enum WsMessageType {
  pairChallenge,
  pairOk,
  pairRejected,
  itemFound,
  itemNotFound,
  cartState,
  pong,
  catalogSync,
  billGenerated,
  advanceOrderCreated,
  quotationSaved,
  shiftClosed,
  error,
  kicked,
  stockResult,
  dashboardResult,
  chatResult,
  regulatoryWarning,
  creditNoteResult,
  reportResult,
  sessionUpdate,
  variantSelectionRequired,
  customerSelected,
  itemBarcodeAccepted,
  procurementBarcodeAccepted,
  procurementScanStarted,
  procurementDraftReady,
  procurementDraftUpdated,
  procurementItemCreated,
  procurementCancelled,
  procurementCommitted,
  procurementVendorResults,
  procurementVendorSet,
  unknown,
}

class WsMessage {
  final WsMessageType type;
  final Map<String, dynamic> payload;
  final String rawType;

  const WsMessage({
    required this.type,
    required this.payload,
    required this.rawType,
  });

  factory WsMessage.fromJson(Map<String, dynamic> json) {
    final rawType = json['type'] as String? ?? '';
    final type = _parseType(rawType);
    // Return whole json as payload (minus type field)
    final payload = Map<String, dynamic>.from(json)..remove('type');
    return WsMessage(type: type, payload: payload, rawType: rawType);
  }

  static WsMessageType _parseType(String raw) => switch (raw) {
        'PAIR_CHALLENGE' => WsMessageType.pairChallenge,
        'PAIR_OK'        => WsMessageType.pairOk,
        'PAIR_REJECTED'  => WsMessageType.pairRejected,
        'ITEM_FOUND'     => WsMessageType.itemFound,
        'ITEM_NOT_FOUND' => WsMessageType.itemNotFound,
        'CART_STATE'     => WsMessageType.cartState,
        'PONG'           => WsMessageType.pong,
        'CATALOG_SYNC'   => WsMessageType.catalogSync,
        'BILL_GENERATED' => WsMessageType.billGenerated,
        'ADVANCE_ORDER_CREATED' => WsMessageType.advanceOrderCreated,
        'QUOTATION_SAVED' => WsMessageType.quotationSaved,
        'SHIFT_CLOSED'   => WsMessageType.shiftClosed,
        'ERROR'          => WsMessageType.error,
        'KICKED'         => WsMessageType.kicked,
        'STOCK_RESULT'   => WsMessageType.stockResult,
        'DASHBOARD_RESULT' => WsMessageType.dashboardResult,
        'CHAT_RESULT' => WsMessageType.chatResult,
        'VARIANT_SELECTION_REQUIRED' => WsMessageType.variantSelectionRequired,
        'REGULATORY_WARNING' => WsMessageType.regulatoryWarning,
        'CREDIT_NOTE_RESULT' => WsMessageType.creditNoteResult,
        'REPORT_RESULT' => WsMessageType.reportResult,
        'SESSION_UPDATE' => WsMessageType.sessionUpdate,
        'CUSTOMER_SELECTED' => WsMessageType.customerSelected,
        'ITEM_BARCODE_ACCEPTED' => WsMessageType.itemBarcodeAccepted,
        'PROCUREMENT_BARCODE_ACCEPTED' => WsMessageType.procurementBarcodeAccepted,
        'PROCUREMENT_SCAN_STARTED' => WsMessageType.procurementScanStarted,
        'PROCUREMENT_DRAFT_READY' => WsMessageType.procurementDraftReady,
        'PROCUREMENT_DRAFT_UPDATED' => WsMessageType.procurementDraftUpdated,
        'PROCUREMENT_ITEM_CREATED' => WsMessageType.procurementItemCreated,
        'PROCUREMENT_CANCELLED' => WsMessageType.procurementCancelled,
        'PROCUREMENT_COMMITTED' => WsMessageType.procurementCommitted,
        'PROCUREMENT_VENDOR_RESULTS' => WsMessageType.procurementVendorResults,
        'PROCUREMENT_VENDOR_SET' => WsMessageType.procurementVendorSet,
        _                => WsMessageType.unknown,
      };

  String? getString(String key) => payload[key] as String?;
  double? getDouble(String key) =>
      double.tryParse(payload[key]?.toString() ?? '');
  bool? getBool(String key) {
    final val = payload[key];
    if (val is bool) return val;
    if (val != null) return val.toString().toLowerCase() == 'true';
    return null;
  }
  List<dynamic>? getList(String key) => payload[key] as List<dynamic>?;
}
