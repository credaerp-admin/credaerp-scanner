// lib/screens/catalog_screen.dart
// Offline product browser backed by local SQLite cache with Advance Order booking support.

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../app_theme.dart';
import '../models/product.dart';
import '../providers/scanner_provider.dart';
import '../providers/advance_order_provider.dart';
import '../providers/cart_provider.dart';
import '../services/database_service.dart';
import '../providers/connection_provider.dart';
import '../models/ws_message.dart';
import '../widgets/interactive_item_button.dart';
import '../widgets/floating_order_bar.dart';
import '../widgets/medicine_action_sheet.dart';
import '../widgets/variant_picker_sheet.dart';

String _formatExpiry(dynamic value) {
  final raw = value?.toString().trim() ?? '';
  if (raw.isEmpty) return '-';

  final iso = RegExp(r'^(\d{4})-(\d{1,2})').firstMatch(raw);
  if (iso != null) {
    return '${iso.group(2)!.padLeft(2, '0')}/${iso.group(1)!.substring(2)}';
  }

  final monthYear = RegExp(r'^(\d{1,2})[/-](\d{2}|\d{4})').firstMatch(raw);
  if (monthYear != null) {
    final month = monthYear.group(1)!.padLeft(2, '0');
    final year = monthYear.group(2)!;
    return '$month/${year.length == 4 ? year.substring(2) : year}';
  }

  return raw;
}

enum CatalogFilter { all, inStock, outOfStock }

class CatalogScreen extends StatefulWidget {
  final void Function(int tabIndex)? onNavigateTab;
  const CatalogScreen({super.key, this.onNavigateTab});

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final DatabaseService _db = DatabaseService();
  final TextEditingController _searchCtrl = TextEditingController();

  List<Product> _allLoaded = [];
  List<Product> _displayedProducts = [];
  int _totalCached = 0;
  bool _loading = true;
  Timer? _debounce;
  CatalogFilter _filter = CatalogFilter.all;
  StreamSubscription? _catalogSyncSub;

  @override
  void initState() {
    super.initState();
    _load();
    _searchCtrl.addListener(_onSearchChanged);
    final conn = context.read<ConnectionProvider>();
    _catalogSyncSub = conn.wsService.messageStream.listen((msg) {
      if (msg.type == WsMessageType.catalogSync) {
        if (mounted) _load(query: _searchCtrl.text.trim());
      }
    });
  }

  Future<void> _load({String query = ''}) async {
    setState(() => _loading = true);
    final results = query.isEmpty
        ? await _db.getAllCachedProducts()
        : await _db.searchProducts(query);
    final total = await _db.getCachedProductCount();
    if (!mounted) return;
    setState(() {
      _allLoaded = results;
      _applyFilter();
      _totalCached = total;
      _loading = false;
    });
  }

  void _applyFilter() {
    if (_filter == CatalogFilter.inStock) {
      _displayedProducts = _allLoaded.where((p) => p.availableNetQty > 0).toList();
    } else if (_filter == CatalogFilter.outOfStock) {
      _displayedProducts = _allLoaded.where((p) => p.availableNetQty <= 0).toList();
    } else {
      _displayedProducts = List.from(_allLoaded);
    }
  }

