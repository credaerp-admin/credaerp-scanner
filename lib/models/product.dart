// lib/models/product.dart
// Represents a product in the local SQLite catalog cache

class Product {
  final String barcode;
  final String name;
  final double mrp;
  final double sellingRate;
  final double? wholesaleRate;
  final double taxPercent;
  final String unitCode;
  final String category;
  final String syncedAt;
  final int availableNetQty;
  final int rawPackSize;
  final bool? rawAllowLooseSale;
  final String packingDisplayStr;

  const Product({
    required this.barcode,
    required this.name,
    required this.mrp,
    this.sellingRate = 0.0,
    this.wholesaleRate,
    required this.taxPercent,
    this.unitCode = '',
    this.category = '',
    this.syncedAt = '',
    this.availableNetQty = 0,
    this.rawPackSize = 0,
    this.rawAllowLooseSale,
    this.packingDisplayStr = '',
  });

  /// Returns the effective display price for this product.
  /// - Wholesale customer + wholesaleRate set → wholesaleRate
  /// - Retail/Pharmacy → sellingRate (if set), else MRP
  double effectivePrice(bool isPharmacy, {bool isWholesale = false}) {
    if (isWholesale && wholesaleRate != null && wholesaleRate! > 0) {
      return wholesaleRate!;
    }
    if (!isPharmacy && sellingRate > 0) return sellingRate;
    return mrp;
  }

  factory Product.fromJson(Map<String, dynamic> json) => Product(
        barcode: json['barcode'] as String? ?? '',
        name: json['name'] as String? ?? 'Unknown',
        mrp: double.tryParse(json['mrp']?.toString() ?? '0') ?? 0.0,
        sellingRate: double.tryParse(json['sellingRate']?.toString() ?? '0') ?? 0.0,
        wholesaleRate: double.tryParse(json['wholesaleRate']?.toString() ?? '') ,
        taxPercent: double.tryParse(json['taxPercent']?.toString() ?? '0') ?? 0.0,
        unitCode: json['unitCode'] as String? ?? '',
        category: json['category'] as String? ?? '',
        syncedAt: json['syncedAt'] as String? ?? '',
        availableNetQty: int.tryParse((json['availableNetQty'] ?? json['currentStock'] ?? 0).toString()) ?? 0,
        rawPackSize: int.tryParse(json['packSize']?.toString() ?? '') ??
            int.tryParse(json['packCount']?.toString() ?? '') ??
            0,
        rawAllowLooseSale: json.containsKey('allowLooseSale')
            ? (json['allowLooseSale'] == true)
            : null,
        packingDisplayStr: json['packingDisplay'] as String? ??
            json['packing_display'] as String? ??
            '',
      );

  factory Product.fromDb(Map<String, dynamic> row) => Product(
        barcode: row['barcode'] as String,
        name: row['name'] as String,
        mrp: (row['mrp'] as num).toDouble(),
        sellingRate: (row['selling_rate'] as num?)?.toDouble() ?? 0.0,
        wholesaleRate: (row['wholesale_rate'] as num?)?.toDouble(),
        taxPercent: (row['tax_percent'] as num).toDouble(),
        unitCode: row['unit_code'] as String? ?? '',
        category: row['category'] as String? ?? '',
        syncedAt: row['synced_at'] as String? ?? '',
        availableNetQty: (row['available_net_qty'] as num?)?.toInt() ?? 0,
        rawPackSize: (row['pack_size'] as num?)?.toInt() ?? 0,
        rawAllowLooseSale: row['allow_loose_sale'] != null
            ? (row['allow_loose_sale'] == 1)
            : null,
        packingDisplayStr: row['packing_display'] as String? ?? '',
      );

  Map<String, dynamic> toDbMap() => {
        'barcode': barcode,
        'name': name,
        'mrp': mrp,
        'selling_rate': sellingRate,
        'wholesale_rate': wholesaleRate,
        'tax_percent': taxPercent,
        'unit_code': unitCode,
        'category': category,
        'synced_at': syncedAt,
        'available_net_qty': availableNetQty,
        'pack_size': rawPackSize > 0 ? rawPackSize : packSize,
        'allow_loose_sale': allowLooseSale ? 1 : 0,
        'packing_display': packagingDisplay,
      };

