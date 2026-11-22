// lib/providers/cart_provider.dart
// Mirrors the desktop's current cart state, updated via WebSocket CART_STATE messages.

import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/cart_item.dart';
import '../models/ws_message.dart';
import '../services/websocket_service.dart';

class CartProvider extends ChangeNotifier {
  final WebSocketService _wsService;

  List<CartItem> _items = [];
  double _grandTotal = 0.0;
  StreamSubscription<WsMessage>? _msgSub;

  String? _lastInvoiceNo;
  String? _lastReceiptText;
  String? _lastPdfBase64;
  String? _lastCustomerName;
  String? _lastCustomerPhone;
  String? _lastWhatsappMessage;
  String? _lastAdvanceOrderNo;
  double? _lastAdvanceAmountPaid;
  double? _lastBalanceDue;
  String? get lastReceiptText => _lastReceiptText;
  String? get lastPdfBase64 => _lastPdfBase64;
  String? get lastCustomerName => _lastCustomerName;
  String? get lastCustomerPhone => _lastCustomerPhone;
  String? get lastWhatsappMessage => _lastWhatsappMessage;
  String? get lastAdvanceOrderNo => _lastAdvanceOrderNo;
  double? get lastAdvanceAmountPaid => _lastAdvanceAmountPaid;
  double? get lastBalanceDue => _lastBalanceDue;

  CartProvider({required WebSocketService wsService}) : _wsService = wsService {
    _msgSub = _wsService.messageStream.listen(_onMessage);
  }

  List<CartItem> get items => List.unmodifiable(_items);
  double get grandTotal => _grandTotal;
  int get itemCount => _items.fold(0, (sum, i) => sum + i.quantity);
  String? get lastInvoiceNo => _lastInvoiceNo;

  /// Returns total units of a barcode in the current live POS bill.
  int getItemQuantity(String barcode) {
    if (barcode.isEmpty) return 0;
    for (final item in _items) {
      if (item.barcode == barcode) return item.quantity;
    }
    return 0;
  }

  String? _lastError;
  String? get lastError => _lastError;

  void _onMessage(WsMessage msg) {
    switch (msg.type) {
      case WsMessageType.cartState:
        _updateCart(msg);
      case WsMessageType.itemFound:
        _mergeScanAcknowledgement(msg);
        break;
      case WsMessageType.billGenerated:
        // Bill was finalized on the desktop POS — clear the cart immediately
        // so the mobile mirrors the desktop SSOT. The desktop will also send
        // a CART_STATE(empty) shortly after, but this ensures instant sync
        // even if that follow-up message is delayed or dropped.
        _items = [];
        _grandTotal = 0.0;
        _lastInvoiceNo = msg.getString('invoiceNo');
        _lastReceiptText = msg.getString('receiptText');
        _lastPdfBase64 = msg.getString('pdfBase64');
        _lastCustomerName = msg.getString('customerName');
        _lastCustomerPhone = msg.getString('customerPhone');
        _lastWhatsappMessage = msg.getString('whatsappMessage');
        notifyListeners();
      case WsMessageType.advanceOrderCreated:
        _items = [];
        _grandTotal = 0.0;
        _lastAdvanceOrderNo = msg.getString('orderNo');
        _lastAdvanceAmountPaid = msg.getDouble('advanceAmountPaid');
        _lastBalanceDue = msg.getDouble('balanceDue');
        _lastReceiptText = msg.getString('receiptText');
        _lastPdfBase64 = msg.getString('pdfBase64');
        _lastCustomerName = msg.getString('customerName');
        _lastCustomerPhone = msg.getString('customerPhone');
        _lastWhatsappMessage = msg.getString('whatsappMessage');
        notifyListeners();
      case WsMessageType.error:
        _lastError = msg.getString('message') ?? 'Unknown error';
        notifyListeners();
      default:
        break;
    }
  }

  void clearLastError() {
    if (_lastError != null) {
      _lastError = null;
      notifyListeners();
    }
  }

  void _updateCart(WsMessage msg) {
    final rawItems = msg.getList('items');
    if (rawItems != null) {
      _items = rawItems
          .whereType<Map<String, dynamic>>()
          .map(CartItem.fromJson)
          .toList();
    }
    _grandTotal =
        double.tryParse(msg.payload['grandTotal']?.toString() ?? '0') ?? 0.0;
    notifyListeners();
  }

  /// Shows a scanned item immediately if the CART_STATE follow-up is delayed
  /// or dropped by the LAN connection. CART_STATE remains authoritative and
  /// replaces this optimistic entry when it arrives.
  void _mergeScanAcknowledgement(WsMessage msg) {
    final barcode = msg.getString('barcode') ?? '';
    if (barcode.isEmpty) return;
    final packs = (msg.payload['qty'] as num?)?.toInt() ?? 1;
    final packCount = (msg.payload['packCount'] as num?)?.toInt() ?? 1;
    final totalUnits = packs * (packCount > 0 ? packCount : 1);
    final index = _items.indexWhere((item) => item.barcode == barcode);
    if (index >= 0) {
      final current = _items[index];
      final nextQuantity = current.quantity + totalUnits;
      _items[index] = CartItem(
        barcode: current.barcode,
        name: current.name,
        quantity: nextQuantity,
        unitPrice: current.unitPrice,
        discountPercent: current.discountPercent,
        backendLineTotal: msg.getDouble('lineTotal') ?? 0.0,
        packSize: current.packSize,
        allowLooseSale: current.allowLooseSale,
      );
    } else {
      _items.add(CartItem(
        barcode: barcode,
        name: msg.getString('itemName') ?? 'Unknown item',
        quantity: totalUnits,
        unitPrice: msg.getDouble('mrp') ?? 0.0,
        backendLineTotal: msg.getDouble('lineTotal') ?? 0.0,
        packSize: packCount > 0 ? packCount : 1,
        allowLooseSale: msg.payload['allowLooseSale'] == true,
      ));
    }
    // ITEM_FOUND is intentionally optimistic. Keep the footer useful even
    // before the authoritative CART_STATE arrives from the desktop.
    _grandTotal = _items.fold(0.0, (sum, item) => sum + item.lineTotal);
    notifyListeners();
  }

