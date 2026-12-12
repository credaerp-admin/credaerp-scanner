// lib/models/advance_order_item.dart
// Line item for Advance Orders, supporting In-Stock, Low-Stock, and Out-of-Stock items.

class AdvanceOrderItem {
  final int itemId;
  final int? variantId;
  final String? variantName;
  final String barcode;
  final String itemName;
  final double unitMrp;
  final int availableStock;
  int quantity;
  final int packSize;
  final bool allowLooseSale;
  final String unitCode;

  AdvanceOrderItem({
    this.itemId = 0,
    this.variantId,
    this.variantName,
    required this.barcode,
    required this.itemName,
    required this.unitMrp,
    required this.availableStock,
    this.quantity = 1,
    this.packSize = 1,
    this.allowLooseSale = false,
    this.unitCode = '',
  });

  /// Effective step size for increment/decrement: 1 if loose sale allowed, otherwise packSize.
  int get stepSize => (allowLooseSale || packSize <= 1) ? 1 : packSize;

  /// True if item is completely unavailable in pharmacy
  bool get isOutOfStock => availableStock <= 0;

  /// True if pharmacy has some units, but less than customer requested
  bool get isPartialStock => availableStock > 0 && availableStock < quantity;

  /// True if all requested units are available in inventory
  bool get isInStock => availableStock >= quantity;

  /// How many units must be ordered/procured from distributor
  int get shortageQuantity {
    if (isOutOfStock) return quantity;
    if (isPartialStock) return quantity - availableStock;
    return 0;
  }

  /// How many units can be immediately reserved from current stock
  int get reservedQuantity {
    if (isOutOfStock) return 0;
    if (availableStock >= quantity) return quantity;
    return availableStock;
  }

  /// Total estimated price for this line.
  /// `quantity` is the count of sellable units, while `unitMrp` is the MRP per pack.
  /// Convert back to pack value: (unitMrp * quantity) / packSize.
  double get totalAmount {
    final effectivePackSize = packSize > 0 ? packSize : 1;
    return (unitMrp * quantity) / effectivePackSize;
  }

  /// Price per single sellable unit (for loose/per-unit display)
  double get perUnitPrice {
    final effectivePackSize = packSize > 0 ? packSize : 1;
    return unitMrp / effectivePackSize;
  }

  Map<String, dynamic> toJson() => {
        'itemId': itemId,
        if (variantId != null && variantId! > 0) 'variantId': variantId,
        if (variantName != null && variantName!.isNotEmpty) 'variantName': variantName,
        'barcode': barcode,
        'itemName': itemName,
        'quantity': quantity,
        'unitMrp': unitMrp,
        'availableStock': availableStock,
        'packSize': packSize,
        'allowLooseSale': allowLooseSale,
        'unitCode': unitCode,
      };

  factory AdvanceOrderItem.fromJson(Map<String, dynamic> json) {
    final rawPackSize = json['packSize'];
    final packSize = int.tryParse(rawPackSize?.toString() ?? '') ?? 1;
    final rawVariantId = int.tryParse(json['variantId']?.toString() ?? '');
    final rawVariantName = json['variantName']?.toString();

    return AdvanceOrderItem(
      itemId: json['itemId'] as int? ?? json['id'] as int? ?? 0,
      variantId: (rawVariantId != null && rawVariantId > 0) ? rawVariantId : null,
      variantName: (rawVariantName != null && rawVariantName.trim().isNotEmpty)
          ? rawVariantName.trim()
          : null,
      barcode: json['barcode'] as String? ?? '',
      itemName: json['itemName'] as String? ?? json['name'] as String? ?? '',
      unitMrp: double.tryParse(
              (json['unitMrp'] ?? json['mrp'] ?? 0).toString()) ??
          0.0,
      availableStock: int.tryParse(
              (json['availableStock'] ?? json['availableNetQty'] ?? 0)
                  .toString()) ??
          0,
      quantity: int.tryParse(json['quantity']?.toString() ?? '1') ?? 1,
      packSize: packSize > 0 ? packSize : 1,
      allowLooseSale: json['allowLooseSale'] == true,
      unitCode: json['unitCode'] as String? ?? '',
    );
  }
}
