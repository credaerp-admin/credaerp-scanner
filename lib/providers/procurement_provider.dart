import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../models/ws_message.dart';
import '../services/websocket_service.dart';

class ProcurementProvider extends ChangeNotifier {
  final WebSocketService _ws;
  StreamSubscription<WsMessage>? _subscription;
  bool _uploading = false;
  bool _committing = false;
  String? _error;
  String? _draftId;
  Map<String, dynamic>? _invoice;
  final List<Map<String, String>> _uploadQueue = [];
  bool _queueLoaded = false;

  ProcurementProvider({required WebSocketService ws}) : _ws = ws {
    _subscription = ws.messageStream.listen(_onMessage);
    _ws.addListener(_onConnectionChanged);
    _restoreQueue();
  }

  bool get uploading => _uploading;
  bool get committing => _committing;
  String? get error => _error;
  String? get draftId => _draftId;
  Map<String, dynamic>? get invoice => _invoice;
  List<Map<String, dynamic>> get lines => ((_invoice?['items'] as List?) ?? const [])
      .whereType<Map<String, dynamic>>().toList(growable: false);
  List<Map<String, dynamic>> _vendors = const [];
  List<Map<String, dynamic>> get vendors => _vendors;

  void upload(String fileName, Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > 12 * 1024 * 1024) {
      _error = 'Invoice must be between 1 byte and 12 MB.';
      notifyListeners();
      return;
    }
    _error = null;
    _uploading = true;
    final requestId = DateTime.now().microsecondsSinceEpoch.toString();
    _enqueue(requestId, fileName, bytes).then((_) {
      if (_ws.isConnected) {
        _sendNextQueuedUpload();
      } else {
        _uploading = false;
        _error = 'Invoice saved offline and will upload when the POS reconnects.';
        notifyListeners();
      }
    }).catchError((Object error) {
      _uploading = false;
      _error = 'Could not save invoice for retry: $error';
      notifyListeners();
    });
  }

  void updateLine(int index, Map<String, dynamic> line) {
    final id = _draftId;
    if (id == null) return;
    _ws.updateProcurementLine(draftId: id, lineIndex: index, line: line);
  }

  void updateInvoiceNumber(String invoiceNumber) {
    final id = _draftId;
    final value = invoiceNumber.trim();
    if (id == null || value.isEmpty) return;
    _ws.updateProcurementHeader(draftId: id, invoiceNumber: value);
  }

  void createItem(int index) {
    final id = _draftId;
    if (id != null) _ws.createProcurementItem(draftId: id, lineIndex: index);
  }

  void cancelDraft() {
    final id = _draftId;
    if (id != null) _ws.cancelProcurement(id);
    _draftId = null;
    _invoice = null;
    notifyListeners();
  }

  void commitDraft() {
    final id = _draftId;
    if (id == null) return;
    _committing = true;
    _error = null;
    notifyListeners();
    _ws.commitProcurement(id);
  }

  void searchVendors(String query) {
    if (query.trim().length >= 2) _ws.searchProcurementVendors(DateTime.now().microsecondsSinceEpoch.toString(), query.trim());
  }

  void selectVendor(Map<String, dynamic> vendor) {
    final id = _draftId;
    final vendorId = (vendor['id'] as num?)?.toInt();
    if (id == null || vendorId == null) return;
    _ws.setProcurementVendor(id, vendorId);
    if (_invoice != null) {
      _invoice!['matchedVendorId'] = vendorId;
      _invoice!['matchedVendorName'] = vendor['name'];
    }
    _vendors = const [];
    notifyListeners();
  }

  void _onMessage(WsMessage msg) {
    switch (msg.type) {
      case WsMessageType.procurementScanStarted:
        _uploading = true;
        notifyListeners();
      case WsMessageType.procurementDraftReady:
        _uploading = false;
        _error = null;
        _draftId = msg.getString('draftId');
        final raw = msg.payload['invoice'];
        _invoice = raw is Map ? Map<String, dynamic>.from(raw) : null;
        _removeQueuedUpload(msg.getString('requestId'));
        notifyListeners();
      case WsMessageType.procurementDraftUpdated:
        final updatedInvoiceNumber = msg.getString('invoiceNumber');
        if (updatedInvoiceNumber != null && _invoice != null) {
          _invoice!['invoiceNumber'] = updatedInvoiceNumber;
        }
        final index = (msg.payload['lineIndex'] as num?)?.toInt();
        final line = msg.payload['line'];
        if (index != null && line is Map && _invoice != null) {
          final items = List<dynamic>.from((_invoice!['items'] as List?) ?? const []);
          if (index >= 0 && index < items.length) items[index] = Map<String, dynamic>.from(line);
          _invoice!['items'] = items;
        }
        notifyListeners();
      case WsMessageType.procurementItemCreated:
        final index = (msg.payload['lineIndex'] as num?)?.toInt();
        if (index != null && _invoice != null) {
          final items = List<dynamic>.from((_invoice!['items'] as List?) ?? const []);
          if (index >= 0 && index < items.length && items[index] is Map) {
            final line = Map<String, dynamic>.from(items[index]);
            line['matchedItemId'] = msg.payload['itemId'];
            line['matchedItemName'] = msg.payload['itemName'];
            line['status'] = 'MATCHED';
            items[index] = line;
            _invoice!['items'] = items;
          }
        }
        notifyListeners();
      case WsMessageType.procurementCommitted:
        _committing = false;
        _error = null;
        _draftId = null;
        _invoice = null;
        notifyListeners();
        _sendNextQueuedUpload();
      case WsMessageType.procurementVendorResults:
        _vendors = (msg.payload['vendors'] as List? ?? const []).whereType<Map>().map((v) => Map<String, dynamic>.from(v)).toList();
        notifyListeners();
      case WsMessageType.error:
        _uploading = false;
        _committing = false;
        _error = msg.getString('message') ?? 'Procurement request failed.';
        _removeQueuedUpload(msg.getString('requestId'));
        notifyListeners();
      case WsMessageType.procurementCancelled:
        _draftId = null;
        _invoice = null;
        notifyListeners();
        _sendNextQueuedUpload();
      default:
        break;
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _ws.removeListener(_onConnectionChanged);
    super.dispose();
  }

  void _onConnectionChanged() {
    if (_ws.isConnected) _sendNextQueuedUpload();
  }

  Future<Directory> _queueDirectory() async {
    final root = await getApplicationSupportDirectory();
    final directory = Directory('${root.path}/procurement_upload_queue');
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  Future<File> _queueManifest() async {
    final directory = await _queueDirectory();
    return File('${directory.path}/manifest.json');
  }

  Future<void> _restoreQueue() async {
    try {
      final manifest = await _queueManifest();
      if (await manifest.exists()) {
        final raw = jsonDecode(await manifest.readAsString());
        if (raw is List) {
          _uploadQueue
            ..clear()
            ..addAll(raw.whereType<Map>().map((entry) => Map<String, String>.from(entry)));
        }
      }
    } catch (_) {
      _uploadQueue.clear();
    } finally {
      _queueLoaded = true;
      _sendNextQueuedUpload();
    }
  }

  Future<void> _enqueue(String requestId, String fileName, Uint8List bytes) async {
    while (!_queueLoaded) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final directory = await _queueDirectory();
    final path = '${directory.path}/$requestId.bin';
    await File(path).writeAsBytes(bytes, flush: true);
    _uploadQueue.add({'requestId': requestId, 'fileName': fileName, 'path': path});
    await _persistQueue();
  }

  Future<void> _persistQueue() async {
    final manifest = await _queueManifest();
    await manifest.writeAsString(jsonEncode(_uploadQueue), flush: true);
  }

  Future<void> _sendNextQueuedUpload() async {
    if (!_queueLoaded || !_ws.isConnected || _uploading || _draftId != null || _invoice != null || _uploadQueue.isEmpty) return;
    final entry = _uploadQueue.first;
    try {
      final file = File(entry['path']!);
      if (!await file.exists()) {
        _uploadQueue.removeAt(0);
        await _persistQueue();
        _sendNextQueuedUpload();
        return;
      }
      _uploading = true;
      _error = null;
      notifyListeners();
      _ws.sendProcurementUpload(
        requestId: entry['requestId']!,
        fileName: entry['fileName']!,
        bytes: await file.readAsBytes(),
      );
    } catch (error) {
      _uploading = false;
      _error = 'Queued invoice could not be read: $error';
      notifyListeners();
    }
  }

  void _removeQueuedUpload(String? requestId) {
    if (requestId == null || requestId.isEmpty) return;
    final index = _uploadQueue.indexWhere((entry) => entry['requestId'] == requestId);
    if (index < 0) return;
    final path = _uploadQueue[index]['path'];
    _uploadQueue.removeAt(index);
    if (path != null) File(path).delete().catchError((_) => File(path));
    _persistQueue();
    _sendNextQueuedUpload();
  }
}
