import 'package:flutter/material.dart';
import '../app_theme.dart';
import '../models/product.dart';

class VariantItemInfo {
  final int id;
  final String variantName;
  final String sku;
  final String size;
  final String color;
  final String barcode;
  final double mrp;
  final double sellingPrice;
  final int currentStock;

  const VariantItemInfo({
    required this.id,
    required this.variantName,
    this.sku = '',
    this.size = '',
    this.color = '',
    this.barcode = '',
    this.mrp = 0.0,
    this.sellingPrice = 0.0,
    this.currentStock = 0,
  });

  factory VariantItemInfo.fromJson(Map<String, dynamic> json) {
    return VariantItemInfo(
      id: int.tryParse('${json['id']}') ?? 0,
      variantName: json['variantName']?.toString() ?? '',
      sku: json['sku']?.toString() ?? '',
      size: json['size']?.toString() ?? '',
      color: json['color']?.toString() ?? '',
      barcode: json['barcode']?.toString() ?? '',
      mrp: double.tryParse('${json['mrp']}') ?? 0.0,
      sellingPrice: double.tryParse('${json['sellingPrice']}') ??
          double.tryParse('${json['sellingRate']}') ??
          double.tryParse('${json['mrp']}') ??
          0.0,
      currentStock: int.tryParse('${json['currentStock']}') ?? 0,
    );
  }

  String get displayTitle {
    if (variantName.isNotEmpty) return variantName;
    final parts = [size, color].where((s) => s.isNotEmpty).toList();
    return parts.isNotEmpty ? parts.join(' / ') : (sku.isNotEmpty ? sku : 'Variant #$id');
  }
}

class VariantPickerSheet extends StatefulWidget {
  final Product product;
  final List<VariantItemInfo> variants;
  final void Function(VariantItemInfo variant, int quantity) onSelectVariant;

  const VariantPickerSheet({
    super.key,
    required this.product,
    required this.variants,
    required this.onSelectVariant,
  });

  static Future<void> show({
    required BuildContext context,
    required Product product,
    required List<VariantItemInfo> variants,
    required void Function(VariantItemInfo variant, int quantity) onSelectVariant,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => VariantPickerSheet(
        product: product,
        variants: variants,
        onSelectVariant: onSelectVariant,
      ),
    );
  }

  @override
  State<VariantPickerSheet> createState() => _VariantPickerSheetState();
}

class _VariantPickerSheetState extends State<VariantPickerSheet> {
  VariantItemInfo? _selectedVariant;
  int _qty = 1;
  String _sizeFilter = 'ALL';
  String _colorFilter = 'ALL';

  @override
  void initState() {
    super.initState();
    if (widget.variants.isNotEmpty) {
      _selectedVariant = widget.variants.firstWhere(
        (v) => v.currentStock > 0,
        orElse: () => widget.variants.first,
      );
    }
  }

  List<String> get _distinctSizes {
    final set = {'ALL'};
    for (final v in widget.variants) {
      if (v.size.isNotEmpty) set.add(v.size);
    }
    return set.toList();
  }

  List<String> get _distinctColors {
    final set = {'ALL'};
    for (final v in widget.variants) {
      if (v.color.isNotEmpty) set.add(v.color);
    }
    return set.toList();
  }

  List<VariantItemInfo> get _filteredVariants {
    return widget.variants.where((v) {
      final matchSize = _sizeFilter == 'ALL' || v.size == _sizeFilter;
      final matchColor = _colorFilter == 'ALL' || v.color == _colorFilter;
      return matchSize && matchColor;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final sizes = _distinctSizes;
    final colors = _distinctColors;
    final list = _filteredVariants;

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        top: 20,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.textMain,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Select Garment Variant (Size & Color)',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.textMuted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Size Filter Bar (if multiple sizes)
          if (sizes.length > 2) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: sizes.map((s) {
                  final isSelected = _sizeFilter == s;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(s == 'ALL' ? 'All Sizes' : 'Size: $s'),
                      selected: isSelected,
                      selectedColor: AppTheme.primary.withValues(alpha: 0.15),
                      labelStyle: TextStyle(
                        color: isSelected ? AppTheme.primary : AppTheme.textMain,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                        fontSize: 12,
                      ),
                      onSelected: (_) {
                        setState(() => _sizeFilter = s);
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 8),
          ],

          // Color Filter Bar (if multiple colors)
          if (colors.length > 2) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: colors.map((c) {
                  final isSelected = _colorFilter == c;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(c == 'ALL' ? 'All Colors' : c),
                      selected: isSelected,
                      selectedColor: AppTheme.primary.withValues(alpha: 0.15),
                      labelStyle: TextStyle(
                        color: isSelected ? AppTheme.primary : AppTheme.textMain,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                        fontSize: 12,
                      ),
                      onSelected: (_) {
                        setState(() => _colorFilter = c);
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Variants List
          Flexible(
            child: list.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('No variants match selected size/color filter.'),
                    ),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (ctx, i) {
                      final v = list[i];
                      final isSelected = _selectedVariant?.id == v.id;
                      final inStock = v.currentStock > 0;

                      return InkWell(
                        onTap: inStock
                            ? () {
                                setState(() {
                                  _selectedVariant = v;
                                  if (_qty > v.currentStock) {
                                    _qty = v.currentStock > 0 ? v.currentStock : 1;
                                  }
                                });
                              }
                            : null,
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? AppTheme.primary.withValues(alpha: 0.08)
                                : Colors.grey.shade50,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected ? AppTheme.primary : Colors.grey.shade300,
                              width: isSelected ? 2 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              // Size Badge
                              Container(
                                width: 44,
                                height: 44,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: isSelected ? AppTheme.primary : Colors.grey.shade200,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  v.size.isNotEmpty ? v.size : 'STD',
                                  style: TextStyle(
                                    color: isSelected ? Colors.white : Colors.black87,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),

                              // Details
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      v.displayTitle,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                        color: isSelected ? AppTheme.primary : AppTheme.textMain,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'SKU: ${v.sku.isNotEmpty ? v.sku : '-'} | ₹ ${v.sellingPrice > 0 ? v.sellingPrice.toStringAsFixed(2) : v.mrp.toStringAsFixed(2)}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppTheme.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              // Stock badge
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: inStock
                                      ? AppTheme.success.withValues(alpha: 0.15)
                                      : AppTheme.error.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  inStock ? 'Stock: ${v.currentStock}' : 'Out of Stock',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: inStock ? AppTheme.success : AppTheme.error,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),

          const SizedBox(height: 16),

          // Quantity Counter & Confirm Button
          if (_selectedVariant != null) ...[
            Row(
              children: [
                const Text(
                  'Quantity:',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
                const Spacer(),
                Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey.shade300),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove, size: 18),
                        onPressed: _qty > 1 ? () => setState(() => _qty--) : null,
                      ),
                      Text(
                        '$_qty',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      IconButton(
                        icon: const Icon(Icons.add, size: 18),
                        onPressed: _qty < _selectedVariant!.currentStock
                            ? () => setState(() => _qty++)
                            : null,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _selectedVariant!.currentStock > 0
                  ? () {
                      final selected = _selectedVariant!;
                      final clampedQty = _qty > selected.currentStock
                          ? selected.currentStock
                          : _qty;
                      Navigator.pop(context);
                      widget.onSelectVariant(selected, clampedQty);
                    }
                  : null,
              icon: const Icon(Icons.add_shopping_cart),
              label: Text(
                _selectedVariant!.currentStock > 0
                    ? 'Add ${_selectedVariant!.displayTitle} ($_qty) to Cart'
                    : 'Out of Stock',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.success,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
