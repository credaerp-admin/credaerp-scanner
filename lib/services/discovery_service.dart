// lib/services/discovery_service.dart
// UDP broadcast listener for auto-discovering the CredaERP desktop on the LAN.
// The desktop broadcasts the legacy-compatible discovery payload every 5 seconds.
// This service listens and also sends a DISCOVER probe for immediate response.

import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart';

class DiscoveredServer {
  final String ip;
  final int port;
  final String? pin;

  const DiscoveredServer({
    required this.ip,
    required this.port,
    this.pin,
  });

  @override
  String toString() => 'DiscoveredServer($ip:$port)';
}

class DiscoveryService {
  static const int _udpPort = 9091;
  static const String _prefix = 'AROGYA_POS_DISCOVERY:';

  RawDatagramSocket? _socket;
  StreamSubscription? _subscription;
  Timer? _probeTimer;

  final StreamController<DiscoveredServer> _serverController =
      StreamController<DiscoveredServer>.broadcast();

  Stream<DiscoveredServer> get serverStream => _serverController.stream;

  /// Starts listening for desktop broadcasts on UDP port 9091.
  /// Also sends a DISCOVER probe every 2 seconds to trigger immediate response.
  Future<void> startListening() async {
    await stopListening();

    try {
      _socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        _udpPort,
        reusePort: true,
      );
      _socket!.broadcastEnabled = true;

      debugPrint('[Discovery] Listening on UDP port $_udpPort');

      _subscription = _socket!.listen((event) {
        if (event == RawSocketEvent.read) {
          final datagram = _socket!.receive();
          if (datagram == null) return;

          final message = utf8.decode(datagram.data).trim();
          debugPrint('[Discovery] Received: $message');

          if (message.startsWith(_prefix)) {
            final parts = message.substring(_prefix.length).split(':');
            if (parts.length >= 2) {
              final server = DiscoveredServer(
                ip: parts[0],
                port: int.tryParse(parts[1]) ?? 9090,
                pin: parts.length >= 3 && parts[2].isNotEmpty ? parts[2] : null,
              );
              _serverController.add(server);
            }
          }
        }
      });

      // Send probes every 2 seconds to trigger immediate response
      _probeTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        _sendDiscoverProbe();
      });
      _sendDiscoverProbe(); // Immediate first probe

    } catch (e) {
      debugPrint('[Discovery] Failed to bind UDP socket: $e');
    }
  }

  Future<void> _sendDiscoverProbe() async {
    try {
      final data = utf8.encode('DISCOVER');
      // Broadcast to 255.255.255.255
      _socket?.send(
        data,
        InternetAddress('255.255.255.255'),
        _udpPort,
      );
    } catch (e) {
      debugPrint('[Discovery] Probe send error: $e');
    }
  }

  Future<void> stopListening() async {
    _probeTimer?.cancel();
    _probeTimer = null;
    await _subscription?.cancel();
    _subscription = null;
    _socket?.close();
    _socket = null;
    debugPrint('[Discovery] Stopped');
  }

  void dispose() {
    stopListening();
    _serverController.close();
  }
}
