// lib/models/cart_item.dart

class CartItem {
  final String barcode;
  final String name;
  int quantity;
  final double unitPrice;
  double discountPercent;
  final double backendLineTotal;
  final int packSize;
  final bool allowLooseSale;

  CartItem({
    required this.barcode,
    required this.name,
    required this.quantity,
    required this.unitPrice,
    this.discountPercent = 0.0,
    this.backendLineTotal = 0.0,
    this.packSize = 1,
    this.allowLooseSale = false,
  });

  double get lineTotal {
    if (backendLineTotal > 0) return backendLineTotal;
    // `quantity` is the expanded sellable-unit count, while MRP is stored
    // for one pack. Convert back to pack value for the local/optimistic total.
    final rawTotal = unitPrice * quantity / (packSize > 0 ? packSize : 1);
    if (discountPercent > 0) {
      return rawTotal - (rawTotal * (discountPercent / 100));
    }
    return rawTotal;
  }

  factory CartItem.fromJson(Map<String, dynamic> json) {
    // The cart UI shows total sellable units. `qty` is the package quantity,
    // while `netQty` is the expanded piece count (packs × unit ratio + loose
    // pieces). Quantity updates therefore send this value as `totalUnits`.
    final rawNetQty = json['netQty'];
    final rawQty = json['qty'];
    final quantity = int.tryParse(rawNetQty?.toString() ?? '') ??
        num.tryParse(rawNetQty?.toString() ?? '')?.round() ??
        int.tryParse(rawQty?.toString() ?? '') ??
        num.tryParse(rawQty?.toString() ?? '')?.round() ?? 1;
    final rawPackSize = json['packSize'];
    final packSize = int.tryParse(rawPackSize?.toString() ?? '') ??
        num.tryParse(rawPackSize?.toString() ?? '')?.round() ?? 1;

    return CartItem(
      barcode: json['barcode'] as String? ?? '',
      name: json['name'] as String? ?? '',
      quantity: quantity,
      unitPrice: double.tryParse(json['mrp']?.toString() ?? '0') ?? 0.0,
      discountPercent:
          double.tryParse(json['discountPercent']?.toString() ?? '0') ?? 0.0,
      backendLineTotal:
          double.tryParse(json['lineTotal']?.toString() ?? '0') ?? 0.0,
      packSize: packSize > 0 ? packSize : 1,
      allowLooseSale: json['allowLooseSale'] == true,
    );
  }

  CartItem copyWith({int? quantity}) => CartItem(
        barcode: barcode,
        name: name,
        quantity: quantity ?? this.quantity,
        unitPrice: unitPrice,
        backendLineTotal: backendLineTotal,
        packSize: packSize,
        allowLooseSale: allowLooseSale,
      );

  @override
  String toString() => 'CartItem($name x$quantity @ ₹$unitPrice)';
}
