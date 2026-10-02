// lib/screens/cart_screen.dart
// Mirrors the desktop's live cart state. All changes send commands to desktop.

import 'dart:convert' as convert;
import 'dart:io' as io;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import '../app_theme.dart';
import '../models/cart_item.dart';
import '../providers/cart_provider.dart';
import '../providers/connection_provider.dart';
import '../providers/scanner_provider.dart';

class CartScreen extends StatefulWidget {
  const CartScreen({super.key});

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  @override
  void initState() {
    super.initState();
    // Use addPostFrameCallback to safely show dialog after build if needed
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final cartProvider = context.read<CartProvider>();
      cartProvider.addListener(_onCartUpdate);
    });
  }

  @override
  void dispose() {
    // Need to safely remove listener (or rely on provider disposal)
    super.dispose();
  }

  void _onCartUpdate() {
    if (!mounted) return;
    final cartProvider = context.read<CartProvider>();

    // Check for errors
    if (cartProvider.lastError != null) {
      final msg = cartProvider.lastError!;
      cartProvider
          .clearLastError(); // Clear immediately so it doesn't show again

      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Row(
          children: [
            const Icon(Icons.error_outline, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(child: Text(msg)),
          ],
        ),
        backgroundColor: AppTheme.error,
        behavior: SnackBarBehavior.floating,
      ));
    }

    // Check for success
    if (cartProvider.lastInvoiceNo != null) {
      final invoiceNo = cartProvider.lastInvoiceNo!;
      final receiptText = cartProvider.lastReceiptText;
      final pdfBase64 = cartProvider.lastPdfBase64; // capture before clear
      final customerName = cartProvider.lastCustomerName;
      final customerPhone = cartProvider.lastCustomerPhone;
      final whatsappMessage = cartProvider.lastWhatsappMessage;
      cartProvider.clearLastInvoice();

      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.check_circle, color: AppTheme.success, size: 28),
              SizedBox(width: 8),
              Text('Bill Generated'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Bill #$invoiceNo has been successfully generated on the POS.',
                style: const TextStyle(fontSize: 15),
              ),
              if (receiptText != null && receiptText.isNotEmpty) ...[
                const SizedBox(height: 20),
                const Divider(height: 1),
                const SizedBox(height: 16),
                // ── Print Receipt ────────────────────────────────────────
                ElevatedButton.icon(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(ctx);
                    cartProvider.notifyBillAction(invoiceNo, 'PRINT');
                    // Any mobile receipt action also acknowledges the bill so
                    // the desktop confirmation and invoice preview both close.
                    cartProvider.acknowledgeBill(invoiceNo);
                    if (pdfBase64 != null && pdfBase64.isNotEmpty) {
                      try {
                        final bytes = convert.base64Decode(
                            pdfBase64.replaceAll(RegExp(r'\s+'), ''));
                        await Printing.layoutPdf(
                          onLayout: (_) async => bytes,
                          name: _invoicePdfFileName(invoiceNo),
                        );
                      } catch (e) {
                        messenger.showSnackBar(
                          const SnackBar(
                              content: Text('Could not send to printer.')),
                        );
                      }
                    } else {
                      messenger.showSnackBar(
                        const SnackBar(
                            content: Text(
                                'Invoice PDF not available. Please try again.')),
                      );
                    }
                  },
                  icon: const Icon(Icons.print),
                  label: const Text('Print Receipt'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 48),
                  ),
                ),
                const SizedBox(height: 10),
                // ── Share Invoice ────────────────────────────────────────
                ElevatedButton.icon(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(ctx);
                    cartProvider.notifyBillAction(invoiceNo, 'SHARE');
                    // Close the desktop confirmation immediately, even if the
                    // Android share sheet is dismissed or unavailable.
                    cartProvider.acknowledgeBill(invoiceNo);
                    if (pdfBase64 != null && pdfBase64.isNotEmpty) {
                      try {
                        final bytes = convert.base64Decode(
                            pdfBase64.replaceAll(RegExp(r'\s+'), ''));
                        if (bytes.isEmpty) {
                          throw StateError('Invoice PDF is empty');
                        }
                        final fileName = _invoicePdfFileName(invoiceNo);
                        final message = _invoiceWhatsAppMessage(
                            invoiceNo, receiptText, customerName,
                            whatsappMessage);

                        // Android can target the customer's WhatsApp chat and
                        // attach the PDF in the same share intent. Other
                        // platforms use the standard share sheet below.
                        var sharedToWhatsApp = false;
                        if (customerPhone != null && customerPhone.isNotEmpty) {
                          final dir = await getTemporaryDirectory();
                          final file = io.File('${dir.path}/$fileName');
                          await file.writeAsBytes(bytes, flush: true);
                          sharedToWhatsApp = await _shareToWhatsApp(
                              file.path, customerPhone, message);
                        }
                        if (!sharedToWhatsApp) {
                          final shareResult =
                              await SharePlus.instance.share(ShareParams(
                            files: [
                              XFile.fromData(bytes,
                                  mimeType: 'application/pdf', name: fileName)
                            ],
                            text: message,
                            subject: 'Invoice $invoiceNo',
                          ));
                          if (shareResult.status ==
                              ShareResultStatus.unavailable) {
                            throw StateError(
                                'No application can share PDF files');
                          }
                        }
                      } catch (e) {
                        debugPrint('Invoice share failed: $e');
                        messenger.showSnackBar(
                          SnackBar(
                              content: Text('Could not share PDF invoice: $e')),
                        );
                      }
                    } else {
                      final encodedText = Uri.encodeComponent(receiptText);
                      final url = Uri.parse('https://wa.me/?text=$encodedText');
                      try {
                        await launchUrl(url,
                            mode: LaunchMode.externalApplication);
                      } catch (e) {
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text(
                                'Could not open WhatsApp. Please make sure it is installed.'),
                          ),
                        );
                      }
                    }
                  },
                  icon: const Icon(Icons.share),
                  label: const Text('Share Invoice'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 48),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
                  onPressed: () {
                cartProvider.notifyBillAction(invoiceNo, 'CLOSE');
                cartProvider.acknowledgeBill(invoiceNo);
                Navigator.pop(ctx);
              },
              child: const Text('OK', style: TextStyle(fontSize: 16)),
            ),
          ],
        ),
      );
    }
  }

  String _invoicePdfFileName(String invoiceNo) {
    // Invoice numbers may contain '/', which is a path separator on Android.
    final safeInvoiceNo = invoiceNo.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    return '$safeInvoiceNo.pdf';
  }

  String _invoiceWhatsAppMessage(
      String invoiceNo,
      String? receiptText,
      String? customerName,
      String? whatsappMessage) {
    if (whatsappMessage != null && whatsappMessage.trim().isNotEmpty) {
      return whatsappMessage;
    }
    final name = customerName != null && customerName.trim().isNotEmpty
        ? customerName.trim()
        : 'Customer';
    if (receiptText != null && receiptText.trim().isNotEmpty) {
      return 'Dear $name,\n\n$receiptText';
    }
    return 'Dear $name,\n\nPlease find your invoice $invoiceNo attached.';
  }

  Future<bool> _shareToWhatsApp(
      String filePath, String phone, String message) async {
    if (!io.Platform.isAndroid) return false;
    try {
      final result = await const MethodChannel('com.credaerp.pos/whatsapp')
          .invokeMethod<bool>('shareInvoice', {
        'filePath': filePath,
        'phone': phone,
        'message': message,
      });
      return result == true;
    } on PlatformException catch (e) {
      debugPrint('Direct WhatsApp share unavailable: ${e.message}');
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cartProvider = context.watch<CartProvider>();
    final connProvider = context.watch<ConnectionProvider>();
    final scanProvider = context.watch<ScannerProvider>();
    final items = cartProvider.items;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Current Cart'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ConnectionStatusPill(
              isConnected: connProvider.isConnected,
              isConnecting: connProvider.isConnecting,
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          // Pending scans banner
          if (scanProvider.pendingScanCount > 0)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
              color: AppTheme.warning.withValues(alpha: 0.15),
              child: Row(
                children: [
                  const Icon(Icons.cloud_queue,
                      color: AppTheme.warning, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    '${scanProvider.pendingScanCount} scans queued offline — will sync on reconnect',
                    style: const TextStyle(
                        fontSize: 13,
                        color: AppTheme.warning,
                        fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),

          // Cart items list
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.shopping_cart_outlined,
                            size: 64, color: Colors.grey[300]),
                        const SizedBox(height: 16),
                        Text(
                          connProvider.isConnected
                              ? 'Cart is empty\nScan products to add them'
                              : 'Not connected to desktop\nConnect first to see cart',
                          textAlign: TextAlign.center,
                          style:
                              TextStyle(color: Colors.grey[500], fontSize: 15),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (ctx, i) {
                      final item = items[i];
                      return _CartItemCard(
                          item: item, cartProvider: cartProvider);
                    },
                  ),
          ),

          // Summary footer
          if (items.isNotEmpty)
            Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                      color: Colors.black12,
                      blurRadius: 8,
                      offset: Offset(0, -2))
                ],
              ),
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                          '${cartProvider.itemCount} item${cartProvider.itemCount == 1 ? '' : 's'}',
                          style: const TextStyle(color: AppTheme.textMuted)),
                      Text(
                        '₹${cartProvider.grandTotal.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: connProvider.isConnected
                              ? () => _confirmClearCart(context, cartProvider)
                              : null,
                          icon: const Icon(Icons.delete_outline,
                              color: AppTheme.error),
                          label: const Text('Clear',
                              style: TextStyle(color: AppTheme.error)),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: AppTheme.error),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton.icon(
                          onPressed: connProvider.isConnected
                              ? () => _showCheckoutModal(context, cartProvider)
                              : null,
                          icon: const Icon(Icons.point_of_sale),
                          label: const Text('Checkout'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.success,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  void _showCheckoutModal(BuildContext ctx, CartProvider cart) {
    showModalBottomSheet(
      context: ctx,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (bCtx) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(bCtx).viewInsets.bottom,
          ),
          child: _CheckoutBottomSheet(cart: cart),
        );
      },
    );
  }

  Future<void> _confirmClearCart(BuildContext ctx, CartProvider cart) async {
    final confirmed = await showDialog<bool>(
      context: ctx,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear Cart?'),
        content:
            const Text('This will remove all items from the desktop POS cart.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child:
                  const Text('Clear', style: TextStyle(color: AppTheme.error))),
        ],
      ),
    );
    if (confirmed == true) cart.clearCart();
  }
}

