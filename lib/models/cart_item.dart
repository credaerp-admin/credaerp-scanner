// lib/models/cart_item.dart

class CartItem {
  final String barcode;
  final String name;
  int quantity;
  final double unitPrice;
  double discountPercent;
  final double backendLineTotal;

  CartItem({
    required this.barcode,
    required this.name,
    required this.quantity,
    required this.unitPrice,
    this.discountPercent = 0.0,
    this.backendLineTotal = 0.0,
  });

  double get lineTotal {
    if (backendLineTotal > 0) return backendLineTotal;
    final rawTotal = unitPrice * quantity;
    if (discountPercent > 0) {
      return rawTotal - (rawTotal * (discountPercent / 100));
    }
    return rawTotal;
  }

  factory CartItem.fromJson(Map<String, dynamic> json) => CartItem(
        barcode: json['barcode'] as String? ?? '',
        name: json['name'] as String? ?? '',
        quantity: (json['netQty'] as num?)?.toInt() ?? (json['qty'] as num?)?.toInt() ?? 1,
        unitPrice: double.tryParse(json['mrp']?.toString() ?? '0') ?? 0.0,
        discountPercent: double.tryParse(json['discountPercent']?.toString() ?? '0') ?? 0.0,
        backendLineTotal: double.tryParse(json['lineTotal']?.toString() ?? '0') ?? 0.0,
      );

  CartItem copyWith({int? quantity}) => CartItem(
        barcode: barcode,
        name: name,
        quantity: quantity ?? this.quantity,
        unitPrice: unitPrice,
        backendLineTotal: backendLineTotal,
      );

  @override
  String toString() => 'CartItem($name x$quantity @ ₹$unitPrice)';
}