  /// Returns authoritative pack size / multiplier from backend ERP, or parses
  /// packaging notation from name / unit. NEVER treats dosage strength (e.g. "650 TABLET", "500MG") as pack count.
  int get packSize {
    if (rawPackSize > 0) return rawPackSize;

    // 1. Try unitCode if it specifies packaging count (e.g. '10 TAB', '15 TABS', 'STRIP OF 10')
    if (unitCode.isNotEmpty) {
      final match = RegExp(r'(\d+)').firstMatch(unitCode);
      if (match != null) {
        final parsed = int.tryParse(match.group(1) ?? '');
        if (parsed != null && parsed > 0 && parsed <= 500) return parsed;
      }
    }

    // 2. Packaging notation in name:
    // Support: "Strip of 10", "Box of 100", "1x10", "1*10", "10's", "10s", "10 TAB", "15 TABS", "(10)", "10 CAP"
    final explicitPackMatch = RegExp(
      r"(?:strip\s+of\s+|box\s+of\s+|pack\s+of\s+|1\s*[xX*]\s*)(\d+)|"
      r"\b(\d+)\s*'\s*s\b|"
      r"\b(\d+)\s*s\b|"
      r"(?:\(|\b)(\d+)\s*(?:tab|tablet|cap|capsule|pill|pc|nos|strip)s?(?:\)|\b)",
      caseSensitive: false,
    ).allMatches(name);

    for (final match in explicitPackMatch) {
      final digits = match.group(1) ?? match.group(2) ?? match.group(3) ?? match.group(4);
      if (digits != null) {
        final parsed = int.tryParse(digits);
        if (parsed != null && parsed > 1) {
          final isExplicitWrapper = match.group(1) != null || match.group(2) != null || match.group(3) != null;
          if (isExplicitWrapper && parsed <= 500) {
            return parsed;
          }
          // Do not treat dosage strengths (e.g. 8 in "SILOTIME 8", 650 in "DOLO 650", 100 in "JANUVIA 100") as pack size
          final isDosageNumber = {1, 2, 4, 5, 8, 10, 16, 20, 25, 40, 50, 75, 100, 125, 150, 200, 250, 300, 400, 500, 625, 650, 800, 1000}.contains(parsed);
          // Only accept group(4) if it's accompanied by explicit packaging keywords and not a common medicine dosage strength
          if (!isDosageNumber && parsed <= 120) {
            return parsed;
          }
        }
      }
    }

    return 1;
  }

  /// Whether loose sale is permitted for this item.
  /// If provided directly by backend ERP, honors that setting.
  /// If packSize == 1, single-unit sale is always allowed.
  /// Multi-unit strips/packs without loose permission require whole pack sale.
  bool get allowLooseSale {
    if (rawAllowLooseSale != null) return rawAllowLooseSale!;
    if (packSize <= 1) return true;
    final lower = unitCode.toLowerCase();
    if (lower.contains('loose') || lower.contains('pc') || lower.contains('piece')) {
      return true;
    }
    return false;
  }

  /// Display string for packaging (e.g. "Pack of 10" or "Strip of 15")
  String get packagingDisplay {
    final cleanStr = packingDisplayStr.trim();
    final lower = cleanStr.toLowerCase();

    // If cleanStr is just a unit word without a quantity count (e.g. "STRIP", "TAB", "TABLET", "CAP", "CAPSULE", "NOS", "PIECE", "1 Unit")
    // and packSize > 1, show "Pack of $packSize" instead of just "STRIP"
    final isBareUnit = lower == 'strip' ||
        lower == 'tab' ||
        lower == 'tablet' ||
        lower == 'tabs' ||
        lower == 'tablets' ||
        lower == 'cap' ||
        lower == 'capsule' ||
        lower == 'caps' ||
        lower == 'capsules' ||
        lower == 'nos' ||
        lower == 'piece' ||
        lower == 'pcs' ||
        lower == '1 unit';

    if (cleanStr.isNotEmpty && !isBareUnit) {
      return cleanStr;
    }
    if (packSize > 1) return 'Pack of $packSize';
    if (cleanStr.isNotEmpty) return cleanStr;
    if (unitCode.isNotEmpty) return unitCode;
    return '1 Unit';
  }

  @override
  String toString() => 'Product($barcode, $name, ₹$mrp, pack: $packSize)';
}
