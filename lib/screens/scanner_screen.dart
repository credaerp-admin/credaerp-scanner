// lib/screens/scanner_screen.dart
// Hero screen: full-screen camera barcode scanner for the paired POS.

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import '../app_theme.dart';
import '../models/product.dart';
import '../models/ws_message.dart';
import '../providers/connection_provider.dart';
import '../providers/scanner_provider.dart';
import '../services/websocket_service.dart';
import '../widgets/variant_picker_sheet.dart';

class ScannerScreen extends StatefulWidget {
  final bool isActive;
  const ScannerScreen({super.key, this.isActive = true});

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen>
    with WidgetsBindingObserver {
  final MobileScannerController _scannerCtrl = MobileScannerController(
    autoStart: false,
    detectionSpeed: DetectionSpeed.normal,
    facing: CameraFacing.back,
    torchEnabled: false,
  );

  bool _torchOn = false;
  bool _scanCooldown = false; // Prevent double-scan
  bool _itemBarcodeMode = false;
  bool _procurementBarcodeMode = false;
  bool _variantSheetOpen = false;
  Timer? _cooldownTimer;
  StreamSubscription<WsMessage>? _wsSub;

  final TextEditingController _manualCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _wsSub = context.read<WebSocketService>().messageStream.listen(_onWsMessage);
    // IndexedStack keeps this screen mounted even when another tab is shown.
    // Start the camera only when the Scanner tab is the active tab.
    if (widget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.isActive) _scannerCtrl.start();
      });
    }
  }

  void _onWsMessage(WsMessage msg) {
    if (msg.type != WsMessageType.variantSelectionRequired) return;
    if (!mounted || !widget.isActive || _variantSheetOpen) return;
    final itemJson = msg.payload['item'];
    final rawVariants = msg.payload['variants'];
    if (itemJson is! Map<String, dynamic> || rawVariants is! List) return;

    final product = Product.fromJson(itemJson);
    final variants = rawVariants
        .whereType<Map<String, dynamic>>()
        .map(VariantItemInfo.fromJson)
        .toList();
    if (variants.isEmpty) return;

    _variantSheetOpen = true;
    VariantPickerSheet.show(
      context: context,
      product: product,
      variants: variants,
      onSelectVariant: (variant, selectedQty) {
        context.read<ScannerProvider>().processScan(
              product.barcode,
              qty: selectedQty,
              variantId: variant.id,
            );
      },
    ).whenComplete(() {
      _variantSheetOpen = false;
    });
  }

  @override
  void didUpdateWidget(ScannerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive != oldWidget.isActive) {
      if (widget.isActive) {
        _scannerCtrl.start();
      } else {
        _scannerCtrl.stop();
      }
    }
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _scannerCtrl.dispose();
    _cooldownTimer?.cancel();
    _manualCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.isActive) {
      _scannerCtrl.start();
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden ||
        !widget.isActive) {
      _scannerCtrl.stop();
    }
  }

  // ── Scan Handling ─────────────────────────────────────────────────────────

  void _onBarcodeDetected(BarcodeCapture capture) {
    if (_scanCooldown) return;
    final barcode = capture.barcodes.firstOrNull?.rawValue;
    if (barcode == null || barcode.isEmpty) return;

    _onScanConfirmed(barcode);
  }

  void _onScanConfirmed(String barcode, {int qty = 1}) {
    _scanCooldown = true;
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _scanCooldown = false);
    });

    // Haptic feedback for scan success (immediate physical response)
    HapticFeedback.mediumImpact();

    final provider = context.read<ScannerProvider>();
    if (_itemBarcodeMode) {
      provider.sendBarcodeToItemForm(barcode);
    } else if (_procurementBarcodeMode) {
      provider.sendBarcodeToProcurement(barcode);
    } else {
      provider.processScan(barcode, qty: qty);
    }
  }

  void _onManualSubmit() {
    final barcode = _manualCtrl.text.trim();
    if (barcode.isEmpty) return;
    _manualCtrl.clear();
    _onScanConfirmed(barcode);
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final connProvider = context.watch<ConnectionProvider>();
    final scanProvider = context.watch<ScannerProvider>();

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // ── Camera view ────────────────────────────────────────────────
          MobileScanner(
            controller: _scannerCtrl,
            onDetect: _onBarcodeDetected,
          ),

          // ── Scanner overlay frame ──────────────────────────────────────
          _ScannerOverlay(),

          // ── Ready Indicator ────────────────────────────────────────────
          Positioned(
            top: MediaQuery.of(context).size.height * 0.25,
            left: 0,
            right: 0,
            child: Center(
              child: AnimatedOpacity(
                opacity: _scanCooldown ? 0.0 : 1.0,
                duration: const Duration(milliseconds: 300),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text('Ready to scan',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ),
            ),
          ),

          // ── Top bar (connection status + torch) ────────────────────────
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  ConnectionStatusPill(
                    isConnected: connProvider.isConnected,
                    isConnecting: connProvider.isConnecting,
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: _itemBarcodeMode
                        ? 'Sending scans to desktop item form'
                        : 'Send scans to desktop item form',
                    icon: Icon(
                      Icons.input_rounded,
                      color: _itemBarcodeMode ? Colors.lightGreenAccent : Colors.white,
                    ),
                    onPressed: () => setState(() => _itemBarcodeMode = !_itemBarcodeMode),
                  ),
                  IconButton(
                    tooltip: _procurementBarcodeMode
                        ? 'Sending scans to desktop procurement'
                        : 'Send scans to desktop procurement',
                    icon: Icon(
                      Icons.inventory_2_rounded,
                      color: _procurementBarcodeMode ? Colors.orangeAccent : Colors.white,
                    ),
                    onPressed: () => setState(() {
                      _procurementBarcodeMode = !_procurementBarcodeMode;
                      if (_procurementBarcodeMode) _itemBarcodeMode = false;
                    }),
                  ),
                  // Torch toggle
                  IconButton(
                    icon: Icon(
                      _torchOn ? Icons.flash_on : Icons.flash_off,
                      color: _torchOn ? Colors.yellow : Colors.white,
                    ),
                    onPressed: () {
                      _scannerCtrl.toggleTorch();
                      setState(() => _torchOn = !_torchOn);
                    },
                  ),
                ],
              ),
            ),
          ),
          if (_itemBarcodeMode)
            Positioned(
              top: MediaQuery.of(context).padding.top + 56,
              left: 16,
              right: 16,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.green.shade900.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Item form mode: scans fill the desktop Barcode / SKU field',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            ),

          // ── Fast Scan Toast ──────────────────────────────────────────────
          if (scanProvider.lastScan != null)
            Positioned(
              bottom: 80,
              left: 20,
              right: 20,
              child: _ScanToast(lastScan: scanProvider.lastScan!),
            ),

          // ── Manual entry bar at bottom ─────────────────────────────────
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Container(
                color: Colors.black.withValues(alpha: 0.7),
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _manualCtrl,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          hintText: 'Enter barcode manually…',
                          hintStyle: const TextStyle(
                              color: Colors.white54, fontSize: 14),
                          fillColor: Colors.white12,
                          filled: true,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide.none),
                        ),
                        keyboardType: TextInputType.text,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _onManualSubmit(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon:
                          const Icon(Icons.send, color: AppTheme.primaryLight),
                      onPressed: _onManualSubmit,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_procurementBarcodeMode)
            Positioned(
              top: MediaQuery.of(context).padding.top + 56,
              left: 16,
              right: 16,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.deepOrange.shade900.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Procurement mode: scans select items in the desktop purchase screen',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Fast Scan Toast ───────────────────────────────────────────────────────────

class _ScanToast extends StatelessWidget {
  final LastScanInfo lastScan;
  const _ScanToast({required this.lastScan});

  @override
  Widget build(BuildContext context) {
    final isFound = lastScan.result == ScanResult.found;
    final isNotFound = lastScan.result == ScanResult.notFound;
    final isDisconnected = lastScan.result == ScanResult.disconnected;
    final isShiftClosed = lastScan.result == ScanResult.shiftClosed;
    final isError = lastScan.result == ScanResult.error;
    final isSentToItemForm = lastScan.result == ScanResult.sentToItemForm;
    final isSentToProcurement = lastScan.result == ScanResult.sentToProcurement;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 10)],
      ),
      child: Row(
        children: [
          if (isFound)
            const Icon(Icons.check_circle, color: AppTheme.success, size: 28)
          else if (isNotFound)
            const Icon(Icons.warning_amber_rounded,
                color: AppTheme.warning, size: 28)
          else if (isSentToItemForm)
            const Icon(Icons.check_circle, color: AppTheme.success, size: 28)
          else if (isSentToProcurement)
            const Icon(Icons.check_circle, color: AppTheme.success, size: 28)
          else if (isDisconnected || isShiftClosed || isError)
            const Icon(Icons.error_outline, color: AppTheme.error, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isFound && lastScan.product != null) ...[
                  Text(lastScan.product!.name,
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 15)),
                  Text(
                      '₹${lastScan.product!.effectivePrice(context.read<ConnectionProvider>().isPharmacy).toStringAsFixed(2)} | Qty: ${lastScan.qty}',
                      style: const TextStyle(
                          color: AppTheme.primary, fontSize: 13)),
                  const SizedBox(height: 4),
                  const Text('Scan again to increase qty',
                      style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 11,
                          fontStyle: FontStyle.italic)),
                ] else if (isSentToItemForm) ...[
                  const Text('Barcode sent to desktop',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  Text(lastScan.barcode,
                      style: const TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                ] else if (isNotFound) ...[
                  const Text('Item Not Found',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  Text(lastScan.barcode,
                      style: const TextStyle(
                          color: AppTheme.textMuted, fontSize: 12)),
                ] else if (isShiftClosed) ...[
                  const Text('Till is Closed',
                      style: TextStyle(
                          fontWeight: FontWeight.bold, color: AppTheme.error)),
                  const Text('Please open a shift',
                      style:
                          TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                ] else if (isDisconnected) ...[
                  const Text('Scan Rejected',
                      style: TextStyle(
                          fontWeight: FontWeight.bold, color: AppTheme.error)),
                  Text(lastScan.errorMessage ?? 'Desktop POS is not connected',
                      style: const TextStyle(
                          color: AppTheme.textMuted, fontSize: 12)),
                ] else if (isError) ...[
                  const Text('Action Blocked',
                      style: TextStyle(
                          fontWeight: FontWeight.bold, color: AppTheme.error)),
                  Text(lastScan.errorMessage ?? 'Unknown Error',
                      style: const TextStyle(
                          color: AppTheme.textMuted, fontSize: 12)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Scanner Overlay ───────────────────────────────────────────────────────────

class _ScannerOverlay extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final scanArea = size.width * 0.7;
    final top = (size.height - scanArea) / 2 - 40;

    return Stack(
      children: [
        // Dark overlay with hole
        ColorFiltered(
          colorFilter: const ColorFilter.mode(
            Colors.black54,
            BlendMode.srcOut,
          ),
          child: Stack(
            children: [
              Container(
                  decoration: const BoxDecoration(
                      color: Colors.black,
                      backgroundBlendMode: BlendMode.dstOut)),
              Positioned(
                left: (size.width - scanArea) / 2,
                top: top,
                child: Container(
                  width: scanArea,
                  height: scanArea,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
        ),
        // Corner brackets
        Positioned(
          left: (size.width - scanArea) / 2,
          top: top,
          child: _corners(scanArea),
        ),
      ],
    );
  }

  Widget _corners(double size) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _CornerPainter()),
      );
}

class _CornerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppTheme.primaryLight
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const len = 28.0;
    const r = 10.0;

    // Top-left
    canvas.drawLine(const Offset(r, 0), const Offset(r + len, 0), paint);
    canvas.drawLine(const Offset(0, r), const Offset(0, r + len), paint);
    canvas.drawArc(
        const Rect.fromLTWH(0, 0, r * 2, r * 2), -1.57, -1.57, false, paint);

    // Top-right
    canvas.drawLine(
        Offset(size.width - r - len, 0), Offset(size.width - r, 0), paint);
    canvas.drawLine(Offset(size.width, r), Offset(size.width, r + len), paint);
    canvas.drawArc(Rect.fromLTWH(size.width - r * 2, 0, r * 2, r * 2), -1.57,
        1.57, false, paint);

    // Bottom-left
    canvas.drawLine(
        Offset(r, size.height), Offset(r + len, size.height), paint);
    canvas.drawLine(
        Offset(0, size.height - r), Offset(0, size.height - r - len), paint);
    canvas.drawArc(Rect.fromLTWH(0, size.height - r * 2, r * 2, r * 2), 1.57,
        1.57, false, paint);

    // Bottom-right
    canvas.drawLine(Offset(size.width - r - len, size.height),
        Offset(size.width - r, size.height), paint);
    canvas.drawLine(Offset(size.width, size.height - r),
        Offset(size.width, size.height - r - len), paint);
    canvas.drawArc(
        Rect.fromLTWH(size.width - r * 2, size.height - r * 2, r * 2, r * 2),
        0,
        1.57,
        false,
        paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
