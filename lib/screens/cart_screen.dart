// lib/screens/cart_screen.dart
// Mirrors the desktop's live cart state. All changes send commands to desktop.

import 'dart:async';
import 'dart:convert' as convert;
import 'dart:io' as io;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../app_theme.dart';
import '../models/cart_item.dart';
import '../models/ws_message.dart';
import '../models/product.dart';
import '../models/advance_order_item.dart';
import '../providers/cart_provider.dart';
import '../providers/advance_order_provider.dart';
import '../providers/connection_provider.dart';
import '../services/database_service.dart';
import '../widgets/interactive_item_button.dart';

class CartScreen extends StatefulWidget {
  final void Function(int tabIndex)? onNavigateTab;
  const CartScreen({super.key, this.onNavigateTab});

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  int _activeTab = 0; // 0 = POS Live Bill, 1 = Advance Order

  // Advance Order Form state in mobile hub
  final _advPhoneCtrl = TextEditingController();
  final _advNameCtrl = TextEditingController();
  final _advDoctorCtrl = TextEditingController();
  final _advPrescriptionCtrl = TextEditingController();
  final _advAmountCtrl = TextEditingController(text: '0');
  final _advNotesCtrl = TextEditingController();
  DateTime _advExpectedDate = DateTime.now().add(const Duration(days: 1));
  String _advPaymentMode = 'Cash';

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
    _advPhoneCtrl.dispose();
    _advNameCtrl.dispose();
    _advDoctorCtrl.dispose();
    _advPrescriptionCtrl.dispose();
    _advAmountCtrl.dispose();
    _advNotesCtrl.dispose();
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
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.success.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.check_circle_rounded,
                    color: AppTheme.success, size: 24),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Bill Generated',
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            letterSpacing: -0.2)),
                    Text('Invoice created on POS',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.normal,
                            color: AppTheme.textMuted)),
                  ],
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppTheme.success.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: AppTheme.success.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.receipt, size: 14, color: AppTheme.success),
                    const SizedBox(width: 6),
                    Text(
                      'Invoice #$invoiceNo',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.success,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Bill #$invoiceNo has been successfully generated on the POS.',
                style: const TextStyle(fontSize: 14, color: AppTheme.textMain),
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

                        // 1. Copy formal greeting text to system clipboard so cashier
                        // can paste it in chat if WhatsApp document preview drops the caption.
                        await Clipboard.setData(ClipboardData(text: message));

                        // 2. Pre-write bytes to named file on disk so file name is preserved
                        final dir = await getTemporaryDirectory();
                        final file = io.File('${dir.path}/$fileName');
                        await file.writeAsBytes(bytes, flush: true);

                        // 3. Android direct WhatsApp / WhatsApp Business share with preselected customer
                        var sharedToWhatsApp = false;
                        if (customerPhone != null && customerPhone.isNotEmpty) {
                          final installedPkgs = await _getInstalledWhatsAppPackages();
                          final targetPkg = await _resolveTargetWhatsAppPackage(installedPkgs);

                          sharedToWhatsApp = await _shareToWhatsApp(
                              file.path, customerPhone, message,
                              targetPackage: targetPkg);
                        }
                        if (!sharedToWhatsApp) {
                          final shareResult =
                              await SharePlus.instance.share(ShareParams(
                            files: [
                              XFile(file.path,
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
                          _showWhatsAppFallbackHint(messenger);
                        } else {
                          // Notification that WhatsApp opened with PDF attached and clipboard message ready
                          messenger.hideCurrentSnackBar();
                          messenger.showSnackBar(
                            const SnackBar(
                              duration: Duration(seconds: 4),
                              behavior: SnackBarBehavior.floating,
                              backgroundColor: Color(0xFF1F2937),
                              content: Row(
                                children: [
                                  Icon(Icons.check_circle_outline, color: Color(0xFF25D366)),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'PDF invoice attached! Formal bill message is copied to clipboard — tap paste in chat.',
                                      style: TextStyle(fontSize: 13),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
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

    // Check for Advance Order success
    if (cartProvider.lastAdvanceOrderNo != null) {
      context.read<AdvanceOrderProvider>().clear();
      final orderNo = cartProvider.lastAdvanceOrderNo!;
      final advanceAmountPaid = cartProvider.lastAdvanceAmountPaid ?? 0.0;
      final balanceDue = cartProvider.lastBalanceDue ?? 0.0;
      final receiptText = cartProvider.lastReceiptText;
      final pdfBase64 = cartProvider.lastPdfBase64;
      final customerName = cartProvider.lastCustomerName;
      final customerPhone = cartProvider.lastCustomerPhone;
      final whatsappMessage = cartProvider.lastWhatsappMessage;
      cartProvider.clearLastAdvanceOrder();

      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.advanceBlue.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.assignment_turned_in_rounded,
                    color: AppTheme.advanceBlue, size: 24),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Advance Order Placed',
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            letterSpacing: -0.2)),
                    Text('Registered successfully',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.normal,
                            color: AppTheme.textMuted)),
                  ],
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: orderNo));
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(
                      content: Text('Order #$orderNo copied'),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppTheme.advanceBlue.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AppTheme.advanceBlue.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.receipt_long, size: 14, color: AppTheme.advanceBlue),
                      const SizedBox(width: 6),
                      Text(
                        'Order #$orderNo',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.advanceBlue,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(Icons.copy, size: 12, color: AppTheme.advanceBlue),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Advance Paid:',
                            style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
                        Text('₹${advanceAmountPaid.toStringAsFixed(2)}',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: AppTheme.success,
                                fontSize: 13)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Balance Due:',
                            style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
                        Text('₹${balanceDue.toStringAsFixed(2)}',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: AppTheme.error,
                                fontSize: 13)),
                      ],
                    ),
                  ],
                ),
              ),
              if (receiptText != null && receiptText.isNotEmpty) ...[
                const SizedBox(height: 16),
                const Divider(height: 1),
                const SizedBox(height: 16),
                // ── Print Advance Slip ──────────────────────────────────
                ElevatedButton.icon(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(ctx);
                    if (pdfBase64 != null && pdfBase64.isNotEmpty) {
                      try {
                        final bytes = convert.base64Decode(
                            pdfBase64.replaceAll(RegExp(r'\s+'), ''));
                        await Printing.layoutPdf(
                          onLayout: (_) async => bytes,
                          name: _invoicePdfFileName(orderNo),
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
                                'Advance slip PDF not available. Please try again.')),
                      );
                    }
                  },
                  icon: const Icon(Icons.print),
                  label: const Text('Print Advance Slip'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 48),
                  ),
                ),
                const SizedBox(height: 10),
                // ── Share via WhatsApp ──────────────────────────────────
                ElevatedButton.icon(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(ctx);
                    if (pdfBase64 != null && pdfBase64.isNotEmpty) {
                      try {
                        final bytes = convert.base64Decode(
                            pdfBase64.replaceAll(RegExp(r'\s+'), ''));
                        if (bytes.isEmpty) {
                          throw StateError('Advance slip PDF is empty');
                        }
                        final fileName = _invoicePdfFileName(orderNo);
                        final message = _invoiceWhatsAppMessage(
                            orderNo, receiptText, customerName,
                            whatsappMessage);

                        await Clipboard.setData(ClipboardData(text: message));

                        final dir = await getTemporaryDirectory();
                        final file = io.File('${dir.path}/$fileName');
                        await file.writeAsBytes(bytes, flush: true);

                        var sharedToWhatsApp = false;
                        if (customerPhone != null && customerPhone.isNotEmpty) {
                          final installedPkgs =
                              await _getInstalledWhatsAppPackages();
                          final targetPkg =
                              await _resolveTargetWhatsAppPackage(installedPkgs);

                          sharedToWhatsApp = await _shareToWhatsApp(
                              file.path, customerPhone, message,
                              targetPackage: targetPkg);
                        }
                        if (!sharedToWhatsApp) {
                          final shareResult =
                              await SharePlus.instance.share(ShareParams(
                            files: [
                              XFile(file.path,
                                  mimeType: 'application/pdf', name: fileName)
                            ],
                            text: message,
                            subject: 'Advance Order $orderNo',
                          ));
                          if (shareResult.status ==
                              ShareResultStatus.unavailable) {
                            throw StateError(
                                'No application can share PDF files');
                          }
                          _showWhatsAppFallbackHint(messenger);
                        } else {
                          messenger.hideCurrentSnackBar();
                          messenger.showSnackBar(
                            const SnackBar(
                              duration: Duration(seconds: 4),
                              behavior: SnackBarBehavior.floating,
                              backgroundColor: Color(0xFF1F2937),
                              content: Row(
                                children: [
                                  Icon(Icons.check_circle_outline,
                                      color: Color(0xFF25D366)),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'PDF slip attached! Message copied to clipboard.',
                                      style: TextStyle(fontSize: 13),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }
                      } catch (e) {
                        debugPrint('Advance order share failed: $e');
                        messenger.showSnackBar(
                          SnackBar(
                              content: Text('Could not share advance slip: $e')),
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
                  label: const Text('Share Advance Slip'),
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
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK', style: TextStyle(fontSize: 16)),
            ),
          ],
        ),
      );
    }

    // Check for quotation success
    if (cartProvider.lastQuotationNo != null) {
      final quoteNo = cartProvider.lastQuotationNo!;
      final quoteType = cartProvider.lastQuotationType ?? 'QUOTATION';
      final pdfBase64 = cartProvider.lastPdfBase64;
      final customerName = cartProvider.lastCustomerName;
      final customerPhone = cartProvider.lastCustomerPhone;
      final whatsappMessage = cartProvider.lastWhatsappMessage;
      cartProvider.clearLastQuotation();

      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.request_quote_rounded,
                    color: AppTheme.primary, size: 24),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(quoteType == 'PROFORMA' ? 'Proforma Invoice' : 'Quotation Saved',
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                    Text(quoteNo,
                        style: const TextStyle(fontSize: 13, color: AppTheme.primary, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (customerName != null && customerName.isNotEmpty) ...[
                Text('Customer: $customerName', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                const SizedBox(height: 4),
              ],
              if (customerPhone != null && customerPhone.isNotEmpty) ...[
                Text('Mobile: $customerPhone', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                const SizedBox(height: 10),
              ],
              const Text('Quotation created without stock deduction. You can share the PDF directly with the customer on WhatsApp.',
                  style: TextStyle(fontSize: 12, color: Colors.black54)),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(ctx);
                  if (pdfBase64 != null && pdfBase64.isNotEmpty) {
                    try {
                      final bytes = convert.base64Decode(pdfBase64.replaceAll(RegExp(r'\s+'), ''));
                      final fileName = '${quoteNo.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}.pdf';
                      final message = whatsappMessage ?? 'Dear Customer, Please find your Quotation $quoteNo attached.';
                      await Clipboard.setData(ClipboardData(text: message));
                      final dir = await getTemporaryDirectory();
                      final file = io.File('${dir.path}/$fileName');
                      await file.writeAsBytes(bytes, flush: true);

                      var sharedToWhatsApp = false;
                      if (customerPhone != null && customerPhone.isNotEmpty) {
                        final installedPkgs = await _getInstalledWhatsAppPackages();
                        final targetPkg = await _resolveTargetWhatsAppPackage(installedPkgs);
                        sharedToWhatsApp = await _shareToWhatsApp(
                            file.path, customerPhone, message, targetPackage: targetPkg);
                      }
                      if (!sharedToWhatsApp) {
                        await SharePlus.instance.share(ShareParams(
                          files: [XFile(file.path, mimeType: 'application/pdf', name: fileName)],
                          text: message,
                        ));
                      }
                    } catch (e) {
                      messenger.showSnackBar(SnackBar(content: Text('Error sharing quotation: $e')));
                    }
                  }
                },
                icon: const Icon(Icons.share, size: 18),
                label: const Text('Share via WhatsApp'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF25D366),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 48),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Keep Cart'),
            ),
            TextButton(
              onPressed: () {
                cartProvider.clearCart();
                Navigator.pop(ctx);
              },
              child: const Text('Clear Cart', style: TextStyle(color: AppTheme.error)),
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
    return 'Dear $name,\n\nThank you for your purchase! Please find your invoice $invoiceNo attached.\n\nRegards,\nCredaERP';
  }

  Future<List<String>> _getInstalledWhatsAppPackages() async {
    if (!io.Platform.isAndroid) return [];
    try {
      final list = await const MethodChannel('com.credaerp.pos/whatsapp')
          .invokeMethod<List<dynamic>>('getInstalledWhatsAppPackages');
      return list?.cast<String>() ?? [];
    } catch (_) {
      return [];
    }
  }

  Future<String?> _resolveTargetWhatsAppPackage(List<String> installed) async {
    if (installed.isEmpty) return null;
    if (installed.length == 1) return installed.first;

    // Both WhatsApp and WhatsApp Business are installed. Check client preference.
    final prefs = await SharedPreferences.getInstance();
    final pref = prefs.getString('preferred_whatsapp_pkg');
    if (pref == 'com.whatsapp.w4b' && installed.contains('com.whatsapp.w4b')) {
      return 'com.whatsapp.w4b';
    }
    if (pref == 'com.whatsapp' && installed.contains('com.whatsapp')) {
      return 'com.whatsapp';
    }

    // If client preference is not set (first time), prompt once with "Remember"
    if (!mounted) return installed.contains('com.whatsapp.w4b') ? 'com.whatsapp.w4b' : installed.first;

    return await showDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) {
        bool remember = false;
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Row(
              children: [
                Icon(Icons.share, color: Color(0xFF25D366)),
                SizedBox(width: 8),
                Text('Choose WhatsApp App', style: TextStyle(fontSize: 18)),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Both WhatsApp and WhatsApp Business are installed on this phone. Which one should be used for customer bills?',
                  style: TextStyle(fontSize: 14),
                ),
                const SizedBox(height: 16),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFE8F5E9),
                    child: Icon(Icons.business_center, color: Color(0xFF25D366)),
                  ),
                  title: const Text('WhatsApp Business (Store)',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: const Text('Recommended for shop billing', style: TextStyle(fontSize: 12)),
                  onTap: () {
                    Navigator.pop(dialogCtx, 'com.whatsapp.w4b');
                    if (remember) {
                      SharedPreferences.getInstance().then(
                          (p) => p.setString('preferred_whatsapp_pkg', 'com.whatsapp.w4b'));
                    }
                  },
                ),
                const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFE8F5E9),
                    child: Icon(Icons.chat, color: Color(0xFF25D366)),
                  ),
                  title: const Text('Regular WhatsApp',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: const Text('Standard personal WhatsApp', style: TextStyle(fontSize: 12)),
                  onTap: () {
                    Navigator.pop(dialogCtx, 'com.whatsapp');
                    if (remember) {
                      SharedPreferences.getInstance().then(
                          (p) => p.setString('preferred_whatsapp_pkg', 'com.whatsapp'));
                    }
                  },
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Checkbox(
                      value: remember,
                      activeColor: const Color(0xFF25D366),
                      onChanged: (v) => setDialogState(() => remember = v ?? false),
                    ),
                    const Expanded(
                      child: Text('Remember my choice (can change in settings)',
                          style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ) ?? (installed.contains('com.whatsapp.w4b') ? 'com.whatsapp.w4b' : installed.first);
  }

  Future<bool> _shareToWhatsApp(
      String filePath, String phone, String message,
      {String? targetPackage}) async {
    if (!io.Platform.isAndroid) return false;
    try {
      final result = await const MethodChannel('com.credaerp.pos/whatsapp')
          .invokeMethod<bool>('shareInvoice', {
        'filePath': filePath,
        'phone': phone,
        'message': message,
        if (targetPackage != null) 'targetPackage': targetPackage,
      });
      return result == true;
    } on PlatformException catch (e) {
      debugPrint('Direct WhatsApp share unavailable: ${e.message}');
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  void _showWhatsAppFallbackHint(ScaffoldMessengerState messenger,
      {bool opened = false}) {
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 6),
        behavior: SnackBarBehavior.floating,
        content: Text(opened
            ? 'WhatsApp opened. If this number is not registered, share the PDF using another app.'
            : 'WhatsApp could not be confirmed. Use the share sheet to choose another app or channel.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cartProvider = context.watch<CartProvider>();
    final connProvider = context.watch<ConnectionProvider>();
    final advOrder = context.watch<AdvanceOrderProvider>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('POS Hub'),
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
          // ── Wholesale Mode Indicator ─────────────────────────────────
          if (connProvider.isWholesaleMode && !connProvider.isPharmacy)
            Container(
              width: double.infinity,
              color: const Color(0xFF0D9488), // teal-600
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  const Text('🏭', style: TextStyle(fontSize: 16)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Wholesale Mode'
                      '${connProvider.selectedCustomerName.isNotEmpty ? ' — ${connProvider.selectedCustomerName}' : ''}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  const Text(
                    'Wholesale prices active',
                    style: TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ],
              ),
            ),
          // ── Dual Mode Switcher ──────────────────────────────────────
          Container(

            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.all(4),
              child: Row(
                children: [
                  Expanded(
                    child: _ModeTabButton(
                      label: 'POS Live Bill',
                      count: cartProvider.itemCount,
                      icon: Icons.point_of_sale,
                      isActive: _activeTab == 0,
                      activeColor: AppTheme.primary,
                      onTap: () => setState(() => _activeTab = 0),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: _ModeTabButton(
                      label: 'Advance Order',
                      count: advOrder.itemCount,
                      icon: Icons.assignment_outlined,
                      isActive: _activeTab == 1,
                      activeColor: AppTheme.advanceBlue,
                      badgeColor: advOrder.itemCount > 0 ? AppTheme.warning : null,
                      onTap: () => setState(() => _activeTab = 1),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),

          // ── Active Mode Body ─────────────────────────────────────────
          Expanded(
            child: _activeTab == 0
                ? _buildPosLiveBillView(context, cartProvider, connProvider)
                : _buildAdvanceOrderView(context, advOrder, cartProvider, connProvider),
          ),
        ],
      ),
    );
  }

  Widget _buildPosLiveBillView(
      BuildContext context, CartProvider cartProvider, ConnectionProvider connProvider) {
    final items = cartProvider.items;

    if (items.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // ── Hero Icon with Gradient Halo ──
                Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        AppTheme.primarySoft,
                        AppTheme.primaryLight.withValues(alpha: 0.18),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.primary.withValues(alpha: 0.08),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.shopping_bag_outlined,
                          size: 36,
                          color: AppTheme.primary,
                        ),
                      ),
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: AppTheme.primary,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: const Icon(
                            Icons.add,
                            size: 14,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // ── Title & Subtitle ──
                const Text(
                  'Your Billing Cart is Empty',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textMain,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  connProvider.isConnected
                      ? (connProvider.isPharmacy
                          ? 'Scan barcodes or pick medicines from catalog to start billing.'
                          : 'Scan barcodes or pick products from catalog to start billing.')
                      : 'Connect to your CredaERP desktop terminal via Wi-Fi to sync live cart & scan items.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 13.5,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 24),

                // ── Primary Actions ──
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: () => widget.onNavigateTab?.call(2),
                    icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
                    label: const Text(
                      'Start Barcode Scanner',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 0.2),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.white,
                      elevation: 2,
                      shadowColor: AppTheme.primary.withValues(alpha: 0.35),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: OutlinedButton.icon(
                    onPressed: () => widget.onNavigateTab?.call(1),
                    icon: const Icon(Icons.search_rounded, size: 18),
                    label: Text(
                      connProvider.isPharmacy ? 'Browse Medicine Catalog' : 'Browse Product Catalog',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.textMain,
                      side: const BorderSide(color: Color(0xFFCBD5E1), width: 1.2),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      backgroundColor: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 24),

                // ── Flipkart/CRED-Grade Feature Discovery Banner for Advance Orders ──
                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppTheme.advanceBlue.withValues(alpha: 0.22),
                      width: 1.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.advanceBlue.withValues(alpha: 0.06),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: AppTheme.advanceSoft,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.assignment_turned_in_rounded, size: 14, color: AppTheme.advanceBlue),
                                  SizedBox(width: 5),
                                  Text(
                                    'CUSTOMER PRE-ORDER',
                                    style: TextStyle(
                                      color: AppTheme.advanceBlue,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          connProvider.isPharmacy
                              ? 'Need to Pre-Book Medicines?'
                              : 'Need to Pre-Book Items?',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textMain,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          connProvider.isPharmacy
                              ? 'Pre-order medicines for customers whether in stock or out-of-stock. Shortages automatically queue for procurement.'
                              : 'Pre-book items for customers whether in stock or out-of-stock. Shortages automatically queue for supplier ordering.',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.textMuted,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: () => setState(() => _activeTab = 1),
                            borderRadius: BorderRadius.circular(12),
                            child: Ink(
                              decoration: BoxDecoration(
                                gradient: AppTheme.advanceGradient,
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppTheme.advanceBlue.withValues(alpha: 0.3),
                                    blurRadius: 8,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.edit_calendar_rounded, size: 18, color: Colors.white),
                                  SizedBox(width: 8),
                                  Text(
                                    'Switch to Advance Order',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                      letterSpacing: 0.2,
                                    ),
                                  ),
                                  SizedBox(width: 6),
                                  Icon(Icons.arrow_forward_rounded, size: 16, color: Colors.white),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    double rawSubtotal = 0.0;
    for (final it in items) {
      final packDiv = it.packSize > 0 ? it.packSize : 1;
      rawSubtotal += (it.unitPrice * (it.quantity / packDiv));
    }
    final netTotal = cartProvider.grandTotal;
    final totalSavings = (rawSubtotal - netTotal).clamp(0.0, double.infinity);

    return Column(
      children: [
        // ── Scrollable Items + Bill Details ──
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
            children: [
              // Header strip
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xFF16A34A),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${items.length} Item${items.length == 1 ? '' : 's'} in Live Bill',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.textMain,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      InkWell(
                        onTap: () => _showBulkDiscountDialog(context, cartProvider),
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: const BoxDecoration(
                            color: Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.all(Radius.circular(6)),
                            border: Border.fromBorderSide(BorderSide(color: Color(0xFFFCD34D))),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.percent, size: 12, color: Color(0xFF92400E)),
                              SizedBox(width: 4),
                              Text(
                                'All Disc%',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF92400E),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: () => widget.onNavigateTab?.call(2),
                        borderRadius: BorderRadius.circular(6),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                          child: Row(
                            children: [
                              Icon(Icons.qr_code_scanner, size: 14, color: AppTheme.primary),
                              SizedBox(width: 4),
                              Text(
                                '+ Scan More',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Item Cards
              ...items.map((item) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _CartItemCard(item: item, cartProvider: cartProvider),
                  )),

              const SizedBox(height: 8),

              // ── Flipkart Style Bill Details Card ──
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x06000000),
                      blurRadius: 8,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.receipt_long_rounded,
                            size: 18, color: AppTheme.primary),
                        const SizedBox(width: 6),
                        const Text(
                          'Price Details',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textMain,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '(${cartProvider.itemCount} units)',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 20),
                    _buildPriceRow(
                      context.watch<ConnectionProvider>().isPharmacy ? 'Price (Total MRP)' : 'Subtotal',
                      '₹${rawSubtotal.toStringAsFixed(2)}',
                    ),
                    if (totalSavings > 0) ...[
                      const SizedBox(height: 8),
                      _buildPriceRow(
                        'Item Discounts',
                        '-₹${totalSavings.toStringAsFixed(2)}',
                        valueColor: const Color(0xFF16A34A),
                      ),
                    ],
                    const SizedBox(height: 8),
                    _buildPriceRow(
                      'Taxes & GST',
                      'Included',
                      valueColor: AppTheme.textMuted,
                    ),
                    const Divider(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Total Payable',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textMain,
                          ),
                        ),
                        Text(
                          '₹${netTotal.toStringAsFixed(2)}',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primary,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ],
                    ),
                    if (totalSavings > 0) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 7),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFF86EFAC)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.celebration_rounded,
                                size: 16, color: Color(0xFF15803D)),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'You are saving ₹${totalSavings.toStringAsFixed(2)} on this retail bill!',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF15803D),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),

        // ── Sticky Floating Checkout Bar ──
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 10,
                offset: const Offset(0, -3),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                // Trash / Clear Cart
                OutlinedButton(
                  onPressed: connProvider.isConnected
                      ? () {
                          HapticFeedback.lightImpact();
                          _confirmClearCart(context, cartProvider);
                        }
                      : null,
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFFFCA5A5)),
                    backgroundColor: const Color(0xFFFEF2F2),
                    padding: const EdgeInsets.all(12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    minimumSize: const Size(44, 46),
                  ),
                  child: const Icon(Icons.delete_outline_rounded,
                      color: Color(0xFFDC2626), size: 20),
                ),
                const SizedBox(width: 8),

                // Advance Order CTA
                Tooltip(
                  message: 'Advance Order',
                  child: OutlinedButton(
                    onPressed: connProvider.isConnected
                        ? () {
                            HapticFeedback.lightImpact();
                            _showCheckoutModal(context, cartProvider,
                                initialTab: 1);
                          }
                        : null,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.advanceBlue,
                      side: const BorderSide(color: AppTheme.advanceBlue),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      minimumSize: const Size(44, 46),
                    ),
                    child: const Icon(Icons.assignment_outlined, size: 20),
                  ),
                ),
                const SizedBox(width: 8),

                // Quotation / Proforma CTA
                Tooltip(
                  message: 'Quotation / Proforma',
                  child: OutlinedButton(
                    onPressed: connProvider.isConnected
                        ? () {
                            HapticFeedback.lightImpact();
                            _showCheckoutModal(context, cartProvider,
                                initialTab: 2);
                          }
                        : null,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF059669),
                      side: const BorderSide(color: Color(0xFF059669)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      minimumSize: const Size(44, 46),
                    ),
                    child: const Icon(Icons.request_quote_outlined, size: 20),
                  ),
                ),
                const SizedBox(width: 8),

                // Prominent Flipkart Proceed Checkout Button
                Expanded(
                  child: ElevatedButton(
                    onPressed: connProvider.isConnected
                        ? () {
                            HapticFeedback.mediumImpact();
                            _showCheckoutModal(context, cartProvider,
                                initialTab: 0);
                          }
                        : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                      foregroundColor: Colors.white,
                      elevation: 1,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      minimumSize: const Size(0, 48),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '₹${netTotal.toStringAsFixed(2)}',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            const Text(
                              'TOTAL PAYABLE',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFFDCFCE7),
                              ),
                            ),
                          ],
                        ),
                        const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Checkout',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            SizedBox(width: 4),
                            Icon(Icons.arrow_forward_rounded,
                                size: 18, color: Colors.white),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPriceRow(String label, String value, {Color? valueColor}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 13, color: AppTheme.textMuted),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: valueColor ?? AppTheme.textMain,
          ),
        ),
      ],
    );
  }

  Widget _buildAdvanceOrderView(
      BuildContext context,
      AdvanceOrderProvider advOrder,
      CartProvider cartProvider,
      ConnectionProvider connProvider) {
    if (advOrder.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // ── Hero Icon with Royal Blue Gradient Halo ──
                Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        AppTheme.advanceSoft,
                        AppTheme.advanceBlue.withValues(alpha: 0.15),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.advanceBlue.withValues(alpha: 0.1),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Container(
                      width: 72,
                      height: 72,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.assignment_add,
                        size: 36,
                        color: AppTheme.advanceBlue,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  context.watch<ConnectionProvider>().isPharmacy
                      ? 'No Medicines in Advance Order'
                      : 'No Items in Advance Order',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textMain,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  context.watch<ConnectionProvider>().isPharmacy
                      ? 'Pre-book medicines for customers whether in stock, low stock, or completely out-of-stock. Shortages are automatically queued for procurement.'
                      : 'Pre-book items for customers whether in stock, low stock, or out-of-stock. Shortages are automatically queued for supplier ordering.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 13.5,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: () => _openMedicinePicker(context, advOrder),
                    icon: const Icon(Icons.add_rounded, size: 20),
                    label: Text(
                      context.watch<ConnectionProvider>().isPharmacy
                          ? 'Add Medicine from Catalog'
                          : 'Add Item from Catalog',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 0.2),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.advanceBlue,
                      foregroundColor: Colors.white,
                      elevation: 2,
                      shadowColor: AppTheme.advanceBlue.withValues(alpha: 0.35),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: OutlinedButton.icon(
                    onPressed: () => widget.onNavigateTab?.call(1),
                    icon: const Icon(Icons.search_rounded, size: 18),
                    label: const Text(
                      'Browse Full Catalog',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.advanceBlue,
                      side: BorderSide(color: AppTheme.advanceBlue.withValues(alpha: 0.4), width: 1.2),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      backgroundColor: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                TextButton.icon(
                  onPressed: () => setState(() => _activeTab = 0),
                  icon: const Icon(Icons.arrow_back_rounded, size: 16, color: AppTheme.textMuted),
                  label: const Text(
                    'Return to Live POS Bill',
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final advancePaid = double.tryParse(_advAmountCtrl.text.trim()) ?? 0.0;
    final grandTotal = advOrder.grandTotal;
    final balanceDue = (grandTotal - advancePaid).clamp(0.0, double.infinity);

    return Column(
      children: [
        // ── Header & Add More Button ─────────────────────────────────
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          color: Colors.white,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${advOrder.itemCount} ${context.watch<ConnectionProvider>().isPharmacy ? 'Medicine' : 'Item'}${advOrder.itemCount == 1 ? '' : 's'} Selected',
                style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: AppTheme.textMain),
              ),
              TextButton.icon(
                onPressed: () => _openMedicinePicker(context, advOrder),
                icon: const Icon(Icons.add, size: 16),
                label: Text(
                    context.watch<ConnectionProvider>().isPharmacy ? 'Add Medicine' : 'Add Item',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.advanceBlue,
                  backgroundColor:
                      AppTheme.advanceBlue.withValues(alpha: 0.1),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),

        // ── Scrollable list of Items & Customer Form ───────────────────
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              // Items list
              ...advOrder.items.map((item) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _AdvanceOrderItemCard(
                      item: item,
                      onIncrease: () {
                        final conn = context.read<ConnectionProvider>();
                        if (!conn.isConnected) {
                          HapticFeedback.heavyImpact();
                          ScaffoldMessenger.of(context).hideCurrentSnackBar();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: const Row(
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
                              backgroundColor: const Color(0xFFDC2626),
                              duration: const Duration(seconds: 4),
                              behavior: SnackBarBehavior.floating,
                              action: SnackBarAction(
                                label: 'Connect',
                                textColor: Colors.white,
                                onPressed: () => widget.onNavigateTab?.call(5),
                              ),
                            ),
                          );
                          return;
                        }
                        advOrder.updateQuantity(
                            item.barcode, item.quantity + item.stepSize,
                            variantId: item.variantId);
                      },
                      onDecrease: () => advOrder.updateQuantity(
                          item.barcode, item.quantity - item.stepSize,
                          variantId: item.variantId),
                      onRemove: () => advOrder.removeItem(item.barcode,
                          variantId: item.variantId),
                    ),
                  )),

              const SizedBox(height: 12),
              // Customer & Booking Details Card
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: AppTheme.border),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.person_pin,
                              color: AppTheme.advanceBlue, size: 20),
                          SizedBox(width: 8),
                          Text(
                            'Customer & Delivery Details',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: AppTheme.textMain,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _advPhoneCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Customer Mobile *',
                          hintText: '10-digit mobile number',
                          prefixIcon: Icon(Icons.phone),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _advNameCtrl,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Customer Name *',
                          hintText: 'Enter patient / customer name',
                          prefixIcon: Icon(Icons.person),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Required By / Expected Date
                      const Text(
                        'Required / Expected By:',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textMuted),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _DateChip(
                            label: 'Tomorrow',
                            isSelected: _isSameDay(_advExpectedDate,
                                DateTime.now().add(const Duration(days: 1))),
                            onTap: () => setState(() => _advExpectedDate =
                                DateTime.now().add(const Duration(days: 1))),
                          ),
                          _DateChip(
                            label: 'In 3 Days',
                            isSelected: _isSameDay(_advExpectedDate,
                                DateTime.now().add(const Duration(days: 3))),
                            onTap: () => setState(() => _advExpectedDate =
                                DateTime.now().add(const Duration(days: 3))),
                          ),
                          _DateChip(
                            label: 'In 7 Days',
                            isSelected: _isSameDay(_advExpectedDate,
                                DateTime.now().add(const Duration(days: 7))),
                            onTap: () => setState(() => _advExpectedDate =
                                DateTime.now().add(const Duration(days: 7))),
                          ),
                          InkWell(
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: _advExpectedDate,
                                firstDate: DateTime.now(),
                                lastDate: DateTime.now()
                                    .add(const Duration(days: 365)),
                              );
                              if (picked != null) {
                                setState(() => _advExpectedDate = picked);
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.grey.shade100,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                    color: AppTheme.advanceBlue.withValues(alpha: 0.5)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.calendar_month,
                                      size: 14, color: AppTheme.advanceBlue),
                                  const SizedBox(width: 4),
                                  Text(
                                    '${_advExpectedDate.day.toString().padLeft(2, '0')}/${_advExpectedDate.month.toString().padLeft(2, '0')}/${_advExpectedDate.year}',
                                    style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: AppTheme.advanceBlue),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Advance Payment
                      TextField(
                        controller: _advAmountCtrl,
                        keyboardType:
                            const TextInputType.numberWithOptions(
                                decimal: true),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Advance Paid (₹)',
                          hintText: '0.00',
                          prefixIcon: Icon(Icons.currency_rupee),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),

                      PaymentModePills(
                        selectedMode: _advPaymentMode,
                        onSelected: (val) =>
                            setState(() => _advPaymentMode = val),
                      ),
                      const SizedBox(height: 12),

                      if (context.watch<ConnectionProvider>().isPharmacy) ...[
                        TextField(
                          controller: _advDoctorCtrl,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            labelText: 'Doctor Name (Optional)',
                            prefixIcon: Icon(Icons.medical_services),
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],

                      TextField(
                        controller: _advNotesCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Notes / Remarks (Optional)',
                          prefixIcon: Icon(Icons.comment),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),

        // ── Sticky Summary & Place Advance Order Bar ──────────────────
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
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Estimated Total',
                          style: TextStyle(
                              fontSize: 11, color: AppTheme.textMuted)),
                      Text('₹${grandTotal.toStringAsFixed(2)}',
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textMain)),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const Text('Advance Paid',
                          style: TextStyle(
                              fontSize: 11, color: AppTheme.textMuted)),
                      Text('₹${advancePaid.toStringAsFixed(2)}',
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.success)),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text('Balance Due',
                          style: TextStyle(
                              fontSize: 11, color: AppTheme.textMuted)),
                      Text('₹${balanceDue.toStringAsFixed(2)}',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: balanceDue > 0
                                  ? AppTheme.warning
                                  : AppTheme.success)),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: connProvider.isConnected
                    ? () => _onCreateAdvanceOrderDirect(advOrder, cartProvider)
                    : null,
                icon: const Icon(Icons.assignment_turned_in),
                label: Text(
                  connProvider.isConnected
                      ? 'Place Advance Order (₹${grandTotal.toStringAsFixed(2)})'
                      : 'Connect to POS to Place Order',
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.advanceBlue,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 50),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _onCreateAdvanceOrderDirect(
      AdvanceOrderProvider advOrder, CartProvider cartProvider) {
    final phone = _advPhoneCtrl.text.trim();
    final name = _advNameCtrl.text.trim();

    if (phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Customer Mobile is required for Advance Order.')),
      );
      return;
    }
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Customer Name is required for Advance Order.')),
      );
      return;
    }
    if (advOrder.isEmpty) {
      final itemWord =
          context.read<ConnectionProvider>().isPharmacy ? 'medicine' : 'item';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Please add at least one $itemWord to the order.')),
      );
      return;
    }

    final advancePaid = double.tryParse(_advAmountCtrl.text.trim()) ?? 0.0;
    if (advancePaid < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Advance amount cannot be negative.')),
      );
      return;
    }

    final expectedDateStr =
        '${_advExpectedDate.year.toString().padLeft(4, '0')}-${_advExpectedDate.month.toString().padLeft(2, '0')}-${_advExpectedDate.day.toString().padLeft(2, '0')}';

    cartProvider.sendCreateAdvanceOrder(
      customerPhone: phone,
      customerName: name,
      doctorName: _advDoctorCtrl.text.trim().isNotEmpty
          ? _advDoctorCtrl.text.trim()
          : null,
      prescriptionNo: _advPrescriptionCtrl.text.trim().isNotEmpty
          ? _advPrescriptionCtrl.text.trim()
          : null,
      expectedDate: expectedDateStr,
      advancePaid: advancePaid,
      paymentMode: _advPaymentMode.toUpperCase(),
      notes:
          _advNotesCtrl.text.trim().isNotEmpty ? _advNotesCtrl.text.trim() : null,
      items: advOrder.toItemsPayload(),
    );

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Row(
          children: [
            SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white)),
            SizedBox(width: 12),
            Text('Creating advance order on POS...'),
          ],
        ),
        duration: Duration(seconds: 2),
      ),
    );
  }

  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  void _openMedicinePicker(BuildContext context, AdvanceOrderProvider advOrder) {
    final conn = context.read<ConnectionProvider>();
    if (!conn.isConnected) {
      HapticFeedback.heavyImpact();
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Row(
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
          backgroundColor: const Color(0xFFDC2626),
          duration: const Duration(seconds: 4),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'Connect',
            textColor: Colors.white,
            onPressed: () => widget.onNavigateTab?.call(5),
          ),
        ),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _MedicinePickerSheet(
        advOrder: advOrder,
        onMedicineAdded: (name) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Added $name to Advance Order'),
              duration: const Duration(seconds: 1),
              behavior: SnackBarBehavior.floating,
            ),
          );
        },
      ),
    );
  }

  void _showCheckoutModal(BuildContext ctx, CartProvider cart, {int initialTab = 0}) {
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
          child: _CheckoutBottomSheet(cart: cart, initialTab: initialTab),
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

  void _showBulkDiscountDialog(BuildContext context, CartProvider cartProvider) {
    if (cartProvider.items.isEmpty) return;
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Apply Discount % to All Items'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Set the same line-item discount % for all ${cartProvider.items.length} items in the cart.\n(Cash/Global discount remains separate.)',
              style: const TextStyle(fontSize: 13, color: AppTheme.textMuted),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Discount %',
                hintText: 'e.g. 5.0 or 10.0',
                suffixText: '%',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final text = ctrl.text.trim();
              if (text.isEmpty) {
                Navigator.pop(ctx);
                return;
              }
              final pct = double.tryParse(text);
              if (pct == null || pct < 0 || pct > 100) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Discount % must be between 0 and 100')),
                );
                return;
              }
              cartProvider.updateAllItemsDiscount(pct);
              Navigator.pop(ctx);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Apply to All'),
          ),
        ],
      ),
    );
  }
}

