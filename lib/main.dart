// lib/main.dart
// CredaERP — Mobile Scanner Companion App
// Offline-first, LAN WebSocket, barcode scanner for the CredaERP POS terminal.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'dart:async';
import 'models/ws_message.dart';
import 'app_theme.dart';
import 'providers/connection_provider.dart';
import 'providers/cart_provider.dart';
import 'providers/scanner_provider.dart';
import 'services/database_service.dart';
import 'services/websocket_service.dart';
import 'screens/scanner_screen.dart';
import 'screens/cart_screen.dart';
import 'screens/catalog_screen.dart';
import 'screens/connection_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/business_chat_screen.dart';
import 'screens/procurement_screen.dart';
import 'providers/advance_order_provider.dart';
import 'providers/procurement_provider.dart';
import 'providers/update_provider.dart';
import 'widgets/update_dialogs.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Warm up the SQLite database on startup
  await DatabaseService().db;
  runApp(const CredaERPScannerApp());
}

class CredaERPScannerApp extends StatelessWidget {
  const CredaERPScannerApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Create shared service instances
    final wsService = WebSocketService();
    final dbService = DatabaseService();

    return MultiProvider(
      providers: [
        // Core services
        ChangeNotifierProvider<WebSocketService>.value(value: wsService),
        // Connection / pairing layer
        ChangeNotifierProvider(
          create: (_) => ConnectionProvider(
            wsService: wsService,
            dbService: dbService,
          ),
        ),
        // Cart mirroring
        ChangeNotifierProvider(
          create: (_) => CartProvider(wsService: wsService),
        ),
        // Scan result handling
        ChangeNotifierProvider(
          create: (_) => ScannerProvider(ws: wsService),
        ),
        // Advance order builder
        ChangeNotifierProvider(
          create: (_) => AdvanceOrderProvider(),
        ),
        ChangeNotifierProvider(
          create: (_) => ProcurementProvider(ws: wsService),
        ),
        // In-App OTA Updater
        ChangeNotifierProvider(
          create: (_) => UpdateProvider(),
        ),
      ],
      child: MaterialApp(
        title: 'CredaERP Scanner',
        theme: AppTheme.light,
        debugShowCheckedModeBanner: false,
        home: const SplashScreen(nextScreen: _AppShell()),
      ),
    );
  }
}

class _AppShell extends StatefulWidget {
  const _AppShell();

  @override
  State<_AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<_AppShell> {
  int _currentIndex = 0;
  StreamSubscription? _wsSub;

  // Try to reconnect using saved credentials on first launch
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final connProvider = context.read<ConnectionProvider>();
      connProvider.reconnectSaved();

      _wsSub = connProvider.wsService.messageStream.listen((msg) {
        if (msg.type == WsMessageType.regulatoryWarning) {
          _showRegulatoryWarning(msg.payload);
        }
      });

      // Check for app updates in the background on startup
      final updateProvider = context.read<UpdateProvider>();
      updateProvider.addListener(_onUpdateStateChanged);
      updateProvider.checkForUpdates();
    });
  }

  void _onUpdateStateChanged() {
    if (!mounted) return;
    final update = context.read<UpdateProvider>();
    if (update.status == UpdateStatus.available && !update.dismissedPrompt) {
      UpdatePromptSheet.show(context);
    }
  }

  void _showRegulatoryWarning(Map<String, dynamic> payload) {
    final title = payload['title'] as String? ?? 'Regulatory Warning';
    final msg = payload['message'] as String? ?? '';
    final itemName = payload['itemName'] as String? ?? '';
    final requiresDoctor = payload['requiresDoctor'] == true;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(title,
            style: TextStyle(
                color: requiresDoctor ? AppTheme.error : AppTheme.warning)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(itemName,
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 12),
            Text(msg),
          ],
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor:
                    requiresDoctor ? AppTheme.error : AppTheme.warning),
            onPressed: () {
              Navigator.pop(ctx);
              context.read<ConnectionProvider>().wsService.sendDismissWarning();
            },
            child: const Text('Acknowledge & Continue'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    try {
      context.read<UpdateProvider>().removeListener(_onUpdateStateChanged);
    } catch (_) {}
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cartProvider = context.watch<CartProvider>();
    final connProvider = context.watch<ConnectionProvider>();
    final assistantEnabled = connProvider.isConnected && connProvider.businessAssistantEnabled;
    // Assistant is a global utility action, not a primary workflow tab. Keep
    // it in the app-bar layer so the bottom navigation remains focused on
    // Dashboard, Catalog, Scanner, Cart, and Connect.
    final navTabs = <int>[0, 1, 2, 6, 4, 5];
    final displayedIndex = !assistantEnabled && _currentIndex == 3 ? 0 : _currentIndex;
    final selectedNavIndex = navTabs.indexOf(displayedIndex);

    return Scaffold(
      body: Stack(
        children: [
          IndexedStack(
            index: displayedIndex,
            children: [
              DashboardScreen(
                onNavigateTab: (idx) => setState(() => _currentIndex = idx),
              ),
              CatalogScreen(
                onNavigateTab: (idx) => setState(() => _currentIndex = idx),
              ),
              ScannerScreen(isActive: displayedIndex == 2),
              const BusinessChatScreen(),
              CartScreen(
                onNavigateTab: (idx) => setState(() => _currentIndex = idx),
              ),
              const ConnectionScreen(),
              const ProcurementScreen(),
            ],
          ),
          if (assistantEnabled && displayedIndex == 0)
            Positioned(
              right: 16,
              bottom: 64,
              child: FloatingActionButton.small(
                heroTag: 'mobile-assistant-fab',
                tooltip: 'Open Business Assistant',
                backgroundColor: AppTheme.primaryDark,
                foregroundColor: Colors.white,
                elevation: 6,
                shape: const CircleBorder(),
                onPressed: () => setState(() => _currentIndex = 3),
                child: const Icon(Icons.chat_bubble_rounded, size: 21),
              ),
            ),
          // ── Global Floating In-App Update Overlays ──
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                UpdateProgressPill(),
                UpdateReadyBanner(),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        type: BottomNavigationBarType.fixed,
        currentIndex: selectedNavIndex >= 0 ? selectedNavIndex : 0,
        onTap: (i) => setState(() => _currentIndex = navTabs[i]),
        items: [
          const BottomNavigationBarItem(
            icon: Icon(Icons.dashboard_outlined),
            label: 'Dashboard',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.inventory_2_outlined),
            label: 'Catalog',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.qr_code_scanner),
            label: 'Scanner',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.inventory_2_outlined),
            label: 'Procure',
          ),
          BottomNavigationBarItem(
            icon: Badge(
              isLabelVisible: cartProvider.itemCount > 0,
              label: Text('${cartProvider.itemCount}'),
              child: const Icon(Icons.shopping_cart_outlined),
            ),
            label: 'Cart',
          ),
          BottomNavigationBarItem(
            icon: Badge(
              isLabelVisible: !connProvider.isConnected,
              backgroundColor: Theme.of(context).colorScheme.error,
              child: const Icon(Icons.wifi),
            ),
            label: 'Connect',
          ),
        ],
      ),
    );
  }
}
