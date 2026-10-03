// lib/models/product.dart
// Represents a product in the local SQLite catalog cache

class Product {
  final String barcode;
  final String name;
  final double mrp;
  final double taxPercent;
  final String unitCode;
  final String category;
  final String syncedAt;
  final int availableNetQty;

  const Product({
    required this.barcode,
    required this.name,
    required this.mrp,
    required this.taxPercent,
    this.unitCode = '',
    this.category = '',
    this.syncedAt = '',
    this.availableNetQty = 0,
  });

  factory Product.fromJson(Map<String, dynamic> json) => Product(
        barcode: json['barcode'] as String? ?? '',
        name: json['name'] as String? ?? 'Unknown',
        mrp: double.tryParse(json['mrp']?.toString() ?? '0') ?? 0.0,
        taxPercent: double.tryParse(json['taxPercent']?.toString() ?? '0') ?? 0.0,
        unitCode: json['unitCode'] as String? ?? '',
        category: json['category'] as String? ?? '',
        syncedAt: json['syncedAt'] as String? ?? '',
        availableNetQty: int.tryParse((json['availableNetQty'] ?? json['currentStock'] ?? 0).toString()) ?? 0,
      );

  factory Product.fromDb(Map<String, dynamic> row) => Product(
        barcode: row['barcode'] as String,
        name: row['name'] as String,
        mrp: (row['mrp'] as num).toDouble(),
        taxPercent: (row['tax_percent'] as num).toDouble(),
        unitCode: row['unit_code'] as String? ?? '',
        category: row['category'] as String? ?? '',
        syncedAt: row['synced_at'] as String? ?? '',
        availableNetQty: (row['available_net_qty'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toDbMap() => {
        'barcode': barcode,
        'name': name,
        'mrp': mrp,
        'tax_percent': taxPercent,
        'unit_code': unitCode,
        'category': category,
        'synced_at': syncedAt,
        'available_net_qty': availableNetQty,
      };

  @override
  String toString() => 'Product($barcode, $name, ₹$mrp)';
}