class _CheckoutBottomSheet extends StatefulWidget {
  final CartProvider cart;
  final int initialTab;
  const _CheckoutBottomSheet({required this.cart, this.initialTab = 0});

  @override
  State<_CheckoutBottomSheet> createState() => _CheckoutBottomSheetState();
}

class _CheckoutBottomSheetState extends State<_CheckoutBottomSheet> {
  late int _selectedTab;

  // Regular bill controllers
  final _phoneCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _doctorCtrl = TextEditingController();
  final _discountCtrl = TextEditingController();

  // Credit Note controllers & state
  final _creditNoteCtrl = TextEditingController();
  bool _verifyingCreditNote = false;
  String? _appliedCreditNoteNo;
  double _creditNoteRedeemable = 0.0;
  String? _creditNoteCustName;
  String? _creditNoteCustPhone;
  String? _creditNoteError;
  StreamSubscription<WsMessage>? _wsSub;

  // Advance order controllers
  final _advPhoneCtrl = TextEditingController();
  final _advNameCtrl = TextEditingController();
  final _advDoctorCtrl = TextEditingController();
  final _advPrescriptionCtrl = TextEditingController();
  final _advAmountCtrl = TextEditingController(text: '0');
  final _advNotesCtrl = TextEditingController();
  DateTime _expectedDate = DateTime.now().add(const Duration(days: 1));
  String _advPaymentMode = 'Cash';

