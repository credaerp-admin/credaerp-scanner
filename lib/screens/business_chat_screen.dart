import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app_theme.dart';
import '../models/ws_message.dart';
import '../providers/connection_provider.dart';

class BusinessChatScreen extends StatefulWidget {
  const BusinessChatScreen({super.key});

  @override
  State<BusinessChatScreen> createState() => _BusinessChatScreenState();
}

class _ChatLine {
  final String text;
  final bool mine;
  final bool error;
  const _ChatLine(this.text, {this.mine = false, this.error = false});
}

class _BusinessChatScreenState extends State<BusinessChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _lines = <_ChatLine>[];
  StreamSubscription? _messages;
  bool _waiting = false;

  @override
  void initState() {
    super.initState();
    final conn = context.read<ConnectionProvider>();
    _lines.add(_ChatLine(_buildGreeting(conn)));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _messages = context.read<ConnectionProvider>().wsService.messageStream.listen(_onMessage);
    });
  }

  /// Greeting text — omits profit/supplier mentions for Cashier roles.
  String _buildGreeting(ConnectionProvider conn) {
    final isPharma = conn.isPharmacy;
    if (conn.canViewProfits) {
      return isPharma
          ? 'Namaste / Nomoshkar 👋\nAsk about sales, stock, medicine location, fast-moving items, reorder quantity, customers, vendors, profit, expiry, invoices, or GST. Type with English letters only.'
          : 'Namaste / Nomoshkar 👋\nAsk about sales, stock, rack location, fast-moving items, reorder quantity, customers, vendors, profit, invoices, or GST. Type with English letters only.';
    } else {
      return isPharma
          ? 'Namaste / Nomoshkar 👋\nAsk about medicine stock, location, generic substitutes, low stock items, today\'s sales, or customer details. Type with English letters only.'
          : 'Namaste / Nomoshkar 👋\nAsk about item stock, rack location, sizes/variants, low stock items, today\'s sales, or customer details. Type with English letters only.';
    }
  }

  void _onMessage(WsMessage message) {
    if (!mounted || message.type != WsMessageType.chatResult) return;
    setState(() {
      _waiting = false;
      _lines.add(_ChatLine(message.getString('text') ?? 'No answer received.', error: message.payload['error'] == true));
    });
    _toBottom();
  }

  void _ask([String? preset]) {
    final question = (preset ?? _input.text).trim();
    if (question.isEmpty || _waiting) return;
    final connection = context.read<ConnectionProvider>();
    setState(() {
      _lines.add(_ChatLine(question, mine: true));
      _input.clear();
      _waiting = true;
    });
    _toBottom();
    if (!connection.isConnected) {
      Future.delayed(const Duration(milliseconds: 180), () {
        if (!mounted) return;
        setState(() {
          _waiting = false;
          _lines.add(_ChatLine(_offlineAnswer(question, connection)));
        });
        _toBottom();
      });
      return;
    }
    connection.wsService.sendChatQuery(question, DateTime.now().microsecondsSinceEpoch.toString());
  }

  String _offlineAnswer(String question, ConnectionProvider conn) {
    final q = question.toLowerCase();
    final isPharma = conn.isPharmacy;
    if (q == 'hi' || q == 'hello' || q == 'hey' || q == 'namaste' || q == 'nomoshkar') {
      if (conn.canViewProfits) {
        return isPharma
            ? 'Hello. I can help with sales, stock, medicine location, fast-moving items, reorder quantity, customers, suppliers, expiry, invoices, GST, profit, and POS workflow. Connect to the desktop POS for live business figures.'
            : 'Hello. I can help with sales, stock, rack location, fast-moving items, reorder quantity, customers, suppliers, invoices, GST, profit, and POS workflow. Connect to the desktop POS for live business figures.';
      } else {
        return isPharma
            ? 'Hello. I can help with medicine stock, location, generic substitutes, low stock items, and sales totals. Connect to the desktop POS for live figures.'
            : 'Hello. I can help with item stock, rack location, sizes/variants, low stock items, and sales totals. Connect to the desktop POS for live figures.';
      }
    }
    if (q.contains('help') || q.contains('kya kar') || q.contains('ki korte')) {
      return 'Offline help: connect to the POS to ask live sales, stock, invoice, and customer questions. I can still explain the POS workflow when disconnected.';
    }
    return 'The POS is currently disconnected. I can answer workflow questions offline, but live business figures require a paired connection to the desktop POS.';
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
    });
  }

  @override
  void dispose() { _messages?.cancel(); _input.dispose(); _scroll.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final connection = context.watch<ConnectionProvider>();
    final isPharma = connection.isPharmacy;

    // Prompt chips are role-aware — Cashiers only see operational queries.
    final chips = connection.canViewProfits
        ? (isPharma
            ? [
                'Aaj ka sale koto?',
                'Ei masher profit?',
                'Low stock kaun sa hai?',
                'Which medicine is moving fast?',
                'What medicine should I order?',
                'Where is Januvia?',
                'Ei masher bikri koto?',
              ]
            : [
                'Aaj ka sale koto?',
                'Ei masher profit?',
                'Low stock kaun sa hai?',
                'Which item is moving fast?',
                'What items should I reorder?',
                'Ei masher bikri koto?',
              ])
        : (isPharma
            ? [
                'Aaj ka sale koto?',
                'Low stock kaun sa hai?',
                'Paracetamol stock koto?',
                'Substitute of Dolo 650?',
                'Where is Januvia?',
                'Cash UPI Card today?',
              ]
            : [
                'Aaj ka sale koto?',
                'Low stock kaun sa hai?',
                'Which item is moving fast?',
                'Cash UPI Card today?',
              ]);

    return Scaffold(
      appBar: AppBar(title: const Text('Business Assistant'), actions: [
        Padding(padding: const EdgeInsets.only(right: 12), child: ConnectionStatusPill(isConnected: connection.isConnected, isConnecting: connection.isConnecting)),
      ]),
      body: Column(children: [
        SizedBox(height: 54, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8), children: chips.map((c) => _chip(c)).toList())),
        Expanded(child: ListView.builder(controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), itemCount: _lines.length + (_waiting ? 1 : 0), itemBuilder: (_, i) {
          if (_waiting && i == _lines.length) return const Align(alignment: Alignment.centerLeft, child: Padding(padding: EdgeInsets.all(12), child: Text('Reading POS data…')));
          final line = _lines[i];
          return Align(alignment: line.mine ? Alignment.centerRight : Alignment.centerLeft, child: Container(margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(14), constraints: const BoxConstraints(maxWidth: 360), decoration: BoxDecoration(color: line.mine ? AppTheme.primaryDark : (line.error ? const Color(0xfffff1f2) : Colors.white), borderRadius: BorderRadius.circular(16), border: Border.all(color: line.mine ? AppTheme.primaryDark : AppTheme.border)), child: Text(line.text, style: TextStyle(color: line.mine ? Colors.white : AppTheme.textMain, height: 1.35))));
        })),
        SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 12), child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: TextField(controller: _input, minLines: 1, maxLines: 1, textInputAction: TextInputAction.send, onSubmitted: (_) => _ask(), decoration: const InputDecoration(hintText: 'Ask a business question and press Enter'))), const SizedBox(width: 8), IconButton.filled(onPressed: _waiting ? null : _ask, icon: const Icon(Icons.arrow_upward))]))),
      ]),
    );
  }

  Widget _chip(String text) => Padding(padding: const EdgeInsets.only(right: 8), child: ActionChip(label: Text(text), onPressed: () => _ask(text)));
}
