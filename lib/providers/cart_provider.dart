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
  String? get lastReceiptText => _lastReceiptText;
  String? get lastPdfBase64 => _lastPdfBase64;

  CartProvider({required WebSocketService wsService}) : _wsService = wsService {
    _msgSub = _wsService.messageStream.listen(_onMessage);
  }

  List<CartItem> get items => List.unmodifiable(_items);
  double get grandTotal => _grandTotal;
  int get itemCount => _items.fold(0, (sum, i) => sum + i.quantity);
  String? get lastInvoiceNo => _lastInvoiceNo;

  String? _lastError;
  String? get lastError => _lastError;

  void _onMessage(WsMessage msg) {
    switch (msg.type) {
      case WsMessageType.cartState:
        _updateCart(msg);
      case WsMessageType.itemFound:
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

  /// Optimistically removes an item from local state and sends to desktop.
  void removeItem(String barcode) {
    _items.removeWhere((i) => i.barcode == barcode);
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
      _items[idx].quantity = qty;
      _wsService.sendMessage({
        'type': 'UPDATE_QTY',
        'barcode': barcode,
        'qty': qty,
      });
      notifyListeners();
    }
  }

  void clearLastInvoice() {
    _lastInvoiceNo = null;
    _lastReceiptText = null;
    _lastPdfBase64 = null;
    notifyListeners();
  }

  /// Sends a checkout request.
  void sendCheckout(String paymentMode,
      {String? customerPhone,
      String? customerName,
      String? doctorName,
      double? discountAmount}) {
    _wsService.sendCheckout(paymentMode,
        customerPhone: customerPhone,
        customerName: customerName,
        doctorName: doctorName,
        discountAmount: discountAmount);
  }

  @override
  void dispose() {
    _msgSub?.cancel();
    super.dispose();
  }
}
