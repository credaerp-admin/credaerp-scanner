import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../app_theme.dart';
import '../models/product.dart';
import '../providers/connection_provider.dart';

/// Payload passed to [MedicineActionSheet.onAddToPosCart].
/// [packs] is the number of full packs (0 when selling loose units).
/// [looseUnits] is the loose unit count (0 when selling full packs).
class PosCartAction {
  final int packs;
  final int looseUnits;
  const PosCartAction({required this.packs, required this.looseUnits});
  bool get isLooseMode => looseUnits > 0;
}

/// Modern Flipkart-grade modal sheet for adding a medicine.
/// Provides cashiers with clear pack-size aware quantity selection,
/// batch selection, and seamless routing to either:
/// 1. POS Live Bill (Emerald Green)
/// 2. Advance Order (Royal Blue)
class MedicineActionSheet extends StatefulWidget {
  final Product product;
  final int initialPacks;
  final ValueChanged<PosCartAction> onAddToPosCart;
  final ValueChanged<int> onAddToAdvanceOrder;

  const MedicineActionSheet({
    super.key,
    required this.product,
    this.initialPacks = 1,
    required this.onAddToPosCart,
    required this.onAddToAdvanceOrder,
  });

  static Future<void> show({
    required BuildContext context,
    required Product product,
    int initialPacks = 1,
    required ValueChanged<PosCartAction> onAddToPosCart,
    required ValueChanged<int> onAddToAdvanceOrder,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MedicineActionSheet(
        product: product,
        initialPacks: initialPacks,
        onAddToPosCart: onAddToPosCart,
        onAddToAdvanceOrder: onAddToAdvanceOrder,
      ),
    );
  }

  @override
  State<MedicineActionSheet> createState() => _MedicineActionSheetState();
}

class _MedicineActionSheetState extends State<MedicineActionSheet> {
  late int _packCount;
  bool _isLooseMode = false;
  late int _looseUnits;

  @override
  void initState() {
    super.initState();
    _packCount = widget.initialPacks > 0 ? widget.initialPacks : 1;
    _looseUnits = widget.product.packSize > 0 ? widget.product.packSize : 1;
  }

  int get _effectiveTotalUnits {
    if (_isLooseMode) {
      return _looseUnits;
    }
    return _packCount * widget.product.packSize;
  }