  void _onSearchChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      _load(query: _searchCtrl.text.trim());
    });
  }

  bool _ensureOnline() {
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
      return false;
    }
    return true;
  }

  void _addToCart(Product product, {int packs = 1, String? batchNo, int? variantId, String? variantLabel}) {
    if (!_ensureOnline()) return;
    context.read<ScannerProvider>().processScan(
      product.barcode,
      qty: packs,
      batchNo: batchNo,
      variantId: variantId,
    );
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final detail = variantLabel != null
        ? ' ($variantLabel)'
        : (batchNo != null && batchNo.isNotEmpty ? ' (Batch $batchNo)' : '');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Added $packs unit(s) to POS cart: ${product.name}$detail'),
        backgroundColor: AppTheme.success,
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: 'View Cart',
          textColor: Colors.white,
          onPressed: () => widget.onNavigateTab?.call(4),
        ),
      ),
    );
  }

  void _addToAdvanceOrder(Product product, {int? qty}) {
    if (!_ensureOnline()) return;
    context.read<AdvanceOrderProvider>().addProduct(product, qty: qty);
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final effectiveUnits = qty ?? product.packSize;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Added $effectiveUnits unit(s) to Advance Order: ${product.name}'),
        backgroundColor: AppTheme.advanceBlue,
        duration: const Duration(seconds: 4),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: 'View Order',
          textColor: Colors.white,
          onPressed: () => widget.onNavigateTab?.call(4),
        ),
      ),
    );
  }

  void _openAddSheet(Product product) {
    if (!_ensureOnline()) return;
    MedicineActionSheet.show(
      context: context,
      product: product,
      onAddToPosCart: (action) {
        if (!_ensureOnline()) return;
        final provider = context.read<ScannerProvider>();
        if (action.isLooseMode) {
          // Loose sale: send 0 packs + N loose units so desktop sets looseQuantity
          provider.processScan(product.barcode, qty: 0, looseQty: action.looseUnits);
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Added ${action.looseUnits} unit(s) [loose] to POS cart: ${product.name}'),
              backgroundColor: AppTheme.success,
              duration: const Duration(seconds: 3),
              behavior: SnackBarBehavior.floating,
              action: SnackBarAction(
                label: 'View Cart',
                textColor: Colors.white,
                onPressed: () => widget.onNavigateTab?.call(4),
              ),
            ),
          );
        } else {
          _addToCart(product, packs: action.packs);
        }
      },
      onAddToAdvanceOrder: (units) => _addToAdvanceOrder(product, qty: units),
    );
  }

  void _showStockCheckModal(Product product) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (bCtx) => _StockCheckBottomSheet(
        product: product,
        onAddToCart: (batchNo, {int? variantId, String? variantLabel, int? packs}) {
          if (!_ensureOnline()) return;
          Navigator.pop(bCtx);
          _addToCart(product, packs: packs ?? 1, batchNo: batchNo, variantId: variantId, variantLabel: variantLabel);
        },
        onAddToAdvanceOrder: (p) {
          if (!_ensureOnline()) return;
          Navigator.pop(bCtx);
          _addToAdvanceOrder(p);
        },
      ),
    );
  }

  @override
  void dispose() {
    _catalogSyncSub?.cancel();
    _searchCtrl.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final advOrder = context.watch<AdvanceOrderProvider>();
    final conn = context.watch<ConnectionProvider>();

    return Scaffold(
      bottomNavigationBar: advOrder.itemCount > 0
          ? FloatingOrderSummaryBar(
              itemCount: advOrder.itemCount,
              totalAmount: advOrder.grandTotal,
              onViewOrder: () => widget.onNavigateTab?.call(4),
            )
          : null,
      appBar: AppBar(
        title: Text(context.watch<ConnectionProvider>().isPharmacy ? 'Medicine Catalog' : 'Product Catalog'),
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(conn.isWholesaleMode && !conn.isPharmacy ? 140 : 104),
          child: Column(
            children: [
              // ── Wholesale Mode Banner ─────────────────────────────────
              if (conn.isWholesaleMode && !conn.isPharmacy)
                Container(
                  width: double.infinity,
                  color: const Color(0xFF0D9488),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Text(
                    '🏭 Wholesale Mode${conn.selectedCustomerName.isNotEmpty ? ' — ${conn.selectedCustomerName}' : ''} · Wholesale prices shown',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ),
              // Search input
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _searchCtrl,
                  builder: (context, value, child) {
                    final isPharma = context.read<ConnectionProvider>().isPharmacy;
                    return TextField(
                      controller: _searchCtrl,
                      style: const TextStyle(color: AppTheme.textMain, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: isPharma ? 'Search medicine name or barcode…' : 'Search product name, SKU or barcode…',
                        prefixIcon: const Icon(Icons.search, size: 20),
                        suffixIcon: value.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  _load();
                                },
                              )
                            : null,
                        fillColor: AppTheme.background,
                        filled: true,
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: AppTheme.border)),
                      ),
                    );
                  },
                ),
              ),
              // Stock Filter Chips
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: Row(
                  children: [
                    _buildFilterChip('All', CatalogFilter.all),
                    const SizedBox(width: 8),
                    _buildFilterChip('🟢 In Stock', CatalogFilter.inStock),
                    const SizedBox(width: 8),
                    _buildFilterChip('🔴 Out of Stock', CatalogFilter.outOfStock),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          if (!conn.isConnected)
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Icon(
                          Icons.wifi_off_rounded,
                          size: 52,
                          color: Color(0xFFDC2626),
                        ),
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'Terminal Disconnected',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.textMain,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        context.watch<ConnectionProvider>().isPharmacy
                            ? 'Connect to the desktop POS to view live store inventory, batch stock, and verified pack sizes.'
                            : 'Connect to the desktop POS to view live store inventory, variant stock, and pricing.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppTheme.textMuted,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 24),
                      ElevatedButton.icon(
                        onPressed: () => widget.onNavigateTab?.call(5),
                        icon: const Icon(Icons.sync_rounded),
                        label: const Text('Connect to Desktop POS'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else ...[
            // Cache info bar
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              color: AppTheme.background,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Showing ${_displayedProducts.length} ${context.watch<ConnectionProvider>().isPharmacy ? 'medicines' : 'items'}',
                    style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                  ),
                  Text(
                    '$_totalCached synced',
                    style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textMuted,
                        fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AppTheme.border),

            // Product list
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _displayedProducts.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.inventory_2_outlined,
                                  size: 56, color: Colors.grey[300]),
                              const SizedBox(height: 12),
                              Text(
                                _searchCtrl.text.isEmpty
                                    ? (_filter == CatalogFilter.outOfStock
                                        ? 'No out of stock ${context.watch<ConnectionProvider>().isPharmacy ? 'medicines' : 'items'} found'
                                        : 'No products in local catalog.\nPull down to refresh.')
                                    : 'No results for "${_searchCtrl.text}"',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.grey[600], fontSize: 14),
                              ),
                            ],
                          ),
                        )
                    : RefreshIndicator(
                        color: AppTheme.primary,
                        onRefresh: () async {
                          if (conn.isConnected) {
                            conn.wsService.sendMessage({'type': 'REQUEST_CATALOG'});
                          }
                          await _load(query: _searchCtrl.text.trim());
                        },
                        child: ListView.separated(
                          padding: const EdgeInsets.all(12),
                          itemCount: _displayedProducts.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (ctx, i) {
                            final p = _displayedProducts[i];
                            final posCart = context.watch<CartProvider>();
                            final currentPosQty = posCart.getItemQuantity(p.barcode);
                            final currentAdvQty =
                                advOrder.getProductQuantity(p.barcode, p.name);
                            final isOutOfStock = p.availableNetQty <= 0;
                            final hasInCart = currentAdvQty > 0 || currentPosQty > 0;

                            return Card(
                              margin: EdgeInsets.zero,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                                side: BorderSide(
                                  color: currentAdvQty > 0
                                      ? AppTheme.advanceBlue.withValues(alpha: 0.5)
                                      : currentPosQty > 0
                                          ? const Color(0xFF16A34A).withValues(alpha: 0.5)
                                          : AppTheme.border,
                                  width: hasInCart ? 1.5 : 1,
                                ),
                              ),
                              child: InkWell(
                                onTap: () => _showStockCheckModal(p),
                                borderRadius: BorderRadius.circular(14),
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              p.name,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 14.5,
                                                color: AppTheme.textMain,
                                              ),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            const SizedBox(height: 4),
                                            Wrap(
                                              crossAxisAlignment: WrapCrossAlignment.center,
                                              spacing: 8,
                                              runSpacing: 4,
                                              children: [
                                                if (p.category.isNotEmpty) ...[
                                                  Text(
                                                    p.category,
                                                    style: const TextStyle(
                                                        fontSize: 11.5,
                                                        color: AppTheme.textMuted),
                                                  ),
                                                ],
                                                Text(
                                                  'Pack: ${p.packagingDisplay}',
                                                  style: const TextStyle(
                                                      fontSize: 11.5,
                                                      color: AppTheme.textMuted),
                                                ),
                                                if (!p.allowLooseSale && p.packSize > 1) ...[
                                                  const SizedBox(width: 6),
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                                    decoration: BoxDecoration(
                                                      color: const Color(0xFFFEF3C7),
                                                      borderRadius: BorderRadius.circular(4),
                                                    ),
                                                    child: const Text(
                                                      'Pack Only',
                                                      style: TextStyle(
                                                        fontSize: 9.5,
                                                        fontWeight: FontWeight.w700,
                                                        color: Color(0xFF92400E),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            Wrap(
                                              crossAxisAlignment: WrapCrossAlignment.center,
                                              spacing: 6,
                                              runSpacing: 4,
                                              children: [
                                                Text(
                                                  '₹${p.effectivePrice(conn.isPharmacy, isWholesale: conn.isWholesaleMode).toStringAsFixed(2)}',
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 15,
                                                    color: conn.isWholesaleMode
                                                        ? const Color(0xFF0D9488) // teal for wholesale
                                                        : AppTheme.primary,
                                                  ),
                                                ),
                                                // Show strikethrough selling rate when wholesale price is lower
                                                if (conn.isWholesaleMode &&
                                                    p.wholesaleRate != null &&
                                                    p.wholesaleRate! > 0 &&
                                                    p.sellingRate > p.wholesaleRate!) ...[
                                                  Text(
                                                    '₹${p.sellingRate.toStringAsFixed(2)}',
                                                    style: const TextStyle(
                                                      fontSize: 11.5,
                                                      decoration: TextDecoration.lineThrough,
                                                      color: AppTheme.textMuted,
                                                    ),
                                                  ),
                                                ] else if (!conn.isPharmacy &&
                                                    p.sellingRate > 0 &&
                                                    p.sellingRate < p.mrp) ...[
                                                  Text(
                                                    '₹${p.mrp.toStringAsFixed(2)}',
                                                    style: const TextStyle(
                                                      fontSize: 11.5,
                                                      decoration: TextDecoration.lineThrough,
                                                      color: AppTheme.textMuted,
                                                    ),
                                                  ),
                                                ],
                                                if (p.packSize > 1) ...[
                                                  Text(
                                                    '(₹${(p.effectivePrice(conn.isPharmacy, isWholesale: conn.isWholesaleMode) / p.packSize).toStringAsFixed(2)}/u)',
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.w600,
                                                      color: AppTheme.textMuted,
                                                    ),
                                                  ),
                                                ],
                                                StockStatusBadge(
                                                    stock: p.availableNetQty),
                                              ],
                                            ),
                                            if (currentPosQty > 0 || currentAdvQty > 0) ...[
                                              const SizedBox(height: 6),
                                              Wrap(
                                                spacing: 6,
                                                runSpacing: 4,
                                                children: [
                                                  if (currentPosQty > 0)
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                      decoration: BoxDecoration(
                                                        color: const Color(0xFFDCFCE7),
                                                        borderRadius: BorderRadius.circular(6),
                                                        border: Border.all(color: const Color(0xFF86EFAC)),
                                                      ),
                                                      child: Text(
                                                        '🛒 POS: $currentPosQty units',
                                                        style: const TextStyle(
                                                          fontSize: 10.5,
                                                          fontWeight: FontWeight.w700,
                                                          color: Color(0xFF15803D),
                                                        ),
                                                      ),
                                                    ),
                                                  if (currentAdvQty > 0)
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                      decoration: BoxDecoration(
                                                        color: const Color(0xFFEFF6FF),
                                                        borderRadius: BorderRadius.circular(6),
                                                        border: Border.all(color: const Color(0xFFBFDBFE)),
                                                      ),
                                                      child: Text(
                                                        '📋 Adv: $currentAdvQty units',
                                                        style: const TextStyle(
                                                          fontSize: 10.5,
                                                          fontWeight: FontWeight.w700,
                                                          color: Color(0xFF1D4ED8),
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          InteractiveItemButton(
                                            quantity: currentAdvQty,
                                            isOutOfStock: isOutOfStock,
                                            onAdd: () {
                                              if (!_ensureOnline()) return;
                                              _openAddSheet(p);
                                            },
                                            onIncrement: () {
                                              if (!_ensureOnline()) return;
                                              _addToAdvanceOrder(p);
                                            },
                                            onDecrement: () {
                                              advOrder.decrementProduct(p);
                                            },
                                          ),
                                          const SizedBox(height: 8),
                                          InkWell(
                                            onTap: () => _showStockCheckModal(p),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            child: Padding(
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 4, vertical: 2),
                                              child: Text(
                                                context.watch<ConnectionProvider>().isPharmacy
                                                    ? 'Batches ›'
                                                    : 'Variants ›',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  color: AppTheme.textMuted,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, CatalogFilter filter) {
    final bool isSelected = _filter == filter;
    return InkWell(
      onTap: () {
        setState(() {
          _filter = filter;
          _applyFilter();
        });
      },
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected
              ? AppTheme.primary.withValues(alpha: 0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? AppTheme.primary : AppTheme.border,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected ? AppTheme.primary : AppTheme.textMuted,
          ),
        ),
      ),
    );
  }
}

class _StockCheckBottomSheet extends StatefulWidget {
  final Product product;
  final void Function(String? batchNo, {int? variantId, String? variantLabel, int? packs}) onAddToCart;
  final ValueChanged<Product> onAddToAdvanceOrder;

  const _StockCheckBottomSheet({
    required this.product,
    required this.onAddToCart,
    required this.onAddToAdvanceOrder,
  });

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

    _wsSub = conn.wsService.messageStream.listen((msg) {
      if (msg.type == WsMessageType.stockResult &&
          msg.getString('barcode') == widget.product.barcode) {
        if (mounted) {
          setState(() {
            _loading = false;
            _stockData = msg.payload;
          });
        }
      }
    });

    conn.wsService.sendMessage({
      'type': 'STOCK_QUERY',
      'barcode': widget.product.barcode,
    });

    Future.delayed(const Duration(seconds: 4), () {
      if (mounted && _loading) {
        setState(() {
          _loading = false;
          _error = 'Desktop stock check timed out. Showing catalog info.';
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
    final totalStock = item != null
        ? (int.tryParse('${item['currentStock']}') ?? widget.product.availableNetQty)
        : widget.product.availableNetQty;
    final batches = (_stockData?['batches'] as List<dynamic>?)
            ?.cast<Map<String, dynamic>>() ??
        [];
    final hasBatches = batches.isNotEmpty;

    final rawVariants = (_stockData?['variants'] as List<dynamic>?)
            ?.cast<Map<String, dynamic>>() ??
        [];
    final variants = rawVariants.map((v) => VariantItemInfo.fromJson(v)).toList();
    final hasVariants = variants.isNotEmpty;

    return DraggableScrollableSheet(
      initialChildSize: 0.65,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      expand: false,
      builder: (_, scrollController) => Padding(
        padding: const EdgeInsets.all(20),
        child: ListView(
          controller: scrollController,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(widget.product.name,
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                ),
                IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context)),
              ],
            ),
            Row(
              children: [
                Text('Barcode: ${widget.product.barcode}',
                    style: const TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 12,
                        fontFamily: 'monospace')),
                const Spacer(),
                StockStatusBadge(stock: totalStock),
              ],
            ),
            const SizedBox(height: 16),

            if (_loading)
              const Center(
                  child: Padding(
                      padding: EdgeInsets.all(32),
                      child: CircularProgressIndicator()))
            else if (_error != null)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.warningSoft,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.warning.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline, color: AppTheme.warning, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(_error!,
                            style: const TextStyle(
                                color: AppTheme.warning, fontSize: 12))),
                  ],
                ),
              )
            else ...[
              _buildStockDetails(_stockData ?? {}, variants),
            ],

            const SizedBox(height: 16),

            // Out-of-stock guidance card
            if (totalStock <= 0)
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.errorSoft,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFECDD3)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.inventory_2_outlined,
                        color: Color(0xFFE11D48), size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'This item is Out of Stock. Place an Advance Order to collect advance payment and auto-queue for vendor procurement.',
                        style: TextStyle(fontSize: 12, color: Color(0xFF9F1239)),
                      ),
                    ),
                  ],
                ),
              ),

            // Action Buttons
            if (totalStock > 0 && hasVariants)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ElevatedButton.icon(
                  onPressed: () {
                    VariantPickerSheet.show(
                      context: context,
                      product: widget.product,
                      variants: variants,
                      onSelectVariant: (v, qty) {
                        widget.onAddToCart(null, variantId: v.id, variantLabel: v.displayTitle, packs: qty);
                      },
                    );
                  },
                  icon: const Icon(Icons.style),
                  label: const Text('Select Variant / Size (POS Cart)'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.success,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              )
            else if (totalStock > 0 && !hasBatches)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ElevatedButton.icon(
                  onPressed: () => widget.onAddToCart(null),
                  icon: const Icon(Icons.add_shopping_cart),
                  label: const Text('Add to POS Cart'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.success,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),

            // Dedicated Advance Order Button (Supports In-Stock, Low-Stock, Out-of-Stock!)
            ElevatedButton.icon(
              onPressed: () => widget.onAddToAdvanceOrder(widget.product),
              icon: const Icon(Icons.assignment),
              label: Text(
                totalStock <= 0
                    ? 'Book Advance Order (Out of Stock)'
                    : 'Book Advance Order',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStockDetails(Map<String, dynamic> data, List<VariantItemInfo> variants) {
    final item = data['item'] as Map<String, dynamic>? ?? {};
    final batches = (data['batches'] as List<dynamic>?)
            ?.cast<Map<String, dynamic>>() ??
        [];

    final isPharmacy = context.read<ConnectionProvider>().isPharmacy;
    final rawMrp = (item['mrp'] as num?)?.toDouble() ?? widget.product.mrp;
    final rawSelling = (item['sellingRate'] as num?)?.toDouble() ?? widget.product.sellingRate;
    final effectivePrice = (!isPharmacy && rawSelling > 0) ? rawSelling : rawMrp;
    final mrpDisplay = '₹${effectivePrice.toStringAsFixed(2)}';
    final priceLabel = (!isPharmacy && rawSelling > 0 && rawSelling < rawMrp)
        ? 'Sale Price (MRP ₹${rawMrp.toStringAsFixed(0)})'
        : 'MRP';
    final stockDisplay = item['currentStock'] != null
        ? '${item['currentStock']}'
        : '${widget.product.availableNetQty}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _InfoChip(label: 'Total Available Stock', value: stockDisplay),
            _InfoChip(label: priceLabel, value: mrpDisplay),
          ],
        ),
        const SizedBox(height: 16),
        if (variants.isNotEmpty) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Available Variants (Size / Color)',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              TextButton.icon(
                onPressed: () {
                  VariantPickerSheet.show(
                    context: context,
                    product: widget.product,
                    variants: variants,
                    onSelectVariant: (v, qty) {
                      widget.onAddToCart(null, variantId: v.id, variantLabel: v.displayTitle, packs: qty);
                    },
                  );
                },
                icon: const Icon(Icons.tune, size: 16),
                label: const Text('Matrix View'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: AppTheme.border),
              borderRadius: BorderRadius.circular(10),
            ),
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: variants.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (ctx, i) {
                final v = variants[i];
                final inStock = v.currentStock > 0;
                return Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppTheme.primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          v.size.isNotEmpty ? v.size : 'STD',
                          style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.primary),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(v.displayTitle, style: const TextStyle(fontWeight: FontWeight.bold)),
                            Text('₹ ${v.sellingPrice > 0 ? v.sellingPrice.toStringAsFixed(2) : v.mrp.toStringAsFixed(2)} | SKU: ${v.sku.isNotEmpty ? v.sku : '-'}',
                                style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                          ],
                        ),
                      ),
                      Text('Qty: ${v.currentStock}',
                          style: TextStyle(fontWeight: FontWeight.w600, color: inStock ? AppTheme.primary : AppTheme.error)),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 58,
                        child: OutlinedButton(
                          onPressed: inStock
                              ? () => widget.onAddToCart(null, variantId: v.id, variantLabel: v.displayTitle)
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
        ] else ...[
          Text(isPharmacy ? 'Available Batches' : 'Available Stock',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          const SizedBox(height: 8),
          if (batches.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.grey.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: const Row(
                children: [
                  Icon(Icons.info_outline, size: 16, color: AppTheme.textMuted),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text('No active batches or variants in inventory.',
                        style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                  ),
                ],
              ),
            )
          else
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: AppTheme.border),
                borderRadius: BorderRadius.circular(10),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: batches.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (ctx, i) {
                  final b = batches[i];
                  final bStock = int.tryParse('${b['stock']}') ?? 0;
                  return Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(b['batchNo'] ?? '-',
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                  overflow: TextOverflow.ellipsis),
                              if (isPharmacy)
                                Text('Exp: ${_formatExpiry(b['expiry'])}',
                                    style: const TextStyle(
                                        fontSize: 12, color: AppTheme.textMuted)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('Qty: $bStock',
                                style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: bStock > 0
                                        ? AppTheme.primary
                                        : AppTheme.error)),
                            if (b['rack'] != null &&
                                b['rack'].toString().isNotEmpty)
                              Text('Rack: ${b['rack']}',
                                  style: const TextStyle(
                                      fontSize: 12, color: AppTheme.textMuted)),
                          ],
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 58,
                          child: OutlinedButton(
                            onPressed: bStock > 0
                                ? () => widget.onAddToCart(b['batchNo']?.toString())
                                : null,
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 8),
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
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        children: [
          Text(label,
              style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
          const SizedBox(height: 4),
          Text(value,
              style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.primary)),
        ],
      ),
    );
  }
}