class _CheckoutBottomSheet extends StatefulWidget {
  final CartProvider cart;
  const _CheckoutBottomSheet({required this.cart});

  @override
  State<_CheckoutBottomSheet> createState() => _CheckoutBottomSheetState();
}

class _CheckoutBottomSheetState extends State<_CheckoutBottomSheet> {
  final _phoneCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _doctorCtrl = TextEditingController();
  final _discountCtrl = TextEditingController();

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _nameCtrl.dispose();
    _doctorCtrl.dispose();
    _discountCtrl.dispose();
    super.dispose();
  }

  void _onCheckout(String mode) {
    if (mode == 'Credit' && _phoneCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                'Customer Phone is required for Credit (Udhar Khata) payments.')),
      );
      return;
    }
    final doctorName =
        _doctorCtrl.text.trim().isEmpty ? 'Self' : _doctorCtrl.text.trim();
    Navigator.pop(context);
    widget.cart.sendCheckout(
      mode,
      customerPhone: _phoneCtrl.text.trim(),
      customerName: _nameCtrl.text.trim(),
      doctorName: doctorName,
      discountAmount: double.tryParse(_discountCtrl.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final maxSheetHeight = mediaQuery.size.height * 0.85;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxSheetHeight),
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Checkout Details',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 16),
              TextField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Customer Mobile (Required for Credit)',
                  prefixIcon: Icon(Icons.phone),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Customer Name (Optional)',
                  prefixIcon: Icon(Icons.person),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _doctorCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Doctor Name (Optional)',
                  prefixIcon: Icon(Icons.medical_services),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _discountCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Global Discount (₹)',
                  prefixIcon: Icon(Icons.discount),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 24),
              const Text('Select Payment Mode',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 16),
              _PaymentModeButton(
                icon: Icons.payments,
                label: 'Cash',
                onPressed: () => _onCheckout('Cash'),
              ),
              const SizedBox(height: 12),
              _PaymentModeButton(
                icon: Icons.credit_card,
                label: 'Card',
                onPressed: () => _onCheckout('Card'),
              ),
              const SizedBox(height: 12),
              _PaymentModeButton(
                icon: Icons.qr_code_scanner,
                label: 'UPI',
                onPressed: () => _onCheckout('UPI'),
              ),
              const SizedBox(height: 12),
              _PaymentModeButton(
                icon: Icons.menu_book,
                label: 'Credit (Udhar Khata)',
                onPressed: () => _onCheckout('Credit'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CartItemCard extends StatelessWidget {
  final CartItem item;
  final CartProvider cartProvider;
  const _CartItemCard({required this.item, required this.cartProvider});

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: Key(item.barcode),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: AppTheme.error,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      onDismissed: (_) => cartProvider.removeItem(item.barcode),
      child: Card(
        margin: EdgeInsets.zero,
        child: InkWell(
          onTap: () {
            _showEditDiscountDialog(context, item, cartProvider);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.name,
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 14),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 4),
                      Text(
                          '₹${item.unitPrice.toStringAsFixed(2)} each${item.discountPercent > 0 ? ' (-${item.discountPercent}%)' : ''}',
                          style: const TextStyle(
                              color: AppTheme.textMuted, fontSize: 12)),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.remove_circle_outline,
                              color: AppTheme.primary, size: 20),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () {
                            cartProvider.updateItemQuantity(
                                item.barcode,
                                item.quantity - (item.allowLooseSale ? 1 : item.packSize));
                          },
                        ),
                        const SizedBox(width: 8),
                        Text('${item.quantity}',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14)),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(Icons.add_circle_outline,
                              color: AppTheme.primary, size: 20),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () {
                            cartProvider.updateItemQuantity(
                                item.barcode,
                                item.quantity + (item.allowLooseSale ? 1 : item.packSize));
                          },
                        ),
                      ],
                    ),
                    Text(
                      '₹${item.lineTotal.toStringAsFixed(2)}',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: AppTheme.primary),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showEditDiscountDialog(
      BuildContext context, CartItem item, CartProvider cartProvider) {
    final ctrl = TextEditingController(
        text: item.discountPercent > 0 ? item.discountPercent.toString() : '');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Item Discount %'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Discount %',
            hintText: 'e.g. 5.0',
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              final pct = double.tryParse(ctrl.text.trim()) ?? 0.0;
              cartProvider.updateItemDiscount(item.barcode, pct);
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

class _PaymentModeButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  const _PaymentModeButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 24),
      label: Text(label, style: const TextStyle(fontSize: 16)),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 16),
        alignment: Alignment.centerLeft,
      ),
    );
  }
}