  double get _effectiveEstimatedPrice {
    final packSize = widget.product.packSize > 0 ? widget.product.packSize : 1;
    final totalUnits = _effectiveTotalUnits;
    final conn = context.read<ConnectionProvider>();
    return (widget.product.effectivePrice(conn.isPharmacy, isWholesale: conn.isWholesaleMode) * totalUnits) / packSize;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final isOutOfStock = p.availableNetQty <= 0;
    final conn = context.watch<ConnectionProvider>();
    final isPosConnected = conn.isConnected;
    final packSize = p.packSize;
    final allowLoose = p.allowLooseSale;

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Color(0x29000000),
            blurRadius: 20,
            offset: Offset(0, -4),
          ),
        ],
      ),
      padding: EdgeInsets.only(
        top: 12,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFCBD5E1),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),

          if (!isPosConnected)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFEE2E2),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFCA5A5)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.wifi_off_rounded, size: 16, color: Color(0xFFDC2626)),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Terminal Offline: Connect to Desktop POS to add or procure items.',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFB91C1C),
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Header: Name & Price
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isOutOfStock
                        ? [const Color(0xFFFDE68A), const Color(0xFFF59E0B)]
                        : [const Color(0xFFE0E7FF), const Color(0xFFC7D2FE)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  conn.isPharmacy ? Icons.medication_rounded : Icons.checkroom_rounded,
                  color: isOutOfStock ? const Color(0xFFB45309) : const Color(0xFF4338CA),
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textMain,
                        letterSpacing: -0.2,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        if (p.category.isNotEmpty) ...[
                          Flexible(
                            child: Text(
                              p.category,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppTheme.textMuted,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            p.packagingDisplay,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, color: AppTheme.textMuted),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),

          const SizedBox(height: 14),
          const Divider(height: 1, color: AppTheme.border),
          const SizedBox(height: 14),

          // Stock and Pricing Info
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: isOutOfStock ? const Color(0xFFFFFBEB) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isOutOfStock ? const Color(0xFFFDE68A) : const Color(0xFFE2E8F0),
              ),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isOutOfStock ? Icons.warning_amber_rounded : Icons.check_circle_outline_rounded,
                      size: 16,
                      color: isOutOfStock ? const Color(0xFFD97706) : const Color(0xFF16A34A),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isOutOfStock
                          ? 'Out of Stock (${p.availableNetQty})'
                          : 'Available Stock: ${p.availableNetQty} units',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: isOutOfStock ? const Color(0xFFB45309) : const Color(0xFF15803D),
                      ),
                    ),
                  ],
                ),
                Text(
                  () {
                    final eff = p.effectivePrice(conn.isPharmacy, isWholesale: conn.isWholesaleMode);
                    final base = packSize > 1
                        ? '₹${eff.toStringAsFixed(2)}/pack (₹${(eff / packSize).toStringAsFixed(2)}/u)'
                        : '₹${eff.toStringAsFixed(2)}/unit';
                    if (!conn.isPharmacy && eff > 0 && eff < p.mrp) {
                      return '$base (MRP ₹${p.mrp.toStringAsFixed(2)})';
                    }
                    return base;
                  }(),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textMain,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Pack-only badge when loose sale is disabled
          if (packSize > 1 && !allowLoose)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.lock_outline, size: 14, color: Color(0xFFB45309)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Pack Sale Only ($packSize units/pack • Loose sale not permitted)',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF92400E),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // Loose Sale toggle if permitted
          if (packSize > 1 && allowLoose)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  ChoiceChip(
                    label: Text('Full Pack ($packSize units)'),
                    selected: !_isLooseMode,
                    selectedColor: AppTheme.primary.withValues(alpha: 0.15),
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: !_isLooseMode ? AppTheme.primary : AppTheme.textMuted,
                    ),
                    onSelected: (val) {
                      if (val) setState(() => _isLooseMode = false);
                    },
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('Loose Sale (Units)'),
                    selected: _isLooseMode,
                    selectedColor: AppTheme.advanceBlue.withValues(alpha: 0.15),
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: _isLooseMode ? AppTheme.advanceBlue : AppTheme.textMuted,
                    ),
                    onSelected: (val) {
                      if (val) setState(() => _isLooseMode = true);
                    },
                  ),
                ],
              ),
            ),

          // Pack-Size Aware Stepper
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _isLooseMode ? 'Units to Add' : 'Packs to Add (Pack of $packSize)',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textMain,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Total: $_effectiveTotalUnits units • ₹${_effectiveEstimatedPrice.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primary,
                    ),
                  ),
                ],
              ),

              // Stepper
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.remove, size: 18),
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        setState(() {
                          if (_isLooseMode) {
                            if (_looseUnits > 1) _looseUnits--;
                          } else {
                            if (_packCount > 1) _packCount--;
                          }
                        });
                      },
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      constraints: const BoxConstraints(minWidth: 40),
                      child: Text(
                        _isLooseMode ? '$_looseUnits' : '$_packCount',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: AppTheme.textMain,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add, size: 18),
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        setState(() {
                          if (_isLooseMode) {
                            _looseUnits++;
                          } else {
                            _packCount++;
                          }
                        });
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),

          // ── Dual Destination Buttons ─────────────────────────────────────
          // 1. Add to POS Live Bill (Emerald Green)
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              onPressed: () {
                if (!isPosConnected) {
                  HapticFeedback.heavyImpact();
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Row(
                        children: [
                          Icon(Icons.wifi_off_rounded, color: Colors.white, size: 20),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Terminal Offline! Please come online and connect to Desktop POS first.',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                      backgroundColor: Color(0xFFDC2626),
                      duration: Duration(seconds: 4),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                  return;
                }
                if (isOutOfStock) return;
                HapticFeedback.mediumImpact();
                Navigator.pop(context);
                // Send PosCartAction carrying pack count OR loose unit count
                widget.onAddToPosCart(
                  _isLooseMode
                      ? PosCartAction(packs: 0, looseUnits: _looseUnits)
                      : PosCartAction(packs: _packCount, looseUnits: 0),
                );
              },
              icon: const Icon(Icons.shopping_cart_checkout, size: 19),
              label: Text(
                !isPosConnected
                    ? 'POS Offline (Connect Terminal)'
                    : isOutOfStock
                        ? 'Out of Stock for POS Bill'
                        : _isLooseMode
                            ? 'Add $_looseUnits Unit${_looseUnits == 1 ? '' : 's'} to POS Bill • ₹${_effectiveEstimatedPrice.toStringAsFixed(2)}'
                            : 'Add $_packCount Pack${_packCount == 1 ? '' : 's'} to POS Bill • ₹${_effectiveEstimatedPrice.toStringAsFixed(2)}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13.5,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: !isPosConnected ? Colors.grey : const Color(0xFF16A34A),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),

          const SizedBox(height: 10),

          // 2. Add to Advance Order (Royal Blue)
          SizedBox(
            width: double.infinity,
            height: 48,
            child: OutlinedButton.icon(
              onPressed: () {
                if (!isPosConnected) {
                  HapticFeedback.heavyImpact();
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Row(
                        children: [
                          Icon(Icons.wifi_off_rounded, color: Colors.white, size: 20),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Terminal Offline! Please come online and connect to Desktop POS first.',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                      backgroundColor: Color(0xFFDC2626),
                      duration: Duration(seconds: 4),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                  return;
                }
                HapticFeedback.mediumImpact();
                Navigator.pop(context);
                widget.onAddToAdvanceOrder(_effectiveTotalUnits);
              },
              icon: const Icon(Icons.assignment_outlined, size: 19),
              label: Text(
                _isLooseMode
                    ? 'Add $_looseUnits Units to Advance Order • ₹${_effectiveEstimatedPrice.toStringAsFixed(2)}'
                    : 'Add $_effectiveTotalUnits Units to Advance Order • ₹${_effectiveEstimatedPrice.toStringAsFixed(2)}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13.5,
                ),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.advanceBlue,
                side: const BorderSide(color: AppTheme.advanceBlue, width: 1.5),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