  /// Optimistically removes an item from local state and sends to desktop.
  void removeItem(String barcode) {
    _items.removeWhere((i) => i.barcode == barcode);
    _grandTotal = _items.fold(0.0, (sum, item) => sum + item.lineTotal);
    _wsService.sendRemoveItem(barcode);
    notifyListeners();
  }

  /// Sends a clear-cart request to the desktop.
  void clearCart() {
    _items = [];
    _grandTotal = 0.0;
    _wsService.sendClearCart();
    notifyListeners();
  }

  /// Updates item discount and syncs with desktop
  void updateItemDiscount(String barcode, double discountPercent) {
    final idx = _items.indexWhere((i) => i.barcode == barcode);
    if (idx != -1) {
      _items[idx].discountPercent = discountPercent;
      _wsService.sendMessage({
        'type': 'UPDATE_DISCOUNT',
        'barcode': barcode,
        'discountPercent': discountPercent,
      });
      notifyListeners();
    }
  }

  /// Updates item quantity and syncs with desktop
  void updateItemQuantity(String barcode, int qty) {
    if (qty <= 0) {
      removeItem(barcode);
      return;
    }
    final idx = _items.indexWhere((i) => i.barcode == barcode);
    if (idx != -1) {
      final current = _items[idx];
      // Clear the old server line total so the UI recalculates immediately.
      // The next CART_STATE replaces this optimistic value with the exact
      // tax/discount calculation from the POS terminal.
      _items[idx] = CartItem(
        barcode: current.barcode,
        name: current.name,
        quantity: qty,
        unitPrice: current.unitPrice,
        discountPercent: current.discountPercent,
        backendLineTotal: 0.0,
        packSize: current.packSize,
        allowLooseSale: current.allowLooseSale,
      );
      _wsService.sendMessage({
        'type': 'UPDATE_QTY',
        'barcode': barcode,
        // Cart quantity is displayed in total sellable units. The desktop
        // converts this back to package + loose quantities using pack size.
        'totalUnits': qty,
      });
      _grandTotal = _items.fold(0.0, (sum, item) => sum + item.lineTotal);
      notifyListeners();
    }
  }

  void clearLastInvoice() {
    _lastInvoiceNo = null;
    _lastReceiptText = null;
    _lastPdfBase64 = null;
    _lastCustomerName = null;
    _lastCustomerPhone = null;
    _lastWhatsappMessage = null;
    notifyListeners();
  }

  void clearLastAdvanceOrder() {
    _lastAdvanceOrderNo = null;
    _lastAdvanceAmountPaid = null;
    _lastBalanceDue = null;
    _lastReceiptText = null;
    _lastPdfBase64 = null;
    _lastCustomerName = null;
    _lastCustomerPhone = null;
    _lastWhatsappMessage = null;
    notifyListeners();
  }

  /// Confirms that the mobile user has seen the generated bill. The desktop
  /// uses this acknowledgement to close its remote-checkout confirmation.
  void acknowledgeBill(String invoiceNo) {
    _wsService.sendMessage({
      'type': 'BILL_ACK',
      'invoiceNo': invoiceNo,
    });
  }

  /// Tells the desktop that mobile is handling the receipt, so any desktop
  /// invoice preview opened for the remote checkout can be closed.
  void notifyBillAction(String invoiceNo, String action) {
    _wsService.sendMessage({
      'type': 'BILL_ACTION',
      'invoiceNo': invoiceNo,
      'action': action,
    });
  }

  /// Sends a checkout request.
  void sendCheckout(String paymentMode,
      {String? customerPhone,
      String? customerName,
      String? doctorName,
      double? discountAmount,
      String? creditNoteNo}) {
    _wsService.sendCheckout(paymentMode,
        customerPhone: customerPhone,
        customerName: customerName,
        doctorName: doctorName,
        discountAmount: discountAmount,
        creditNoteNo: creditNoteNo);
  }

  /// Sends an advance order creation request to desktop backend.
  void sendCreateAdvanceOrder({
    required String customerPhone,
    required String customerName,
    String? doctorName,
    String? prescriptionNo,
    String? expectedDate,
    double advancePaid = 0.0,
    String paymentMode = 'CASH',
    String? notes,
    List<Map<String, dynamic>>? items,
  }) {
    _wsService.sendCreateAdvanceOrder(
      customerPhone: customerPhone,
      customerName: customerName,
      doctorName: doctorName,
      prescriptionNo: prescriptionNo,
      requiredByDate: expectedDate,
      advanceAmountPaid: advancePaid,
      paymentMode: paymentMode,
      notes: notes,
      items: items,
    );
  }

  @override
  void dispose() {
    _msgSub?.cancel();
    super.dispose();
  }
}
