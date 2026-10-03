// lib/screens/catalog_screen.dart
// Offline product browser backed by local SQLite cache.

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app_theme.dart';
import '../models/product.dart';
import '../providers/scanner_provider.dart';
import '../services/database_service.dart';
import '../providers/connection_provider.dart';
import '../models/ws_message.dart';

String _formatExpiry(dynamic value) {
  final raw = value?.toString().trim() ?? '';
  if (raw.isEmpty) return '-';

  // Desktop currently sends ISO dates (YYYY-MM-DD). Display only month/year.
  final iso = RegExp(r'^(\d{4})-(\d{1,2})').firstMatch(raw);
  if (iso != null) {
    return '${iso.group(2)!.padLeft(2, '0')}/${iso.group(1)!.substring(2)}';
  }

  // Also accept MM/YYYY, MM-YYYY, MM/YY, or MM-YY from older data.
  final monthYear = RegExp(r'^(\d{1,2})[/-](\d{2}|\d{4})').firstMatch(raw);
  if (monthYear != null) {
    final month = monthYear.group(1)!.padLeft(2, '0');
    final year = monthYear.group(2)!;
    return '$month/${year.length == 4 ? year.substring(2) : year}';
  }

  return raw;
}


class CatalogScreen extends StatefulWidget {
  const CatalogScreen({super.key});

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final DatabaseService _db = DatabaseService();
  final TextEditingController _searchCtrl = TextEditingController();

  List<Product> _products = [];
  int _totalCached = 0;
  bool _loading = true;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load();
    _searchCtrl.addListener(_onSearchChanged);
  }

  Future<void> _load({String query = ''}) async {
    setState(() => _loading = true);
    final results = query.isEmpty
        ? await _db.getAllCachedProducts()
        : await _db.searchProducts(query);
    final total = await _db.getCachedProductCount();
    if (!mounted) return;
    setState(() {
      _products = results;
      _totalCached = total;
      _loading = false;
    });
  }

  void _onSearchChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      _load(query: _searchCtrl.text.trim());
    });
  }

  void _addToCart(Product product, {String? batchNo}) {
    context.read<ScannerProvider>().processScan(product.barcode, batchNo: batchNo);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(batchNo == null || batchNo.isEmpty
            ? 'Added: ${product.name}'
            : 'Added: ${product.name} (Batch $batchNo)'),
        backgroundColor: AppTheme.success,
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
  void _showStockCheckModal(Product product) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (bCtx) => _StockCheckBottomSheet(product: product, onAddToCart: (batchNo) {
        Navigator.pop(bCtx);
        _addToCart(product, batchNo: batchNo);
      }),
    );
  }


  @override
  void dispose() {
    _searchCtrl.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Product Catalog'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _searchCtrl,
              builder: (context, value, child) {
                return TextField(
                  controller: _searchCtrl,
                  style: const TextStyle(color: AppTheme.textMain),
                  decoration: InputDecoration(
                    hintText: 'Search by name or barcode…',
                    hintStyle: const TextStyle(color: AppTheme.textMuted),
                    prefixIcon: const Icon(Icons.search, color: AppTheme.textMuted),
                    suffixIcon: value.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, color: AppTheme.textMuted),
                            onPressed: () {
                              _searchCtrl.clear();
                              _load();
                            },
                          )
                        : null,
                    fillColor: AppTheme.background,
                    filled: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none),
                  ),
                );
              },
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          // Cache info bar
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            color: AppTheme.surface,
            child: Row(
              children: [
                Text(
                  '$_totalCached products cached locally',
                  style: const TextStyle(
                      fontSize: 12, color: AppTheme.textMuted),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () => _load(query: _searchCtrl.text.trim()),
                  icon: const Icon(Icons.refresh, size: 14),
                  label: const Text('Refresh', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    foregroundColor: AppTheme.primary,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ),
          ),

          // Product list
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: AppTheme.primary))
                : _products.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.inventory_2_outlined,
                                size: 64, color: Colors.grey[300]),
                            const SizedBox(height: 16),
                            Text(
                              _totalCached == 0
                                  ? 'No products cached\nConnect to desktop to sync catalog'
                                  : 'No results for "${_searchCtrl.text}"',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.grey[500], fontSize: 14),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        color: AppTheme.primary,
                        onRefresh: () => _load(query: _searchCtrl.text.trim()),
                        child: ListView.separated(
                          padding: const EdgeInsets.all(12),
                          itemCount: _products.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (ctx, i) {
                            final p = _products[i];
                            return Card(
                              margin: EdgeInsets.zero,
                              child: ListTile(
                                isThreeLine: true,
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 8),
                                title: Text(p.name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600, fontSize: 14)),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (p.barcode.isNotEmpty)
                                      Text(p.barcode,
                                          style: const TextStyle(
                                              fontSize: 12,
                                              color: AppTheme.textMuted,
                                              fontFamily: 'monospace')),
                                    if (p.category.isNotEmpty)
                                      Text(p.category,
                                          style: const TextStyle(
                                              fontSize: 11, color: AppTheme.textMuted)),
                                    Text('Available: ${p.availableNetQty}',
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: p.availableNetQty > 0
                                                ? AppTheme.success
                                                : AppTheme.error)),
                                  ],
                                ),
                                trailing: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      '₹${p.mrp.toStringAsFixed(2)}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16,
                                          color: AppTheme.primary),
                                    ),
                                    if (p.unitCode.isNotEmpty)
                                      Text(p.unitCode,
                                          style: const TextStyle(
                                              fontSize: 10, color: AppTheme.textMuted)),
                                  ],
                                ),
                                onTap: () => _showStockCheckModal(p),
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}


