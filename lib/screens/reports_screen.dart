import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../app_theme.dart';
import '../models/ws_message.dart';
import '../providers/connection_provider.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  int _activeReportTab = 0; // 0: Sales, 1: Collections, 2: Advance Orders, 3: Credit Notes
  DateTime _startDate = DateTime.now();
  DateTime _endDate = DateTime.now();
  int _datePreset = 0; // 0: Today, 1: Yesterday, 2: 7 Days, 3: This Month, 4: Custom

  bool _loading = false;
  Map<String, dynamic>? _reportData;
  StreamSubscription? _wsSub;
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _fetchReport();
    _searchCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _fetchReport() {
    final conn = context.read<ConnectionProvider>();
    if (!conn.isConnected) return;

    setState(() => _loading = true);

    _wsSub?.cancel();
    _wsSub = conn.wsService.messageStream.listen((msg) {
      if (msg.type == WsMessageType.reportResult) {
        if (mounted) {
          setState(() {
            _reportData = msg.payload;
            _loading = false;
          });
        }
      }
    });

    final sStr = DateFormat('yyyy-MM-dd').format(_startDate);
    final eStr = DateFormat('yyyy-MM-dd').format(_endDate);
    conn.wsService.sendReportQuery('DAILY_SALES', startDate: sStr, endDate: eStr);

    Future.delayed(const Duration(seconds: 4), () {
      if (mounted && _loading) {
        setState(() => _loading = false);
      }
    });
  }

  void _selectPreset(int preset) {
    HapticFeedback.selectionClick();
    final now = DateTime.now();
    DateTime s = now;
    DateTime e = now;

    if (preset == 0) {
      // Today
      s = now;
      e = now;
    } else if (preset == 1) {
      // Yesterday
      s = now.subtract(const Duration(days: 1));
      e = s;
    } else if (preset == 2) {
      // Last 7 days
      s = now.subtract(const Duration(days: 6));
      e = now;
    } else if (preset == 3) {
      // This Month
      s = DateTime(now.year, now.month, 1);
      e = now;
    }

    setState(() {
      _datePreset = preset;
      _startDate = s;
      _endDate = e;
    });

    _fetchReport();
  }

  Future<void> _pickCustomDateRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2023),
      lastDate: DateTime.now().add(const Duration(days: 30)),
      initialDateRange: DateTimeRange(start: _startDate, end: _endDate),
    );

    if (picked != null) {
      setState(() {
        _datePreset = 4;
        _startDate = picked.start;
        _endDate = picked.end;
      });
      _fetchReport();
    }
  }

  // ── PDF Generator ────────────────────────────────────────────────────────
  Future<void> _generateAndDownloadPdf() async {
    HapticFeedback.lightImpact();
    if (_reportData == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No report data loaded to generate PDF.')),
      );
      return;
    }

    final doc = pw.Document();
    final summary = _reportData!['summary'] as Map<String, dynamic>? ?? {};
    final invoices = (_reportData!['invoices'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final advanceOrders = (_reportData!['advanceOrders'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    final dateRangeStr = _startDate == _endDate
        ? DateFormat('dd MMM yyyy').format(_startDate)
        : '${DateFormat('dd MMM yyyy').format(_startDate)} to ${DateFormat('dd MMM yyyy').format(_endDate)}';

    final totalSales = double.tryParse(summary['salesValue']?.toString() ?? '0') ?? 0.0;
    final salesCount = int.tryParse(summary['salesCount']?.toString() ?? '0') ?? 0;
    final returnsVal = double.tryParse(summary['returnsValue']?.toString() ?? '0') ?? 0.0;
    final cash = double.tryParse(summary['cash']?.toString() ?? '0') ?? 0.0;
    final upi = double.tryParse(summary['upi']?.toString() ?? '0') ?? 0.0;
    final card = double.tryParse(summary['card']?.toString() ?? '0') ?? 0.0;
    final credit = double.tryParse(summary['credit']?.toString() ?? '0') ?? 0.0;

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (pw.Context ctx) {
          return [
            // Header
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                        context.read<ConnectionProvider>().isPharmacy
                            ? 'CredaERP Pharmacy POS'
                            : 'CredaERP Retail POS',
                        style: pw.TextStyle(
                            fontSize: 22, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900)),
                    pw.SizedBox(height: 3),
                    pw.Text('Retail Sales & Tender Audit Report',
                        style: const pw.TextStyle(fontSize: 12, color: PdfColors.grey700)),
                    pw.Text('Period: $dateRangeStr',
                        style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColors.black)),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('Generated on Mobile',
                        style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
                    pw.Text(DateFormat('dd/MM/yyyy HH:mm:ss').format(DateTime.now()),
                        style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                  ],
                ),
              ],
            ),
            pw.Divider(thickness: 1.5, color: PdfColors.blue800),
            pw.SizedBox(height: 12),

            // Executive Summary Table
            pw.Text('FINANCIAL & TENDER SUMMARY',
                style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900)),
            pw.SizedBox(height: 6),
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.8),
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.blue50),
                  children: [
                    _tableCell('Net Sales Revenue', isHeader: true),
                    _tableCell('Invoices Count', isHeader: true),
                    _tableCell('Sales Returns', isHeader: true),
                    _tableCell('Cash Tender', isHeader: true),
                    _tableCell('UPI / QR', isHeader: true),
                    _tableCell('Card Swipe', isHeader: true),
                    _tableCell('Udhar (Credit)', isHeader: true),
                  ],
                ),
                pw.TableRow(
                  children: [
                    _tableCell('Rs. ${totalSales.toStringAsFixed(2)}', isBold: true),
                    _tableCell('$salesCount'),
                    _tableCell('Rs. ${returnsVal.toStringAsFixed(2)}'),
                    _tableCell('Rs. ${cash.toStringAsFixed(2)}'),
                    _tableCell('Rs. ${upi.toStringAsFixed(2)}'),
                    _tableCell('Rs. ${card.toStringAsFixed(2)}'),
                    _tableCell('Rs. ${credit.toStringAsFixed(2)}'),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 20),

            // Itemized Invoices Table
            pw.Text('ITEMIZED SALES INVOICES (${invoices.length} Bills)',
                style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900)),
            pw.SizedBox(height: 6),
            if (invoices.isEmpty)
              pw.Padding(
                padding: const pw.EdgeInsets.all(12),
                child: pw.Text('No sales invoices found for this date range.',
                    style: const pw.TextStyle(color: PdfColors.grey600)),
              )
            else
              pw.Table(
                border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
                columnWidths: {
                  0: const pw.FixedColumnWidth(28),
                  1: const pw.FixedColumnWidth(80),
                  2: const pw.FixedColumnWidth(75),
                  3: const pw.FlexColumnWidth(2),
                  4: const pw.FixedColumnWidth(65),
                  5: const pw.FixedColumnWidth(60),
                },
                children: [
                  pw.TableRow(
                    decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                    children: [
                      _tableCell('#', isHeader: true),
                      _tableCell('Invoice No', isHeader: true),
                      _tableCell('Date / Time', isHeader: true),
                      _tableCell('Customer', isHeader: true),
                      _tableCell('Mode', isHeader: true),
                      _tableCell('Net (Rs)', isHeader: true),
                    ],
                  ),
                  ...invoices.asMap().entries.map((entry) {
                    final i = entry.key + 1;
                    final inv = entry.value;
                    final invNo = inv['invoiceNo']?.toString() ?? '';
                    final dt = inv['invoiceDate']?.toString() ?? '';
                    final cust = inv['customerName']?.toString() ?? 'Walk-in';
                    final mode = inv['paymentMode']?.toString() ?? 'Cash';
                    final amt = double.tryParse(inv['netAmount']?.toString() ?? '0') ?? 0.0;
                    return pw.TableRow(
                      decoration: pw.BoxDecoration(
                        color: i % 2 == 0 ? PdfColors.grey50 : PdfColors.white,
                      ),
                      children: [
                        _tableCell('$i'),
                        _tableCell(invNo, isBold: true),
                        _tableCell(dt),
                        _tableCell(cust),
                        _tableCell(mode),
                        _tableCell(amt.toStringAsFixed(2), isBold: true),
                      ],
                    );
                  }),
                ],
              ),

            // Advance Orders Section (if any)
            if (advanceOrders.isNotEmpty) ...[
              pw.SizedBox(height: 20),
              pw.Text('ADVANCE ORDERS STAGED (${advanceOrders.length} Orders)',
                  style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900)),
              pw.SizedBox(height: 6),
              pw.Table(
                border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
                columnWidths: {
                  0: const pw.FixedColumnWidth(80),
                  1: const pw.FlexColumnWidth(2),
                  2: const pw.FixedColumnWidth(70),
                  3: const pw.FixedColumnWidth(60),
                  4: const pw.FixedColumnWidth(60),
                  5: const pw.FixedColumnWidth(70),
                },
                children: [
                  pw.TableRow(
                    decoration: const pw.BoxDecoration(color: PdfColors.blue50),
                    children: [
                      _tableCell('Order No', isHeader: true),
                      _tableCell('Customer', isHeader: true),
                      _tableCell('Total (Rs)', isHeader: true),
                      _tableCell('Advance', isHeader: true),
                      _tableCell('Balance', isHeader: true),
                      _tableCell('Status', isHeader: true),
                    ],
                  ),
                  ...advanceOrders.map((ao) {
                    final oNo = ao['orderNumber']?.toString() ?? '';
                    final cust = ao['customerName']?.toString() ?? '';
                    final tot = double.tryParse(ao['totalAmount']?.toString() ?? '0') ?? 0.0;
                    final adv = double.tryParse(ao['advancePaid']?.toString() ?? '0') ?? 0.0;
                    final bal = double.tryParse(ao['balanceDue']?.toString() ?? '0') ?? 0.0;
                    final st = ao['status']?.toString() ?? '';
                    return pw.TableRow(
                      children: [
                        _tableCell(oNo, isBold: true),
                        _tableCell(cust),
                        _tableCell(tot.toStringAsFixed(2)),
                        _tableCell(adv.toStringAsFixed(2)),
                        _tableCell(bal.toStringAsFixed(2), isBold: bal > 0),
                        _tableCell(st),
                      ],
                    );
                  }),
                ],
              ),
            ],

            pw.SizedBox(height: 30),
            // Sign-off
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Prepared by: Cashier / Mobile User',
                        style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
                    pw.SizedBox(height: 25),
                    pw.Container(width: 140, height: 1, color: PdfColors.grey400),
                    pw.Text('Cashier Signature', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('Verified by: Store Manager',
                        style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
                    pw.SizedBox(height: 25),
                    pw.Container(width: 140, height: 1, color: PdfColors.grey400),
                    pw.Text('Manager Signature & Stamp', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
                  ],
                ),
              ],
            ),
          ];
        },
      ),
    );

    final pdfBytes = await doc.save();
    final filename = 'CredaPOS_Report_${DateFormat('yyyyMMdd').format(_startDate)}.pdf';

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdfBytes,
      name: filename,
    );
  }

  static pw.Widget _tableCell(String text, {bool isHeader = false, bool isBold = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: pw.Text(
        text,
        textAlign: pw.TextAlign.left,
        style: pw.TextStyle(
          fontSize: isHeader ? 9 : 8.5,
          fontWeight: isHeader || isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: isHeader ? PdfColors.blue900 : PdfColors.black,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final conn = context.watch<ConnectionProvider>();

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Business Reports', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            Text('Daily Sales, Collections & PDF Export', style: TextStyle(fontSize: 11, color: AppTheme.textMuted)),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_rounded, color: AppTheme.primary),
            tooltip: 'Download / Print PDF',
            onPressed: conn.isConnected ? _generateAndDownloadPdf : null,
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh Report',
            onPressed: conn.isConnected ? _fetchReport : null,
          ),
        ],
      ),
      body: !conn.canViewReports
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(Icons.lock_outline, size: 52, color: Color(0xFFDC2626)),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      'Access Restricted',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Audit Reports & PDF Export are available to\nStore Manager and Admin accounts only.\n\nPlease ask your manager to log in to access reports.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 14, height: 1.5),
                    ),
                  ],
                ),
              ),
            )
          : !conn.isConnected
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.wifi_off, size: 52, color: AppTheme.textMuted),
                    SizedBox(height: 12),
                    Text('Connect to desktop POS to view live reports and download PDF.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.textMuted, fontSize: 14)),
                  ],
                ),
              ),
            )
          : Column(
              children: [
                // ── Date Filters Row ──────────────────────────────────
                _buildDateFilters(),
                const Divider(height: 1),

                // ── Report Section Switcher ───────────────────────────
                _buildReportTabs(),
                const Divider(height: 1),

                // ── Content Area ──────────────────────────────────────
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _reportData == null
                          ? const Center(child: Text('No report data found.'))
                          : RefreshIndicator(
                              onRefresh: () async => _fetchReport(),
                              child: _buildReportContent(),
                            ),
                ),
              ],
            ),
      bottomNavigationBar: conn.isConnected && _reportData != null
          ? Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              decoration: const BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, -2)),
                ],
              ),
              child: SafeArea(
                top: false,
                child: ElevatedButton.icon(
                  onPressed: _generateAndDownloadPdf,
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 20),
                  label: const Text('Download & Share PDF Report',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    elevation: 2,
                  ),
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildDateFilters() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _filterChip('Today', 0),
                const SizedBox(width: 8),
                _filterChip('Yesterday', 1),
                const SizedBox(width: 8),
                _filterChip('Last 7 Days', 2),
                const SizedBox(width: 8),
                _filterChip('This Month', 3),
                const SizedBox(width: 8),
                InkWell(
                  onTap: _pickCustomDateRange,
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: _datePreset == 4 ? AppTheme.primary.withValues(alpha: 0.12) : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: _datePreset == 4 ? AppTheme.primary : const Color(0xFFCBD5E1),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.calendar_month,
                            size: 14, color: _datePreset == 4 ? AppTheme.primary : AppTheme.textMuted),
                        const SizedBox(width: 4),
                        Text(
                          _datePreset == 4
                              ? '${DateFormat('dd/MM').format(_startDate)} - ${DateFormat('dd/MM').format(_endDate)}'
                              : 'Custom Range',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: _datePreset == 4 ? FontWeight.bold : FontWeight.w600,
                            color: _datePreset == 4 ? AppTheme.primary : AppTheme.textMain,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, int preset) {
    final isSelected = _datePreset == preset;
    return InkWell(
      onTap: () => _selectPreset(preset),
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.primary : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected ? Colors.white : AppTheme.textMain,
          ),
        ),
      ),
    );
  }

  Widget _buildReportTabs() {
    final tabs = [
      (label: 'Sales Invoices', icon: Icons.receipt_long_rounded),
      (label: 'Tender Modes', icon: Icons.payments_rounded),
      (label: 'Advance Orders', icon: Icons.assignment_turned_in_rounded),
      (label: 'Credit Notes', icon: Icons.confirmation_number_rounded),
    ];

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: tabs.asMap().entries.map((entry) {
            final idx = entry.key;
            final item = entry.value;
            final isSelected = _activeReportTab == idx;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                showCheckmark: false,
                avatar: Icon(item.icon, size: 16, color: isSelected ? Colors.white : AppTheme.textMuted),
                label: Text(item.label),
                selected: isSelected,
                selectedColor: AppTheme.primary,
                backgroundColor: const Color(0xFFF1F5F9),
                labelStyle: TextStyle(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                  color: isSelected ? Colors.white : AppTheme.textMain,
                ),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                onSelected: (_) {
                  HapticFeedback.selectionClick();
                  setState(() => _activeReportTab = idx);
                },
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildReportContent() {
    final summary = _reportData!['summary'] as Map<String, dynamic>? ?? {};

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 80),
      children: [
        // ── KPI Summary Cards ──────────────────────────────────────────
        _buildSummaryCards(summary),
        const SizedBox(height: 18),

        // ── Tab Specific Section ───────────────────────────────────────
        if (_activeReportTab == 0) _buildInvoicesList(),
        if (_activeReportTab == 1) _buildTenderBreakdown(summary),
        if (_activeReportTab == 2) _buildAdvanceOrdersList(),
        if (_activeReportTab == 3) _buildCreditNotesList(),
      ],
    );
  }

  Widget _buildSummaryCards(Map<String, dynamic> summary) {
    final totalSales = double.tryParse(summary['salesValue']?.toString() ?? '0') ?? 0.0;
    final salesCount = int.tryParse(summary['salesCount']?.toString() ?? '0') ?? 0;
    final returnsVal = double.tryParse(summary['returnsValue']?.toString() ?? '0') ?? 0.0;
    final cash = double.tryParse(summary['cash']?.toString() ?? '0') ?? 0.0;
    final upi = double.tryParse(summary['upi']?.toString() ?? '0') ?? 0.0;
    final card = double.tryParse(summary['card']?.toString() ?? '0') ?? 0.0;
    final digital = upi + card;

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _MetricTile(
                title: 'Net Sales',
                value: '₹${totalSales.toStringAsFixed(2)}',
                subtitle: '$salesCount Bills Generated',
                color: const Color(0xFF0F172A),
                icon: Icons.trending_up,
                accentColor: const Color(0xFF38BDF8),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _MetricTile(
                title: 'Sales Returns',
                value: '₹${returnsVal.toStringAsFixed(2)}',
                subtitle: 'Returns & Credit Notes',
                color: const Color(0xFF991B1B),
                icon: Icons.keyboard_return,
                accentColor: const Color(0xFFEF4444),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _MetricTile(
                title: 'Cash Collected',
                value: '₹${cash.toStringAsFixed(2)}',
                subtitle: 'Physical Drawer Cash',
                color: const Color(0xFF065F46),
                icon: Icons.payments,
                accentColor: const Color(0xFF10B981),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _MetricTile(
                title: 'Digital (UPI+Card)',
                value: '₹${digital.toStringAsFixed(2)}',
                subtitle: 'Online Bank Credit',
                color: const Color(0xFF5B21B6),
                icon: Icons.qr_code_2,
                accentColor: const Color(0xFF8B5CF6),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildInvoicesList() {
    final rawInvoices = _reportData!['invoices'] as List<dynamic>? ?? [];
    final invoices = rawInvoices.map((e) => Map<String, dynamic>.from(e as Map)).toList();

    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered = invoices.where((inv) {
      final no = inv['invoiceNo']?.toString().toLowerCase() ?? '';
      final cust = inv['customerName']?.toString().toLowerCase() ?? '';
      final phone = inv['customerPhone']?.toString().toLowerCase() ?? '';
      return no.contains(query) || cust.contains(query) || phone.contains(query);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Invoices Log (${filtered.length})',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            Text('${invoices.length} Total Bills',
                style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _searchCtrl,
          decoration: InputDecoration(
            hintText: 'Search by Invoice #, Customer or Mobile...',
            prefixIcon: const Icon(Icons.search, size: 20),
            suffixIcon: _searchCtrl.text.isNotEmpty
                ? IconButton(icon: const Icon(Icons.clear, size: 18), onPressed: () => _searchCtrl.clear())
                : null,
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
          ),
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            alignment: Alignment.center,
            child: const Text('No invoices matching filter.', style: TextStyle(color: AppTheme.textMuted)),
          )
        else
          ...filtered.map((inv) {
            final invNo = inv['invoiceNo']?.toString() ?? '';
            final cust = inv['customerName']?.toString() ?? 'Walk-in';
            final phone = inv['customerPhone']?.toString() ?? '';
            final dt = inv['invoiceDate']?.toString() ?? '';
            final mode = inv['paymentMode']?.toString() ?? 'Cash';
            final amt = double.tryParse(inv['netAmount']?.toString() ?? '0') ?? 0.0;
            final appliedCredit = double.tryParse(inv['appliedCreditAmount']?.toString() ?? '0') ?? 0.0;
            final appliedCreditNo = inv['appliedCreditNoteNo']?.toString() ?? '';

            return Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.receipt, color: AppTheme.primary, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(invNo, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                              Text('₹${amt.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800, fontSize: 15, color: AppTheme.textMain)),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(cust + (phone.isNotEmpty ? ' • $phone' : ''),
                              style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(mode,
                                    style: const TextStyle(
                                        fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textMain)),
                              ),
                              if (appliedCredit > 0) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEDE9FE),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text('🎟️ $appliedCreditNo (-₹$appliedCredit)',
                                      style: const TextStyle(
                                          fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF6D28D9))),
                                ),
                              ],
                              const Spacer(),
                              Text(dt, style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildTenderBreakdown(Map<String, dynamic> summary) {
    final totalSales = double.tryParse(summary['salesValue']?.toString() ?? '0') ?? 0.0;
    final cash = double.tryParse(summary['cash']?.toString() ?? '0') ?? 0.0;
    final upi = double.tryParse(summary['upi']?.toString() ?? '0') ?? 0.0;
    final card = double.tryParse(summary['card']?.toString() ?? '0') ?? 0.0;
    final credit = double.tryParse(summary['credit']?.toString() ?? '0') ?? 0.0;

    final modes = [
      (label: 'Cash Tender', amount: cash, color: const Color(0xFF10B981), icon: Icons.payments),
      (label: 'UPI / QR', amount: upi, color: const Color(0xFF8B5CF6), icon: Icons.qr_code_2),
      (label: 'Card Swipe', amount: card, color: const Color(0xFF38BDF8), icon: Icons.credit_card),
      (label: 'Udhar / Credit', amount: credit, color: const Color(0xFFF59E0B), icon: Icons.menu_book),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Collection Distribution by Payment Channel',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 16),
          ...modes.map((m) {
            final pct = totalSales > 0 ? (m.amount / totalSales).clamp(0.0, 1.0) : 0.0;
            return Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(m.icon, size: 16, color: m.color),
                          const SizedBox(width: 6),
                          Text(m.label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        ],
                      ),
                      Text('₹${m.amount.toStringAsFixed(2)} (${(pct * 100).toStringAsFixed(1)}%)',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: m.color)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: pct,
                      minHeight: 8,
                      backgroundColor: const Color(0xFFF1F5F9),
                      valueColor: AlwaysStoppedAnimation<Color>(m.color),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildAdvanceOrdersList() {
    final rawOrders = _reportData!['advanceOrders'] as List<dynamic>? ?? [];
    final orders = rawOrders.map((e) => Map<String, dynamic>.from(e as Map)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Advance Orders (${orders.length})',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const Text('Pre-booked & Shortage Queue', style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
          ],
        ),
        const SizedBox(height: 12),
        if (orders.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            alignment: Alignment.center,
            child: const Text('No advance orders registered.', style: TextStyle(color: AppTheme.textMuted)),
          )
        else
          ...orders.map((ao) {
            final orderNo = ao['orderNumber']?.toString() ?? '';
            final cust = ao['customerName']?.toString() ?? '';
            final phone = ao['customerPhone']?.toString() ?? '';
            final total = double.tryParse(ao['totalAmount']?.toString() ?? '0') ?? 0.0;
            final adv = double.tryParse(ao['advancePaid']?.toString() ?? '0') ?? 0.0;
            final bal = double.tryParse(ao['balanceDue']?.toString() ?? '0') ?? 0.0;
            final status = ao['status']?.toString() ?? 'Active';
            final items = int.tryParse(ao['totalItems']?.toString() ?? '0') ?? 0;
            final shortage = int.tryParse(ao['shortageCount']?.toString() ?? '0') ?? 0;

            return Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(orderNo,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppTheme.advanceBlue)),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppTheme.advanceBlue.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(status,
                              style: const TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.advanceBlue)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text('$cust • $phone • $items item${items == 1 ? '' : 's'}', style: const TextStyle(fontSize: 12.5, color: AppTheme.textMain)),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _miniStat('Total', '₹${total.toStringAsFixed(2)}'),
                          _miniStat('Advance Paid', '₹${adv.toStringAsFixed(2)}', color: AppTheme.success),
                          _miniStat('Balance Due', '₹${bal.toStringAsFixed(2)}', color: AppTheme.error),
                        ],
                      ),
                    ),
                    if (shortage > 0) ...[
                      const SizedBox(height: 6),
                      Text('⚠️ $shortage item${shortage > 1 ? "s" : ""} in procurement shortage queue',
                          style: const TextStyle(fontSize: 11, color: Color(0xFFD97706), fontWeight: FontWeight.w600)),
                    ],
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildCreditNotesList() {
    final rawNotes = _reportData!['creditNotes'] as List<dynamic>? ?? [];
    final notes = rawNotes.map((e) => Map<String, dynamic>.from(e as Map)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Credit Notes Log (${notes.length})',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const Text('Returns & Store Credits', style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
          ],
        ),
        const SizedBox(height: 12),
        if (notes.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            alignment: Alignment.center,
            child: const Text('No credit notes issued in this date range.',
                style: TextStyle(color: AppTheme.textMuted)),
          )
        else
          ...notes.map((cn) {
            final retNo = cn['returnNo']?.toString() ?? '';
            final cust = cn['customerName']?.toString() ?? 'Walk-in';
            final origInv = cn['originalInvoice']?.toString() ?? '';
            final redeemable = double.tryParse(cn['redeemableAmount']?.toString() ?? '0') ?? 0.0;
            final dt = cn['date']?.toString() ?? '';

            return Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEDE9FE),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.confirmation_number_outlined, color: Color(0xFF7C3AED), size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(retNo, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                              Text('₹${redeemable.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800, fontSize: 15, color: Color(0xFF7C3AED))),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(cust + (origInv.isNotEmpty ? ' • Inv: $origInv' : ''),
                              style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                          const SizedBox(height: 4),
                          Text('Date: $dt', style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _miniStat(String label, String value, {Color? color}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 10.5, color: AppTheme.textMuted)),
        Text(value, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: color ?? AppTheme.textMain)),
      ],
    );
  }
}

class _MetricTile extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  final Color color;
  final IconData icon;
  final Color accentColor;

  const _MetricTile({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.color,
    required this.icon,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(color: Color(0x12000000), blurRadius: 8, offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFCBD5E1))),
              Icon(icon, size: 16, color: accentColor),
            ],
          ),
          const SizedBox(height: 8),
          Text(value,
              style: const TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: -0.2)),
          const SizedBox(height: 4),
          Text(subtitle,
              style: const TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8), fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}