  // Quotation / Proforma Invoice controllers
  final _quotePhoneCtrl = TextEditingController();
  final _quoteNameCtrl = TextEditingController();
  final _quoteGstinCtrl = TextEditingController();
  final _quoteNotesCtrl = TextEditingController();
  String _quoteType = 'QUOTATION';

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab;
    final conn = context.read<ConnectionProvider>();
    _wsSub = conn.wsService.messageStream.listen((msg) {
      if (!mounted) return;
      if (msg.type == WsMessageType.creditNoteResult) {
        setState(() {
          _verifyingCreditNote = false;
          final found = msg.getBool('found') ?? false;
          if (found) {
            _appliedCreditNoteNo = msg.getString('creditNoteNo');
            _creditNoteRedeemable = msg.getDouble('redeemableAmount') ?? 0.0;
            _creditNoteCustName = msg.getString('customerName');
            _creditNoteCustPhone = msg.getString('customerPhone');
            _creditNoteError = null;

            if (_phoneCtrl.text.trim().isEmpty &&
                (_creditNoteCustPhone?.isNotEmpty ?? false)) {
              _phoneCtrl.text = _creditNoteCustPhone!;
            }
            if (_nameCtrl.text.trim().isEmpty &&
                (_creditNoteCustName?.isNotEmpty ?? false)) {
              _nameCtrl.text = _creditNoteCustName!;
            }
            HapticFeedback.mediumImpact();
          } else {
            _appliedCreditNoteNo = null;
            _creditNoteRedeemable = 0.0;
            _creditNoteError = msg.getString('message') ??
                'Credit note not found or already redeemed';
            HapticFeedback.heavyImpact();
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _nameCtrl.dispose();
    _doctorCtrl.dispose();
    _discountCtrl.dispose();
    _creditNoteCtrl.dispose();
    _wsSub?.cancel();
    _advPhoneCtrl.dispose();
    _advNameCtrl.dispose();
    _advDoctorCtrl.dispose();
    _advPrescriptionCtrl.dispose();
    _advAmountCtrl.dispose();
    _advNotesCtrl.dispose();
    _quotePhoneCtrl.dispose();
    _quoteNameCtrl.dispose();
    _quoteGstinCtrl.dispose();
    _quoteNotesCtrl.dispose();
    super.dispose();
  }

  void _verifyCreditNote() {
    final noteNo = _creditNoteCtrl.text.trim();
    if (noteNo.isEmpty) return;
    final conn = context.read<ConnectionProvider>();
    if (!conn.isConnected) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Not connected to desktop POS')),
      );
      return;
    }
    setState(() {
      _verifyingCreditNote = true;
      _creditNoteError = null;
    });
    conn.wsService.sendLookupCreditNote(noteNo);

    Future.delayed(const Duration(seconds: 5), () {
      if (mounted && _verifyingCreditNote) {
        setState(() {
          _verifyingCreditNote = false;
          _creditNoteError = 'Credit note lookup timed out';
        });
      }
    });
  }

  void _removeCreditNote() {
    setState(() {
      _appliedCreditNoteNo = null;
      _creditNoteRedeemable = 0.0;
      _creditNoteCustName = null;
      _creditNoteCustPhone = null;
      _creditNoteError = null;
      _creditNoteCtrl.clear();
    });
    HapticFeedback.lightImpact();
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
      creditNoteNo: _appliedCreditNoteNo,
    );
  }

  void _onCreateAdvanceOrder() {
    final phone = _advPhoneCtrl.text.trim();
    final name = _advNameCtrl.text.trim();

    if (phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Customer Mobile is required for Advance Order.')),
      );
      return;
    }
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Customer Name is required for Advance Order.')),
      );
      return;
    }

