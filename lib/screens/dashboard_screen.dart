import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app_theme.dart';
import '../models/ws_message.dart';
import '../providers/connection_provider.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  bool _loading = false;
  Map<String, dynamic>? _dashboardData;
  StreamSubscription? _wsSub;

  @override
  void initState() {
    super.initState();
    _fetchDashboard();
  }

  void _fetchDashboard() {
    final conn = context.read<ConnectionProvider>();
    if (!conn.isConnected) return;
    
    setState(() => _loading = true);

    _wsSub?.cancel();
    _wsSub = conn.wsService.messageStream.listen((msg) {
      if (msg.type == WsMessageType.dashboardResult) {
        if (mounted) {
          setState(() {
            _dashboardData = msg.payload;
            _loading = false;
          });
        }
      }
    });

    conn.wsService.sendMessage({'type': 'DASHBOARD_QUERY'});
    
    Future.delayed(const Duration(seconds: 5), () {
      if (mounted && _loading) {
        setState(() => _loading = false);
      }
    });
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final conn = context.watch<ConnectionProvider>();
    
    return Scaffold(
      appBar: AppBar(
        title: const Text("Today's Dashboard"),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: conn.isConnected ? _fetchDashboard : null,
          )
        ],
      ),
      body: !conn.isConnected
          ? const Center(child: Text('Connect to desktop to view dashboard.'))
          : _loading
              ? const Center(child: CircularProgressIndicator())
              : _dashboardData == null
                  ? const Center(child: Text('No data available.'))
                  : _buildDashboardView(),
    );
  }

  Widget _buildDashboardView() {
    double amount(String key) =>
        double.tryParse(_dashboardData![key]?.toString() ?? '') ?? 0.0;
    int count(String key) =>
        int.tryParse(_dashboardData![key]?.toString() ?? '') ?? 0;

    final salesVal = amount('salesValue');
    final salesCnt = count('salesCount');
    final retVal = amount('returnsValue');
    
    final cash = amount('cash');
    final card = amount('card');
    final upi = amount('upi');
    final credit = amount('credit');
    
    return RefreshIndicator(
      onRefresh: () async => _fetchDashboard(),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _StatCard(title: 'Net Sales', value: '₹${salesVal.toStringAsFixed(2)}', subtitle: '$salesCnt Invoices', color: AppTheme.primary),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: _StatCard(title: 'Returns', value: '₹${retVal.toStringAsFixed(2)}', color: AppTheme.error)),
              const SizedBox(width: 16),
              Expanded(child: _StatCard(title: 'Cash', value: '₹${cash.toStringAsFixed(2)}', color: AppTheme.success)),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: _StatCard(title: 'UPI', value: '₹${upi.toStringAsFixed(2)}', color: Colors.blue)),
              const SizedBox(width: 16),
              Expanded(child: _StatCard(title: 'Card', value: '₹${card.toStringAsFixed(2)}', color: Colors.orange)),
            ],
          ),
          const SizedBox(height: 16),
          _StatCard(title: 'Udhar (Credit)', value: '₹${credit.toStringAsFixed(2)}', color: Colors.purple),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String title;
  final String value;
  final String? subtitle;
  final Color color;

  const _StatCard({required this.title, required this.value, this.subtitle, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title, style: const TextStyle(fontSize: 14, color: AppTheme.textMuted, fontWeight: FontWeight.w600)),
              Icon(Icons.analytics_outlined, size: 16, color: color.withValues(alpha: 0.5)),
            ],
          ),
          const SizedBox(height: 12),
          Text(value, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: color, letterSpacing: -0.5)),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
              child: Text(subtitle!, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
            ),
          ],
        ],
      ),
    );
  }
}
