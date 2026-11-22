// lib/providers/advance_order_provider.dart
// Manages the mobile Advance Order builder and out-of-stock / partial stock items.

import 'package:flutter/foundation.dart';
import '../models/advance_order_item.dart';
import '../models/product.dart';

class AdvanceOrderProvider extends ChangeNotifier {
  final List<AdvanceOrderItem> _items = [];

  List<AdvanceOrderItem> get items => List.unmodifiable(_items);

  int get itemCount => _items.length;
  bool get isEmpty => _items.isEmpty;
  bool get isNotEmpty => _items.isNotEmpty;

  int get totalQuantity =>
      _items.fold<int>(0, (sum, item) => sum + item.quantity);

  int get totalItemCount => totalQuantity;

  double get estimatedTotal =>
      _items.fold<double>(0.0, (sum, item) => sum + item.totalAmount);

  double get grandTotal => estimatedTotal;

  int get totalShortageUnits =>
      _items.fold<int>(0, (sum, item) => sum + item.shortageQuantity);

  int get totalReservedUnits =>
      _items.fold<int>(0, (sum, item) => sum + item.reservedQuantity);

  bool get hasShortage => totalShortageUnits > 0;
  bool get hasAllInStock => _items.isNotEmpty && totalShortageUnits == 0;
  bool get isAllOutOfStock =>
      _items.isNotEmpty && _items.every((i) => i.isOutOfStock);

  /// Adds a product to the advance order. If already present, increments quantity.
  /// If [qty] is not specified, defaults to the product's effective pack step (e.g. 10 or 1).
  void addProduct(Product product, {int? qty, int itemId = 0}) {
    final step = (product.allowLooseSale || product.packSize <= 1) ? 1 : product.packSize;
    final increment = qty ?? step;

    final existingIndex =
        _items.indexWhere((i) => i.barcode.isNotEmpty && i.barcode == product.barcode);
    if (existingIndex >= 0) {
      _items[existingIndex].quantity += increment;
    } else {
      _items.add(AdvanceOrderItem(
        itemId: itemId,
        barcode: product.barcode,
        itemName: product.name,
        unitMrp: product.mrp,
        availableStock: product.availableNetQty,
        quantity: increment,
        packSize: product.packSize,
        allowLooseSale: product.allowLooseSale,
        unitCode: product.unitCode,
      ));
    }
    notifyListeners();
  }

  /// Returns current quantity of a product in the order.
  int getProductQuantity(String barcode, String name) {
    for (final item in _items) {
      if (barcode.isNotEmpty && item.barcode == barcode) return item.quantity;
      if (barcode.isEmpty && item.itemName.toLowerCase() == name.toLowerCase()) return item.quantity;
    }
    return 0;
  }

  /// Decrements or removes a product from the order respecting pack size step.
  void decrementProduct(Product product) {
    final existingIndex = _items.indexWhere((i) =>
        (product.barcode.isNotEmpty && i.barcode == product.barcode) ||
        (product.barcode.isEmpty && i.itemName.toLowerCase() == product.name.toLowerCase()));
    if (existingIndex >= 0) {
      final currentItem = _items[existingIndex];
      final step = currentItem.stepSize;
      if (currentItem.quantity > step) {
        currentItem.quantity -= step;
      } else {
        _items.removeAt(existingIndex);
      }
      notifyListeners();
    }
  }

  /// Adds an item with explicit attributes.
  void addItem({
    int itemId = 0,
    required String barcode,
    required String itemName,
    required double unitMrp,
    required int availableStock,
    int quantity = 1,
    int packSize = 1,
    bool allowLooseSale = false,
    String unitCode = '',
  }) {
    final existingIndex = _items.indexWhere((i) =>
        (barcode.isNotEmpty && i.barcode == barcode) ||
        (barcode.isEmpty && i.itemName.toLowerCase() == itemName.toLowerCase()));

    if (existingIndex >= 0) {
      _items[existingIndex].quantity += quantity;
    } else {
      _items.add(AdvanceOrderItem(
        itemId: itemId,
        barcode: barcode,
        itemName: itemName,
        unitMrp: unitMrp,
        availableStock: availableStock,
        quantity: quantity,
        packSize: packSize,
        allowLooseSale: allowLooseSale,
        unitCode: unitCode,
      ));
    }
    notifyListeners();
  }

  void updateQuantity(String barcode, int newQty) {
    final index = _items.indexWhere((i) => i.barcode == barcode);
    if (index >= 0) {
      if (newQty <= 0) {
        _items.removeAt(index);
      } else {
        _items[index].quantity = newQty;
      }
      notifyListeners();
    }
  }

  void removeItem(String barcode) {
    _items.removeWhere((i) => i.barcode == barcode);
    notifyListeners();
  }

  void removeItemAt(int index) {
    if (index >= 0 && index < _items.length) {
      _items.removeAt(index);
      notifyListeners();
    }
  }

  void clear() {
    if (_items.isNotEmpty) {
      _items.clear();
      notifyListeners();
    }
  }

  List<Map<String, dynamic>> toItemsPayload() {
    return _items.map((i) => i.toJson()).toList();
  }
}