    final advancePaid = double.tryParse(_advAmountCtrl.text.trim()) ?? 0.0;
    if (advancePaid < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Advance amount cannot be negative.')),
      );
      return;
    }

    final expectedDateStr =
        '${_expectedDate.year.toString().padLeft(4, '0')}-${_expectedDate.month.toString().padLeft(2, '0')}-${_expectedDate.day.toString().padLeft(2, '0')}';

    Navigator.pop(context);
    widget.cart.sendCreateAdvanceOrder(
      customerPhone: phone,
      customerName: name,
      doctorName: _advDoctorCtrl.text.trim().isNotEmpty ? _advDoctorCtrl.text.trim() : null,
      prescriptionNo: _advPrescriptionCtrl.text.trim().isNotEmpty ? _advPrescriptionCtrl.text.trim() : null,
      expectedDate: expectedDateStr,
      advancePaid: advancePaid,
      paymentMode: _advPaymentMode.toUpperCase(),
      notes: _advNotesCtrl.text.trim().isNotEmpty ? _advNotesCtrl.text.trim() : null,
    );
  }

  void _onSaveQuotation() {
    Navigator.pop(context);
    widget.cart.sendSaveQuotation(
      type: _quoteType,
      customerPhone: _quotePhoneCtrl.text.trim().isNotEmpty
          ? _quotePhoneCtrl.text.trim()
          : null,
      customerName: _quoteNameCtrl.text.trim().isNotEmpty
          ? _quoteNameCtrl.text.trim()
          : null,
      customerGstin: _quoteGstinCtrl.text.trim().isNotEmpty
          ? _quoteGstinCtrl.text.trim()
          : null,
      notes: _quoteNotesCtrl.text.trim().isNotEmpty
          ? _quoteNotesCtrl.text.trim()
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final maxSheetHeight = mediaQuery.size.height * 0.85;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxSheetHeight),
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Tab selector: Regular Bill vs Advance Order vs Quote / PI ───
              Center(
                child: SegmentedButton<int>(
                  segments: const [
                    ButtonSegment<int>(
                      value: 0,
                      icon: Icon(Icons.receipt_long),
                      label: Text('Bill'),
                    ),
                    ButtonSegment<int>(
                      value: 1,
                      icon: Icon(Icons.assignment),
                      label: Text('Advance'),
                    ),
                    ButtonSegment<int>(
                      value: 2,
                      icon: Icon(Icons.request_quote),
                      label: Text('Quote/PI'),
                    ),
                  ],
                  selected: {_selectedTab},
                  onSelectionChanged: (newSelection) {
                    setState(() {
                      _selectedTab = newSelection.first;
                      if (_selectedTab == 1) {
                        if (_advPhoneCtrl.text.isEmpty && _phoneCtrl.text.isNotEmpty) {
                          _advPhoneCtrl.text = _phoneCtrl.text;
                        } else if (_advPhoneCtrl.text.isEmpty && _quotePhoneCtrl.text.isNotEmpty) {
                          _advPhoneCtrl.text = _quotePhoneCtrl.text;
                        }
                        if (_advNameCtrl.text.isEmpty && _nameCtrl.text.isNotEmpty) {
                          _advNameCtrl.text = _nameCtrl.text;
                        } else if (_advNameCtrl.text.isEmpty && _quoteNameCtrl.text.isNotEmpty) {
                          _advNameCtrl.text = _quoteNameCtrl.text;
                        }
                        if (_advDoctorCtrl.text.isEmpty && _doctorCtrl.text.isNotEmpty) {
                          _advDoctorCtrl.text = _doctorCtrl.text;
                        }
                      } else if (_selectedTab == 2) {
                        if (_quotePhoneCtrl.text.isEmpty && _phoneCtrl.text.isNotEmpty) {
                          _quotePhoneCtrl.text = _phoneCtrl.text;
                        } else if (_quotePhoneCtrl.text.isEmpty && _advPhoneCtrl.text.isNotEmpty) {
                          _quotePhoneCtrl.text = _advPhoneCtrl.text;
                        }
                        if (_quoteNameCtrl.text.isEmpty && _nameCtrl.text.isNotEmpty) {
                          _quoteNameCtrl.text = _nameCtrl.text;
                        } else if (_quoteNameCtrl.text.isEmpty && _advNameCtrl.text.isNotEmpty) {
                          _quoteNameCtrl.text = _advNameCtrl.text;
                        }
                      } else {
                        if (_phoneCtrl.text.isEmpty && _advPhoneCtrl.text.isNotEmpty) {
                          _phoneCtrl.text = _advPhoneCtrl.text;
                        } else if (_phoneCtrl.text.isEmpty && _quotePhoneCtrl.text.isNotEmpty) {
                          _phoneCtrl.text = _quotePhoneCtrl.text;
                        }
                        if (_nameCtrl.text.isEmpty && _advNameCtrl.text.isNotEmpty) {
                          _nameCtrl.text = _advNameCtrl.text;
                        } else if (_nameCtrl.text.isEmpty && _quoteNameCtrl.text.isNotEmpty) {
                          _nameCtrl.text = _quoteNameCtrl.text;
                        }
                        if (_doctorCtrl.text.isEmpty && _advDoctorCtrl.text.isNotEmpty) {
                          _doctorCtrl.text = _advDoctorCtrl.text;
                        }
                      }
                    });
                  },
                ),
              ),
              const SizedBox(height: 20),

              if (_selectedTab == 0) ...[
                // ── Regular Bill Form ──────────────────────────────────
                const Text('Checkout Details',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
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
                if (context.watch<ConnectionProvider>().isPharmacy) ...[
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
                ],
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
                const SizedBox(height: 16),

                // ── Credit Note Redemption Section ──
                Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _appliedCreditNoteNo != null
                          ? const Color(0xFF86EFAC)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.confirmation_number_outlined,
                            size: 16,
                            color: _appliedCreditNoteNo != null
                                ? const Color(0xFF16A34A)
                                : const Color(0xFFD97706),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _appliedCreditNoteNo != null
                                ? 'Credit Note Applied'
                                : 'Have a Credit Note / Return Slip?',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: _appliedCreditNoteNo != null
                                  ? const Color(0xFF15803D)
                                  : AppTheme.textMain,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (_appliedCreditNoteNo != null) ...[
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDCFCE7),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFF86EFAC)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(Icons.check_circle_rounded,
                                          color: Color(0xFF16A34A), size: 16),
                                      const SizedBox(width: 4),
                                      Text(
                                        _appliedCreditNoteNo!,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                          color: Color(0xFF15803D),
                                        ),
                                      ),
                                    ],
                                  ),
                                  InkWell(
                                    onTap: _removeCreditNote,
                                    child: const Padding(
                                      padding: EdgeInsets.all(4),
                                      child: Text(
                                        'Remove',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFFDC2626),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (_creditNoteCustName != null &&
                                  _creditNoteCustName!.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'Customer: $_creditNoteCustName (${_creditNoteCustPhone ?? ''})',
                                  style: const TextStyle(
                                      fontSize: 11.5,
                                      color: Color(0xFF166534)),
                                ),
                              ],
                              const Divider(
                                  color: Color(0xFF86EFAC), height: 14),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'Available Credit:',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF166534)),
                                  ),
                                  Text(
                                    '₹${_creditNoteRedeemable.toStringAsFixed(2)}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF15803D),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'Deducted from Bill:',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF15803D)),
                                  ),
                                  Text(
                                    '-₹${(_creditNoteRedeemable.clamp(0.0, (widget.cart.grandTotal - (double.tryParse(_discountCtrl.text.trim()) ?? 0.0)).clamp(0.0, double.infinity))).toStringAsFixed(2)}',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF15803D),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ] else ...[
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _creditNoteCtrl,
                                textCapitalization:
                                    TextCapitalization.characters,
                                decoration: const InputDecoration(
                                  hintText: 'Enter Return/CN # (e.g. RTN-001)',
                                  prefixIcon: Icon(Icons.qr_code, size: 20),
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 10),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton(
                              onPressed: _verifyingCreditNote
                                  ? null
                                  : _verifyCreditNote,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFD97706),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 11),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              child: _verifyingCreditNote
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text(
                                      'Verify',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13),
                                    ),
                            ),
                          ],
                        ),
                        if (_creditNoteError != null) ...[
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Icon(Icons.error_outline,
                                  size: 14, color: Color(0xFFDC2626)),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  _creditNoteError!,
                                  style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFFDC2626),
                                      fontWeight: FontWeight.w500),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // ── Payment Mode Selection & Balance Calculation ──
                Builder(
                  builder: (context) {
                    final total = widget.cart.grandTotal;
                    final globalDisc =
                        double.tryParse(_discountCtrl.text.trim()) ?? 0.0;
                    final netBill =
                        (total - globalDisc).clamp(0.0, double.infinity);
                    final appliedCredit = _appliedCreditNoteNo != null
                        ? _creditNoteRedeemable.clamp(0.0, netBill)
                        : 0.0;
                    final balanceDue =
                        (netBill - appliedCredit).clamp(0.0, double.infinity);

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _appliedCreditNoteNo != null && balanceDue > 0
                                  ? 'Pay Remaining Balance'
                                  : 'Select Payment Mode',
                              style: const TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.bold),
                            ),
                            Text(
                              '₹${balanceDue.toStringAsFixed(2)}',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                color: balanceDue == 0
                                    ? const Color(0xFF16A34A)
                                    : AppTheme.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        if (_appliedCreditNoteNo != null &&
                            balanceDue <= 0.0) ...[
                          ElevatedButton.icon(
                            icon: const Icon(Icons.check_circle_rounded,
                                size: 20),
                            label: const Text(
                              'Settle Entire Bill with Credit Note',
                              style: TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.bold),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF16A34A),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () => _onCheckout('Credit Note'),
                          ),
                        ] else ...[
                          Row(
                            children: [
                              Expanded(
                                child: _PaymentModeCard(
                                  icon: Icons.payments_rounded,
                                  label: 'Cash',
                                  color: const Color(0xFF059669),
                                  onTap: () => _onCheckout('Cash'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _PaymentModeCard(
                                  icon: Icons.qr_code_2_rounded,
                                  label: 'UPI / QR',
                                  color: const Color(0xFF0284C7),
                                  onTap: () => _onCheckout('UPI'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: _PaymentModeCard(
                                  icon: Icons.credit_card_rounded,
                                  label: 'Card / POS',
                                  color: const Color(0xFF4F46E5),
                                  onTap: () => _onCheckout('Card'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _PaymentModeCard(
                                  icon: Icons.menu_book_rounded,
                                  label: 'Udhar Khata',
                                  color: const Color(0xFFD97706),
                                  onTap: () => _onCheckout('Credit'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ] else if (_selectedTab == 1) ...[
                // ── Advance Order Form ─────────────────────────────────
                const Text('Advance Order Details',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text(
                  'Reserve items for customer. Out-of-stock items will be queued for procurement.',
                  style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _advPhoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Customer Mobile *',
                    prefixIcon: Icon(Icons.phone),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _advNameCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Customer Name *',
                    prefixIcon: Icon(Icons.person),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                // Expected / Required By Date Picker
                InkWell(
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _expectedDate,
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (picked != null) {
                      setState(() => _expectedDate = picked);
                    }
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Expected / Required Date *',
                      prefixIcon: Icon(Icons.calendar_today),
                      border: OutlineInputBorder(),
                    ),
                    child: Text(
                      '${_expectedDate.day.toString().padLeft(2, '0')}/${_expectedDate.month.toString().padLeft(2, '0')}/${_expectedDate.year}',
                      style: const TextStyle(fontSize: 15),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _advAmountCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Advance Paid (₹)',
                    hintText: '0.00',
                    prefixIcon: Icon(Icons.currency_rupee),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                PaymentModePills(
                  selectedMode: _advPaymentMode,
                  onSelected: (val) =>
                      setState(() => _advPaymentMode = val),
                ),
                if (context.watch<ConnectionProvider>().isPharmacy) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _advDoctorCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Doctor Name (Optional)',
                      prefixIcon: Icon(Icons.medical_services),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _advPrescriptionCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Prescription No (Optional)',
                      prefixIcon: Icon(Icons.note_alt_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: _advNotesCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Notes / Remarks (Optional)',
                    prefixIcon: Icon(Icons.comment),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: _onCreateAdvanceOrder,
                  icon: const Icon(Icons.assignment_turned_in),
                  label: const Text('Place Advance Order',
                      style: TextStyle(fontSize: 16)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                ),
              ] else ...[
                // ── Quotation / Proforma Invoice Form ──────────────────
                const Text('Quotation / Proforma Invoice',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text(
                  'Generate formal quotation or proforma invoice with PDF & WhatsApp share.',
                  style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                ),
                const SizedBox(height: 16),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment<String>(
                      value: 'QUOTATION',
                      icon: Icon(Icons.description_outlined),
                      label: Text('Quotation'),
                    ),
                    ButtonSegment<String>(
                      value: 'PROFORMA',
                      icon: Icon(Icons.receipt_outlined),
                      label: Text('Proforma Inv'),
                    ),
                  ],
                  selected: {_quoteType},
                  onSelectionChanged: (newSelection) {
                    setState(() => _quoteType = newSelection.first);
                  },
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _quotePhoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Customer Mobile (for WhatsApp Share)',
                    prefixIcon: Icon(Icons.phone),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _quoteNameCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Customer / Business Name (Optional)',
                    prefixIcon: Icon(Icons.person),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _quoteGstinCtrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Customer GSTIN (Optional B2B)',
                    prefixIcon: Icon(Icons.badge_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _quoteNotesCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Notes / Validity (e.g. Valid 15 days)',
                    prefixIcon: Icon(Icons.comment),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: _onSaveQuotation,
                  icon: const Icon(Icons.send_to_mobile),
                  label: Text(
                    _quoteType == 'QUOTATION'
                        ? 'Save & Share Quotation'
                        : 'Save & Share Proforma',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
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
    final step = item.allowLooseSale ? 1 : (item.packSize > 0 ? item.packSize : 1);
    final rawPackTotal = item.unitPrice * (item.quantity / (item.packSize > 0 ? item.packSize : 1));
    final hasDiscount = item.discountPercent > 0;
    final isVariant = item.variantName != null && item.variantName!.isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x06000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Top Row: Medicine Avatar, Name & Remove Button ──
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: (isVariant ? const Color(0xFF6366F1) : AppTheme.primary)
                          .withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      (isVariant || !context.watch<ConnectionProvider>().isPharmacy)
                          ? Icons.checkroom_rounded
                          : Icons.medication_rounded,
                      color: isVariant ? const Color(0xFF6366F1) : AppTheme.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: AppTheme.textMain,
                            letterSpacing: -0.1,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (isVariant) ...[
                          const SizedBox(height: 3),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEFF6FF),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: const Color(0xFFBFDBFE)),
                            ),
                            child: Text(
                              item.variantName!,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF1D4ED8),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                item.packSize > 1
                                    ? 'Pack of ${item.packSize}'
                                    : (isVariant || !context.watch<ConnectionProvider>().isPharmacy
                                        ? 'Piece/Unit'
                                        : (item.allowLooseSale ? 'Loose Sale' : 'Strip/Unit')),
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.textMuted,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              isVariant
                                  ? '₹${item.unitPrice.toStringAsFixed(2)}/pc'
                                  : '₹${item.unitPrice.toStringAsFixed(2)}/pack',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: AppTheme.textMuted,
                              ),
                            ),
                            if (!context.watch<ConnectionProvider>().isPharmacy &&
                                item.tagMrp > 0 &&
                                item.tagMrp > item.unitPrice) ...[
                              const SizedBox(width: 5),
                              Text(
                                'MRP ₹${item.tagMrp.toStringAsFixed(2)}',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  decoration: TextDecoration.lineThrough,
                                  color: AppTheme.textMuted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded,
                    color: Color(0xFFEF4444), size: 20),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                tooltip: 'Remove',
                onPressed: () {
                  HapticFeedback.lightImpact();
                  cartProvider.removeItem(item.barcode, variantId: item.variantId);
                },
              ),
            ],
          ),
          const SizedBox(height: 10),

          // ── Discount & Pricing Row ──
          Row(
            children: [
              // Discount Tag / Edit Tap Target
              InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  _showEditDiscountDialog(context, item, cartProvider);
                },
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: hasDiscount
                        ? const Color(0xFFDCFCE7)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: hasDiscount
                          ? const Color(0xFF86EFAC)
                          : const Color(0xFFCBD5E1),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        hasDiscount ? Icons.local_offer : Icons.edit_note_rounded,
                        size: 13,
                        color: hasDiscount
                            ? const Color(0xFF15803D)
                            : AppTheme.textMuted,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        hasDiscount
                            ? '-${item.discountPercent.toStringAsFixed(0)}% OFF'
                            : 'Add Discount',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: hasDiscount
                              ? const Color(0xFF15803D)
                              : AppTheme.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (hasDiscount) ...[
                const SizedBox(width: 8),
                Text(
                  '₹${rawPackTotal.toStringAsFixed(2)}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.textMuted,
                    decoration: TextDecoration.lineThrough,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),

          // ── Bottom Row: Total & Stepper ──
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Line Total
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Line Total',
                    style: TextStyle(fontSize: 10, color: AppTheme.textMuted),
                  ),
                  Text(
                    '₹${item.lineTotal.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 17,
                      color: AppTheme.primary,
                      letterSpacing: -0.3,
                    ),
                  ),
                ],
              ),

              // Tactile Stepper [ − {qty} + ]
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      borderRadius: const BorderRadius.horizontal(left: Radius.circular(9)),
                      onTap: () {
                        HapticFeedback.lightImpact();
                        final nextQty = item.quantity - step;
                        if (nextQty <= 0) {
                          cartProvider.removeItem(item.barcode, variantId: item.variantId);
                        } else {
                          cartProvider.updateItemQuantity(item.barcode, nextQty, variantId: item.variantId);
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        child: Icon(
                          item.quantity <= step
                              ? Icons.delete_outline_rounded
                              : Icons.remove_rounded,
                          size: 17,
                          color: item.quantity <= step
                              ? const Color(0xFFEF4444)
                              : AppTheme.textMain,
                        ),
                      ),
                    ),
                    Container(
                      constraints: const BoxConstraints(minWidth: 36),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        '${item.quantity}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: AppTheme.textMain,
                        ),
                      ),
                    ),
                    InkWell(
                      borderRadius: const BorderRadius.horizontal(right: Radius.circular(9)),
                      onTap: () {
                        HapticFeedback.lightImpact();
                        final updated = cartProvider.updateItemQuantity(
                          item.barcode,
                          item.quantity + step,
                          variantId: item.variantId,
                        );
                        if (!updated) {
                          ScaffoldMessenger.of(context).hideCurrentSnackBar();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Maximum quantity per line item is ${CartProvider.maxCartItemQuantity}.',
                              ),
                              backgroundColor: Color(0xFFD97706),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      },
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        child: Icon(
                          Icons.add_rounded,
                          size: 17,
                          color: AppTheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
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
              cartProvider.updateItemDiscount(item.barcode, pct, variantId: item.variantId);
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

class _PaymentModeCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _PaymentModeCard({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13.5,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeTabButton extends StatelessWidget {
  final String label;
  final int count;
  final IconData icon;
  final bool isActive;
  final Color activeColor;
  final Color? badgeColor;
  final VoidCallback onTap;

  const _ModeTabButton({
    required this.label,
    required this.count,
    required this.icon,
    required this.isActive,
    required this.activeColor,
    this.badgeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: isActive ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          boxShadow: isActive
              ? [
                  BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 4,
                      offset: const Offset(0, 2))
                ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon,
                size: 16,
                color: isActive ? activeColor : AppTheme.textMuted),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
                  color: isActive ? activeColor : AppTheme.textMuted,
                ),
              ),
            ),
            if (count > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeColor ?? (isActive ? activeColor : Colors.grey.shade400),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DateChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _DateChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected
              ? AppTheme.advanceBlue.withValues(alpha: 0.12)
              : Colors.grey.shade100,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? AppTheme.advanceBlue : Colors.grey.shade300,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            color: isSelected ? AppTheme.advanceBlue : AppTheme.textMain,
          ),
        ),
      ),
    );
  }
}

class PaymentModePills extends StatelessWidget {
  final String selectedMode;
  final ValueChanged<String> onSelected;

  const PaymentModePills({
    super.key,
    required this.selectedMode,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final modes = [
      (mode: 'Cash', icon: Icons.payments_outlined, label: 'Cash'),
      (mode: 'UPI', icon: Icons.qr_code_2_rounded, label: 'UPI'),
      (mode: 'Card', icon: Icons.credit_card_rounded, label: 'Card'),
    ];
    return Row(
      children: modes.map((m) {
        final isSelected = selectedMode == m.mode;
        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                onSelected(m.mode);
              },
              borderRadius: BorderRadius.circular(10),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppTheme.advanceBlue.withValues(alpha: 0.12)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isSelected
                        ? AppTheme.advanceBlue
                        : const Color(0xFFCBD5E1),
                    width: isSelected ? 1.5 : 1,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(m.icon,
                        size: 16,
                        color: isSelected
                            ? AppTheme.advanceBlue
                            : AppTheme.textMuted),
                    const SizedBox(width: 5),
                    Text(
                      m.label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight:
                            isSelected ? FontWeight.bold : FontWeight.w600,
                        color: isSelected
                            ? AppTheme.advanceBlue
                            : AppTheme.textMain,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _AdvanceOrderItemCard extends StatelessWidget {
  final AdvanceOrderItem item;
  final VoidCallback onIncrease;
  final VoidCallback onDecrease;
  final VoidCallback onRemove;

  const _AdvanceOrderItemCard({
    required this.item,
    required this.onIncrease,
    required this.onDecrease,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppTheme.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.itemName,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 14),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text(
                            item.packSize > 1
                                ? '₹${item.unitMrp.toStringAsFixed(2)}/pack (₹${item.perUnitPrice.toStringAsFixed(2)}/unit)'
                                : '₹${item.unitMrp.toStringAsFixed(2)}/unit',
                            style: const TextStyle(
                                color: AppTheme.textMuted, fontSize: 12),
                          ),
                          if (item.packSize > 1) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                item.allowLooseSale
                                    ? 'Pack of ${item.packSize}'
                                    : '${item.quantity ~/ (item.packSize > 0 ? item.packSize : 1)} pack(s)',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.textMuted,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 18, color: AppTheme.textMuted),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed: onRemove,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                StockStatusBadge(
                  availableStock: item.availableStock,
                  requestedQuantity: item.quantity,
                ),
                if (item.isOutOfStock) ...[
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'Procurement required',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: AppTheme.error),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ] else if (item.isPartialStock) ...[
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Reserve ${item.reservedQuantity.toInt()}, Procure ${item.shortageQuantity.toInt()}',
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: AppTheme.warning),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove, size: 18),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        constraints: const BoxConstraints(),
                        onPressed: onDecrease,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          '${item.quantity}',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.add, size: 18),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        constraints: const BoxConstraints(),
                        onPressed: onIncrease,
                      ),
                    ],
                  ),
                ),
                Text(
                  '₹${item.totalAmount.toStringAsFixed(2)}',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: AppTheme.advanceBlue),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MedicinePickerSheet extends StatefulWidget {
  final AdvanceOrderProvider advOrder;
  final void Function(String name) onMedicineAdded;

  const _MedicinePickerSheet({
    required this.advOrder,
    required this.onMedicineAdded,
  });

  @override
  State<_MedicinePickerSheet> createState() => _MedicinePickerSheetState();
}

class _MedicinePickerSheetState extends State<_MedicinePickerSheet> {
  final DatabaseService _db = DatabaseService();
  final TextEditingController _searchCtrl = TextEditingController();
  List<Product> _results = [];
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _loadInitial();
    _searchCtrl.addListener(_onSearch);
  }

  Future<void> _loadInitial() async {
    setState(() => _searching = true);
    final prods = await _db.getAllCachedProducts();
    if (mounted) {
      setState(() {
        _results = prods.take(30).toList();
        _searching = false;
      });
    }
  }

  void _onSearch() async {
    final query = _searchCtrl.text.trim();
    if (query.isEmpty) {
      _loadInitial();
      return;
    }
    setState(() => _searching = true);
    final prods = await _db.searchProducts(query);
    if (mounted) {
      setState(() {
        _results = prods;
        _searching = false;
      });
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final maxSheetHeight = mediaQuery.size.height * 0.85;

    return Padding(
      padding: EdgeInsets.only(
        bottom: mediaQuery.viewInsets.bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxSheetHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    context.watch<ConnectionProvider>().isPharmacy
                        ? 'Pick Medicine for Order'
                        : 'Pick Item for Order',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: context.watch<ConnectionProvider>().isPharmacy
                      ? 'Search medicine by name or barcode...'
                      : 'Search item by name, brand, or barcode...',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _searchCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () => _searchCtrl.clear(),
                        )
                      : null,
                  filled: true,
                  fillColor: const Color(0xFFF1F5F9),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 12),
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Tip: You can add out-of-stock items; they will be queued for procurement.',
                style: TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
              ),
              const SizedBox(height: 8),
              const Divider(height: 1),
              Expanded(
                child: _searching
                    ? const Center(child: CircularProgressIndicator())
                    : _results.isEmpty
                        ? Center(
                            child: Text(
                              _searchCtrl.text.isEmpty
                                  ? 'No cached ${context.watch<ConnectionProvider>().isPharmacy ? 'medicines' : 'items'} found.'
                                  : 'No ${context.watch<ConnectionProvider>().isPharmacy ? 'medicines' : 'items'} matching "${_searchCtrl.text}"',
                              style: const TextStyle(
                                  color: AppTheme.textMuted, fontSize: 14),
                            ),
                          )
                        : ListenableBuilder(
                            listenable: widget.advOrder,
                            builder: (ctx, _) {
                              final isPharma = ctx.watch<ConnectionProvider>().isPharmacy;
                              return ListView.separated(
                                itemCount: _results.length,
                                separatorBuilder: (_, __) =>
                                    const Divider(height: 1),
                                itemBuilder: (ctx, i) {
                                  final p = _results[i];
                                  final isOutOfStock = p.availableNetQty <= 0;
                                  final qty = widget.advOrder
                                      .getProductQuantity(p.barcode, p.name);
                                  return ListTile(
                                    contentPadding:
                                        const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 4),
                                    title: Text(p.name,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 14)),
                                    subtitle: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            if (p.category.isNotEmpty) ...[
                                              Flexible(
                                                child: Text(
                                                  p.category,
                                                  style: const TextStyle(
                                                      fontSize: 12,
                                                      color: AppTheme.textMuted),
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                            ],
                                            if (p.packSize > 1)
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFF1F5F9),
                                                  borderRadius: BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  p.packagingDisplay,
                                                  style: const TextStyle(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: AppTheme.textMuted,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            Text(
                                                '₹${p.effectivePrice(isPharma, isWholesale: context.read<ConnectionProvider>().isWholesaleMode).toStringAsFixed(2)}',
                                                style: TextStyle(
                                                    fontWeight:
                                                        FontWeight.bold,
                                                    fontSize: 13,
                                                    color: context.read<ConnectionProvider>().isWholesaleMode
                                                        ? const Color(0xFF0F766E)
                                                        : AppTheme.primary)),
                                            const SizedBox(width: 8),
                                            StockStatusBadge(
                                                availableStock:
                                                    p.availableNetQty),
                                          ],
                                        ),
                                      ],
                                    ),
                                    trailing: InteractiveItemButton(
                                      quantity: qty,
                                      isOutOfStock: isOutOfStock,
                                      onAdd: () {
                                        final conn = context.read<ConnectionProvider>();
                                        if (!conn.isConnected) {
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
                                        widget.advOrder.addProduct(p);
                                        widget.onMedicineAdded(p.name);
                                      },
                                      onIncrement: () {
                                        final conn = context.read<ConnectionProvider>();
                                        if (!conn.isConnected) {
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
                                        widget.advOrder.addProduct(p);
                                      },
                                      onDecrement: () {
                                        widget.advOrder.decrementProduct(p);
                                      },
                                    ),
                                  );
                                },
                              );
                            },
                          ),
              ),
              ListenableBuilder(
                listenable: widget.advOrder,
                builder: (ctx, _) {
                  final count = widget.advOrder.totalItemCount;
                  if (count == 0) return const SizedBox.shrink();
                  return Container(
                    padding: const EdgeInsets.only(top: 10),
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(context),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.advanceBlue,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(double.infinity, 48),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                        elevation: 2,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.assignment_turned_in, size: 20),
                              const SizedBox(width: 8),
                              Text(
                                '$count ${count == 1 ? "Item" : "Items"} • ₹${widget.advOrder.grandTotal.toStringAsFixed(2)}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 14),
                              ),
                            ],
                          ),
                          const Row(
                            children: [
                              Text('Done & Review',
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14)),
                              SizedBox(width: 4),
                              Icon(Icons.arrow_forward_rounded, size: 16),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

