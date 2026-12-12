// lib/screens/connection_screen.dart
// LAN connection setup screen with auto-discover, manual entry, and QR scan.

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import '../app_theme.dart';
import '../providers/connection_provider.dart';
import '../providers/update_provider.dart';
import '../services/discovery_service.dart';
import '../widgets/update_dialogs.dart';
import 'qr_pair_screen.dart';

class ConnectionScreen extends StatefulWidget {
  const ConnectionScreen({super.key});

  @override
  State<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends State<ConnectionScreen> {
  final _ipCtrl = TextEditingController();
  final _portCtrl = TextEditingController(text: '9090');
  final _pinCtrl = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  final DiscoveryService _discovery = DiscoveryService();
  StreamSubscription<DiscoveredServer>? _discoverySub;
  bool _isDiscovering = false;
  // ignore: unused_field
  String? _discoveredIp;
  String? _statusMsg;
  bool _secure = false;
  String _preferredWhatsApp = 'auto';

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _ipCtrl.text = prefs.getString('scanner_host') ?? '';
      _portCtrl.text = (prefs.getInt('scanner_port') ?? 9090).toString();
      _pinCtrl.text = prefs.getString('scanner_pin') ?? '';
      _secure = prefs.getBool('scanner_secure') ?? false;
      _preferredWhatsApp = prefs.getString('preferred_whatsapp_pkg') ?? 'auto';
    });
  }

  Future<void> _scanQr() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const QrPairScreen()),
    );
    if (result != null && result is Map<String, String>) {
      setState(() {
        _ipCtrl.text = result['ip'] ?? '';
        _portCtrl.text = result['port'] ?? '9090';
        _pinCtrl.text = result['pin'] ?? '';
        _secure = result['secure'] == 'true';
      });
      _connect();
    }
  }

  // ── Auto-Discovery ────────────────────────────────────────────────────────

  Future<void> _startDiscovery() async {
    setState(() {
      _isDiscovering = true;
      _statusMsg = '🔍 Scanning LAN for CredaERP desktop…';
      _discoveredIp = null;
    });

    await _discovery.startListening();
    _discoverySub = _discovery.serverStream.listen((server) async {
      await _discovery.stopListening();
      await _discoverySub?.cancel();

      if (!mounted) return;
      setState(() {
        _isDiscovering = false;
        _discoveredIp = server.ip;
        _ipCtrl.text = server.ip;
        _portCtrl.text = server.port.toString();
        _secure = false;
        if (server.pin != null) {
          _pinCtrl.text = server.pin!;
        } else {
          _pinCtrl.clear();
        }
        _statusMsg = server.pin == null
            ? '✅ Desktop found. Scan its pairing QR code or enter the PIN.'
            : '✅ Desktop found at ${server.ip}';
      });

      // Legacy discovery payloads may include the PIN; secure payloads do not.
      if (server.pin != null) _connect();
    });

    // Timeout after 15 seconds
    Future.delayed(const Duration(seconds: 15), () {
      if (_isDiscovering && mounted) {
        _discovery.stopListening();
        _discoverySub?.cancel();
        setState(() {
          _isDiscovering = false;
          _statusMsg =
              '⏱️ Desktop not found. Try manual entry or ensure same Wi-Fi.';
        });
      }
    });
  }

  void _stopDiscovery() {
    _discovery.stopListening();
    _discoverySub?.cancel();
    setState(() {
      _isDiscovering = false;
      _statusMsg = null;
    });
  }

  // ── Connection ────────────────────────────────────────────────────────────

  Future<void> _connect() async {
    final host = _ipCtrl.text.trim();
    final pin = _pinCtrl.text.trim();
    if (host.isEmpty || pin.isEmpty) return;

    final provider = context.read<ConnectionProvider>();
    final prefs = await SharedPreferences.getInstance();
    final deviceId = prefs.getString('scanner_device_id') ?? 'flutter-device';

    await provider.connect(
      host: host,
      port: int.tryParse(_portCtrl.text.trim()) ?? 9090,
      pin: pin,
      deviceId: deviceId,
      secure: _secure,
    );
  }

  @override
  void dispose() {
    _discovery.dispose();
    _discoverySub?.cancel();
    _ipCtrl.dispose();
    _portCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connProvider = context.watch<ConnectionProvider>();
    final isConnected = connProvider.isConnected;
    final isConnecting = connProvider.isConnecting;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.asset(
                'assets/creda_logo.jpg',
                height: 32,
                width: 32,
                fit: BoxFit.contain,
              ),
            ),
            const SizedBox(width: 10),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('CredaERP Scanner',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                Text('Connect to Desktop POS',
                    style:
                        TextStyle(fontSize: 11, fontWeight: FontWeight.normal)),
              ],
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ConnectionStatusPill(
              isConnected: isConnected,
              isConnecting: isConnecting,
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Connected banner
              if (isConnected) ...[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppTheme.success.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border:
                        Border.all(color: AppTheme.success.withValues(alpha: 0.4)),
                  ),
                  child: Column(
                    children: [
                      const Text('✅', style: TextStyle(fontSize: 32)),
                      const SizedBox(height: 8),
                      const Text('Connected to CredaERP POS',
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: AppTheme.success)),
                      Text('${_ipCtrl.text}:${_portCtrl.text}',
                          style: const TextStyle(color: AppTheme.textMuted)),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: connProvider.disconnect,
                  icon: const Icon(Icons.link_off),
                  label: const Text('Disconnect'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.error,
                  ),
                ),
                const SizedBox(height: 24),
              ],

              // Auto-discover section
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('🔍 Auto Discover',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15)),
                      const SizedBox(height: 6),
                      const Text(
                        'Finds the CredaERP desktop automatically on your Wi-Fi network.',
                        style:
                            TextStyle(color: AppTheme.textMuted, fontSize: 13),
                      ),
                      const SizedBox(height: 12),
                      if (_statusMsg != null) ...[
                        Text(_statusMsg!, style: const TextStyle(fontSize: 13)),
                        const SizedBox(height: 10),
                      ],
                      SizedBox(
                        width: double.infinity,
                        child: _isDiscovering
                            ? ElevatedButton.icon(
                                onPressed: _stopDiscovery,
                                icon: const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white),
                                ),
                                label: const Text('Stop Searching'),
                                style: ElevatedButton.styleFrom(
                                    backgroundColor: AppTheme.warning),
                              )
                            : ElevatedButton.icon(
                                onPressed: _startDiscovery,
                                icon: const Icon(Icons.wifi_find),
                                label: const Text('Auto Discover Desktop'),
                              ),
                      ),
                    ],
                  ),
                ),
              ),

              // QR Code Section
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const Icon(Icons.qr_code_scanner,
                          size: 48, color: AppTheme.primary),
                      const SizedBox(height: 12),
                      const Text('Fast Pairing',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16)),
                      const SizedBox(height: 4),
                      const Text(
                          'Scan the QR code shown on your desktop POS to connect instantly.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: AppTheme.textMuted, fontSize: 13)),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _scanQr,
                          icon: const Icon(Icons.camera_alt),
                          label: const Text('Scan QR Code'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Card(
                child: SwitchListTile(
                  value: _secure,
                  onChanged: (value) => setState(() => _secure = value),
                  title: const Text('Use secure TLS connection'),
                  subtitle: const Text(
                      'Enable only when the desktop pairing QR code is configured for WSS.'),
                  secondary: const Icon(Icons.lock_outline),
                ),
              ),
              if (connProvider.lastError != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: AppTheme.error.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline,
                          color: AppTheme.error, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          connProvider.lastError!,
                          style: const TextStyle(
                              color: AppTheme.error, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 16),
              // WhatsApp Bill Sharing Preference Section
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.share, color: Color(0xFF25D366)),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text('WhatsApp Bill Sharing',
                                style: TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 15)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Choose which WhatsApp app should be targeted when sharing invoice PDFs with customers:',
                        style: TextStyle(
                            color: AppTheme.textMuted, fontSize: 13),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: _preferredWhatsApp,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Preferred App for Billing',
                          prefixIcon: Icon(Icons.send_to_mobile),
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 12, vertical: 12),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'auto',
                            child: Text(
                              'Auto-Detect (Smart)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'com.whatsapp.w4b',
                            child: Text(
                              'WhatsApp Business (Store)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'com.whatsapp',
                            child: Text(
                              'Regular WhatsApp',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                        onChanged: (val) async {
                          if (val != null) {
                            setState(() => _preferredWhatsApp = val);
                            final prefs =
                                await SharedPreferences.getInstance();
                            await prefs.setString(
                                'preferred_whatsapp_pkg', val);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 20),
              // Instructions
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(10),
                  border:
                      Border.all(color: AppTheme.primaryLight.withValues(alpha: 0.3)),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('💡 How to connect:',
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primary)),
                    SizedBox(height: 6),
                    Text(
                      '1. Open CredaERP on the desktop computer\n'
                      '2. Tap the 📱 scanner icon in the POS billing header\n'
                      '3. Tap "Scan QR Code" above and scan the QR code\n'
                      '4. Both devices must be on the same Wi-Fi network',
                      style: TextStyle(fontSize: 13, color: AppTheme.textMuted),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),
              // ── App Version & In-App OTA Update ──
              Consumer<UpdateProvider>(
                builder: (context, update, _) {
                  final isChecking = update.status == UpdateStatus.checking;
                  final hasUpdate = update.status == UpdateStatus.available;

                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: hasUpdate ? const Color(0xFF86EFAC) : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: hasUpdate
                                ? const Color(0xFFDCFCE7)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            hasUpdate ? Icons.system_update_rounded : Icons.info_outline_rounded,
                            color: hasUpdate ? const Color(0xFF15803D) : AppTheme.textMuted,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      'CredaERP Mobile v${update.currentVersion}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                        color: AppTheme.textMain,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                      maxLines: 1,
                                    ),
                                  ),
                                  if (hasUpdate) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFDCFCE7),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text(
                                        'New',
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF15803D),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                hasUpdate
                                    ? 'v${update.latestRelease?.versionName} is ready'
                                    : 'GitHub OTA Self-Updater',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: hasUpdate ? const Color(0xFF15803D) : AppTheme.textMuted,
                                ),
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: isChecking
                              ? null
                              : () async {
                                  HapticFeedback.lightImpact();
                                  if (hasUpdate) {
                                    UpdatePromptSheet.show(context);
                                  } else {
                                    ScaffoldMessenger.of(context).hideCurrentSnackBar();
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Checking GitHub for updates...'),
                                        duration: Duration(seconds: 1),
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                    await update.checkForUpdates(userInitiated: true);
                                    if (!context.mounted) return;
                                    if (update.status == UpdateStatus.available) {
                                      UpdatePromptSheet.show(context);
                                    } else if (update.status == UpdateStatus.upToDate) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text('CredaERP is up to date (v${update.currentVersion})'),
                                          behavior: SnackBarBehavior.floating,
                                        ),
                                      );
                                    } else if (update.status == UpdateStatus.error) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text('Update check: ${update.errorMessage ?? "Could not connect to GitHub"}'),
                                          behavior: SnackBarBehavior.floating,
                                        ),
                                      );
                                    }
                                  }
                                },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: hasUpdate ? const Color(0xFF15803D) : AppTheme.primary,
                            side: BorderSide(
                              color: hasUpdate ? const Color(0xFF15803D) : AppTheme.primary,
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            minimumSize: const Size(0, 32),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          child: isChecking
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : Text(
                                  hasUpdate ? 'Update' : 'Check',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                ),
                        ),
                      ],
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
