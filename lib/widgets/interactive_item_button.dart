import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../app_theme.dart';

/// Modern Flipkart-grade interactive item action button.
/// Transforms from [+ ADD] / [+ PROCURE] into [- QTY +] stepper.
class InteractiveItemButton extends StatelessWidget {
  final int quantity;
  final bool isOutOfStock;
  final VoidCallback onAdd;
  final VoidCallback? onIncrement;
  final VoidCallback onDecrement;
  final Color? activeColor;
  final double height;
  final double minWidth;

  const InteractiveItemButton({
    super.key,
    required this.quantity,
    this.isOutOfStock = false,
    required this.onAdd,
    this.onIncrement,
    required this.onDecrement,
    this.activeColor,
    this.height = 34,
    this.minWidth = 92,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveColor = activeColor ??
        (isOutOfStock ? const Color(0xFFD97706) : AppTheme.advanceBlue);

    if (quantity <= 0) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            HapticFeedback.lightImpact();
            onAdd();
          },
          borderRadius: BorderRadius.circular(8),
          child: Container(
            height: height,
            constraints: BoxConstraints(minWidth: minWidth),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: isOutOfStock
                  ? const Color(0xFFFFFBEB)
                  : effectiveColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isOutOfStock
                    ? const Color(0xFFF59E0B)
                    : effectiveColor.withValues(alpha: 0.6),
                width: 1.4,
              ),
              boxShadow: [
                BoxShadow(
                  color: effectiveColor.withValues(alpha: 0.08),
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  isOutOfStock ? Icons.pending_actions : Icons.add,
                  size: 14,
                  color: effectiveColor,
                ),
                const SizedBox(width: 4),
                Text(
                  isOutOfStock ? 'PROCURE' : 'ADD',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                    color: effectiveColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // When quantity > 0: active Flipkart stepper
    return Material(
      color: Colors.transparent,
      child: Container(
        height: height,
        constraints: BoxConstraints(minWidth: minWidth),
        decoration: BoxDecoration(
          color: effectiveColor,
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: effectiveColor.withValues(alpha: 0.3),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            InkWell(
              onTap: () {
                HapticFeedback.lightImpact();
                onDecrement();
              },
              borderRadius: const BorderRadius.horizontal(left: Radius.circular(8)),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                child: Icon(Icons.remove, size: 15, color: Colors.white),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '$quantity',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 13,
                ),
              ),
            ),
            InkWell(
              onTap: () {
                HapticFeedback.lightImpact();
                (onIncrement ?? onAdd)();
              },
              borderRadius: const BorderRadius.horizontal(right: Radius.circular(8)),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                child: Icon(Icons.add, size: 15, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