class _StockCheckBottomSheet extends StatefulWidget {
  final Product product;
  final ValueChanged<String?> onAddToCart;
  const _StockCheckBottomSheet({required this.product, required this.onAddToCart});

  @override
  State<_StockCheckBottomSheet> createState() => _StockCheckBottomSheetState();
}

class _StockCheckBottomSheetState extends State<_StockCheckBottomSheet> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _stockData;
  StreamSubscription? _wsSub;

  @override
  void initState() {
    super.initState();
    _fetchStock();
  }

  void _fetchStock() {
    final conn = context.read<ConnectionProvider>();
    if (!conn.isConnected) {
      setState(() {
        _loading = false;
        _error = 'Not connected to desktop POS';
      });
      return;
    }
    
    // Subscribe to messages
    _wsSub = conn.wsService.messageStream.listen((msg) {
      if (msg.type == WsMessageType.stockResult && msg.getString('barcode') == widget.product.barcode) {
        if (mounted) {
          setState(() {
            _loading = false;
            _stockData = msg.payload;
          });
        }
      }
    });

    // Send query
    conn.wsService.sendMessage({
      'type': 'STOCK_QUERY',
      'barcode': widget.product.barcode,
    });
    
    // Timeout
    Future.delayed(const Duration(seconds: 5), () {
      if (mounted && _loading) {
        setState(() {
          _loading = false;
          _error = 'Timed out waiting for desktop response';
        });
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
    final item = _stockData?['item'] as Map<String, dynamic>?;
    final batches = (_stockData?['batches'] as List<dynamic>?) ?? const [];
    final totalStock = int.tryParse('${item?['currentStock'] ?? 0}') ?? 0;
    final hasBatches = batches.isNotEmpty;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * .82,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(widget.product.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
            ],
          ),
          Text('Barcode: ${widget.product.barcode}', style: const TextStyle(color: AppTheme.textMuted, fontFamily: 'monospace')),
          const SizedBox(height: 20),
          
          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
          else if (_error != null)
            Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(_error!, style: const TextStyle(color: AppTheme.error))))
          else if (_stockData == null || _stockData!['item'] == null)
            const Center(child: Padding(padding: EdgeInsets.all(32), child: Text('Item not found in desktop inventory.')))
          else ...[
            _buildStockDetails(_stockData!),
          ],
          
              if (!hasBatches && _stockData != null && item != null) ...[
                const SizedBox(height: 16),
                if (totalStock > 0)
                  ElevatedButton.icon(
                    onPressed: () => widget.onAddToCart(null),
                    icon: const Icon(Icons.add_shopping_cart),
                    label: const Text('Add to Cart'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.success,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: const Center(
                      child: Text('Out of stock', style: TextStyle(color: AppTheme.textMuted, fontWeight: FontWeight.w600)),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStockDetails(Map<String, dynamic> data) {
    final item = data['item'] as Map<String, dynamic>;
    final batches = (data['batches'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [];
    
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _InfoChip(label: 'Total Stock', value: '${item['currentStock']}'),
            _InfoChip(label: 'MRP', value: '₹${item['mrp']}'),
          ],
        ),
        const SizedBox(height: 16),
        const Text('Available Batches', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        const SizedBox(height: 8),
        if (batches.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.grey.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: const Row(
              children: [
                Icon(Icons.info_outline, size: 18, color: AppTheme.textMuted),
                SizedBox(width: 8),
                Expanded(child: Text('No active batches found', style: TextStyle(color: AppTheme.textMuted))),
              ],
            ),
          )
        else
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: Colors.grey.shade300),
              borderRadius: BorderRadius.circular(8),
            ),
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: batches.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (ctx, i) {
                final b = batches[i];
                return Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(b['batchNo'] ?? '-', style: const TextStyle(fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis),
                            Text('Exp: ${_formatExpiry(b['expiry'])}', style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text('Qty: ${b['stock']}', style: const TextStyle(fontWeight: FontWeight.w600, color: AppTheme.primary)),
                          if (b['rack'] != null && b['rack'].toString().isNotEmpty)
                            Text('Rack: ${b['rack']}', style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                        ],
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 58,
                        child: OutlinedButton(
                          onPressed: (int.tryParse('${b['stock']}') ?? 0) > 0
                              ? () => widget.onAddToCart(b['batchNo']?.toString())
                              : null,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                            minimumSize: Size.zero,
                          ),
                          child: const Text('Add'),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _InfoChip extends StatelessWidget {
  final String label;
  final String value;
  const _InfoChip({required this.label, required this.value});
  
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.primary)),
        ],
      ),
    );
  }
}
