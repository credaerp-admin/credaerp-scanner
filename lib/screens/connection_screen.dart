// lib/screens/connection_screen.dart
// LAN connection setup screen with auto-discover, manual entry, and QR scan.

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../app_theme.dart';
import '../providers/connection_provider.dart';
import '../services/discovery_service.dart';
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

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    final prefs = await SharedPreferences.getInstance();
    _ipCtrl.text = prefs.getString('scanner_host') ?? '';
    _portCtrl.text = (prefs.getInt('scanner_port') ?? 9090).toString();
    _pinCtrl.text = prefs.getString('scanner_pin') ?? '';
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
        _pinCtrl.text = server.pin;
        _statusMsg = '✅ Desktop found at ${server.ip}';
      });

      // Auto-connect
      _connect();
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
    if (!_formKey.currentState!.validate()) return;
    final provider = context.read<ConnectionProvider>();
    final prefs = await SharedPreferences.getInstance();
    final deviceId = prefs.getString('scanner_device_id') ?? 'flutter-device';

    await provider.connect(
      host: _ipCtrl.text.trim(),
      port: int.tryParse(_portCtrl.text.trim()) ?? 9090,
      pin: _pinCtrl.text.trim(),
      deviceId: deviceId,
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
              const SizedBox(height: 16),

              const Row(children: [
                Expanded(child: Divider()),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: Text('OR enter manually',
                      style:
                          TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                ),
                Expanded(child: Divider()),
              ]),
              const SizedBox(height: 16),

              // Manual entry form
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('🖥️ Manual Connection',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15)),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _ipCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Desktop IP Address',
                          hintText: '192.168.1.100',
                          prefixIcon: Icon(Icons.computer),
                        ),
                        keyboardType: TextInputType.number,
                        validator: (v) => (v == null || v.isEmpty)
                            ? 'Enter IP address'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _portCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Port',
                          hintText: '9090',
                          prefixIcon: Icon(Icons.settings_ethernet),
                        ),
                        keyboardType: TextInputType.number,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _pinCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Pairing PIN (shown on desktop)',
                          hintText: '123456',
                          prefixIcon: Icon(Icons.pin),
                        ),
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        validator: (v) => (v == null || v.length < 6)
                            ? 'Enter 6-digit PIN'
                            : null,
                      ),
                      if (connProvider.lastError != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          '⚠️ ${connProvider.lastError}',
                          style: const TextStyle(
                              color: AppTheme.error, fontSize: 13),
                        ),
                      ],
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: isConnecting ? null : _connect,
                          icon: isConnecting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.link),
                          label: Text(isConnecting ? 'Connecting…' : 'Connect'),
                        ),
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
                      '3. Note the PIN and IP shown in the pairing dialog\n'
                      '4. Both devices must be on the same Wi-Fi network',
                      style: TextStyle(fontSize: 13, color: AppTheme.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
