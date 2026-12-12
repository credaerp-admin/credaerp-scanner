import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../app_theme.dart';
import '../providers/procurement_provider.dart';

class ProcurementScreen extends StatefulWidget {
  const ProcurementScreen({super.key});
  @override
  State<ProcurementScreen> createState() => _ProcurementScreenState();
}

class _ProcurementScreenState extends State<ProcurementScreen> {
  final TextEditingController _vendorController = TextEditingController();
  final TextEditingController _invoiceNumberController =
      TextEditingController();

  @override
  void dispose() {
    _vendorController.dispose();
    _invoiceNumberController.dispose();
    super.dispose();
  }

  Future<void> _pick(BuildContext context) async {
    final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp']);
    if (result == null || result.files.single.path == null) return;
    final file = File(result.files.single.path!);
    final bytes = await file.readAsBytes();
    if (context.mounted) {
      context
          .read<ProcurementProvider>()
          .upload(result.files.single.name, bytes);
    }
  }

  Future<void> _capture(BuildContext context) async {
    final photo = await ImagePicker()
        .pickImage(source: ImageSource.camera, imageQuality: 90);
    if (photo == null || !context.mounted) return;
    context
        .read<ProcurementProvider>()
        .upload(photo.name, await photo.readAsBytes());
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProcurementProvider>();
    final invoiceNumber = provider.invoice?['invoiceNumber']?.toString() ?? '';
    if (_invoiceNumberController.text != invoiceNumber) {
      _invoiceNumberController.text = invoiceNumber;
    }
    final lines = provider.lines;
    return Scaffold(
      appBar: AppBar(title: const Text('Smart Procurement')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(children: [
            Expanded(
                child: ElevatedButton.icon(
                    onPressed:
                        provider.uploading ? null : () => _capture(context),
                    icon: const Icon(Icons.camera_alt),
                    label: const Text('Capture invoice'))),
            const SizedBox(width: 8),
            Expanded(
                child: OutlinedButton.icon(
                    onPressed: provider.uploading ? null : () => _pick(context),
                    icon: const Icon(Icons.upload_file),
                    label: const Text('Choose file')))
          ]),
          if (provider.uploading)
            const Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: CircularProgressIndicator())),
          if (provider.error != null)
            Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(provider.error!,
                    style: const TextStyle(color: AppTheme.error))),
          if (provider.invoice != null) ...[
            const SizedBox(height: 16),
            Text(
                provider.invoice!['vendorName']?.toString() ?? 'Vendor pending',
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            TextField(
              controller: _invoiceNumberController,
              decoration: const InputDecoration(
                  labelText: 'Vendor invoice number',
                  hintText: 'Required before commit'),
              onSubmitted: provider.updateInvoiceNumber,
            ),
            const SizedBox(height: 12),
            Text(
                'Vendor: ${provider.invoice!['matchedVendorName'] ?? 'Select vendor before commit'}'),
            Row(children: [
              Expanded(
                  child: TextField(
                      controller: _vendorController,
                      decoration:
                          const InputDecoration(labelText: 'Search vendor'))),
              IconButton(
                  onPressed: () =>
                      provider.searchVendors(_vendorController.text),
                  icon: const Icon(Icons.search))
            ]),
            ...provider.vendors.map((vendor) => ListTile(
                title: Text(vendor['name']?.toString() ?? ''),
                subtitle: Text(vendor['gstNo']?.toString() ?? ''),
                onTap: () => provider.selectVendor(vendor))),
            const SizedBox(height: 12),
            ...List.generate(lines.length,
                (index) => _ProcurementLine(index: index, line: lines[index])),
            ElevatedButton.icon(
              onPressed: provider.committing || provider.uploading
                  ? null
                  : provider.commitDraft,
              icon: provider.committing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.check_circle_outline),
              label: const Text('Commit procurement'),
            ),
            OutlinedButton.icon(
                onPressed: provider.cancelDraft,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Discard draft')),
          ],
        ],
      ),
    );
  }
}

class _ProcurementLine extends StatefulWidget {
  final int index;
  final Map<String, dynamic> line;
  const _ProcurementLine({required this.index, required this.line});
  @override
  State<_ProcurementLine> createState() => _ProcurementLineState();
}

class _ProcurementLineState extends State<_ProcurementLine> {
  late final TextEditingController _mrp;
  late final TextEditingController _rate;
  late final TextEditingController _selling;
  late final TextEditingController _wholesale;
  late final TextEditingController _pack;
  late final TextEditingController _qty;
  late final TextEditingController _barcode;
  late final TextEditingController _batch;
  late final TextEditingController _expiry;
  late final TextEditingController _manufacturer;
  late final TextEditingController _hsn;
  late final TextEditingController _tax;
  late final TextEditingController _style;
  late final TextEditingController _size;
  late final TextEditingController _color;
  @override
  void initState() {
    super.initState();
    _mrp = TextEditingController(text: widget.line['mrp']?.toString() ?? '');
    _rate = TextEditingController(
        text: widget.line['purchaseRate']?.toString() ?? '');
    _selling = TextEditingController(
        text: widget.line['sellingRate']?.toString() ?? '');
    _wholesale = TextEditingController(
        text: widget.line['wholesaleRate']?.toString() ?? '');
    _pack =
        TextEditingController(text: widget.line['packSize']?.toString() ?? '');
    _qty = TextEditingController(
        text: widget.line['decimalQuantity']?.toString() ??
            widget.line['quantity']?.toString() ??
            '1');
    _barcode =
        TextEditingController(text: widget.line['barcode']?.toString() ?? '');
    _batch =
        TextEditingController(text: widget.line['batchNo']?.toString() ?? '');
    _expiry = TextEditingController(
        text: widget.line['expiryDate']?.toString() ?? '');
    _manufacturer = TextEditingController(
        text: widget.line['manufacturerName']?.toString() ?? '');
    _hsn =
        TextEditingController(text: widget.line['hsnCode']?.toString() ?? '');
    _tax = TextEditingController(
        text: widget.line['taxPercent']?.toString() ?? '');
    _style =
        TextEditingController(text: widget.line['styleCode']?.toString() ?? '');
    _size = TextEditingController(text: widget.line['size']?.toString() ?? '');
    _color =
        TextEditingController(text: widget.line['color']?.toString() ?? '');
  }

  @override
  void dispose() {
    for (final controller in [
      _mrp,
      _rate,
      _selling,
      _wholesale,
      _pack,
      _qty,
      _barcode,
      _batch,
      _expiry,
      _manufacturer,
      _hsn,
      _tax,
      _style,
      _size,
      _color
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _save() {
    final line = Map<String, dynamic>.from(widget.line);
    line['barcode'] = _barcode.text.trim();
    line['batchNo'] = _batch.text.trim();
    line['expiryDate'] = _expiry.text.trim();
    line['manufacturerName'] = _manufacturer.text.trim();
    line['hsnCode'] = _hsn.text.trim();
    line['styleCode'] = _style.text.trim();
    line['size'] = _size.text.trim();
    line['color'] = _color.text.trim();
    line['mrp'] = double.tryParse(_mrp.text);
    line['purchaseRate'] = double.tryParse(_rate.text);
    line['sellingRate'] = double.tryParse(_selling.text);
    line['wholesaleRate'] = double.tryParse(_wholesale.text);
    line['packSize'] = double.tryParse(_pack.text);
    line['taxPercent'] = double.tryParse(_tax.text);
    final quantity = double.tryParse(_qty.text);
    line['decimalQuantity'] = quantity;
    if (quantity != null && quantity == quantity.truncateToDouble()) {
      line['quantity'] = quantity.toInt();
    } else {
      line.remove('quantity');
    }
    context.read<ProcurementProvider>().updateLine(widget.index, line);
  }

  Future<void> _scanBarcode() async {
    final barcode = await showDialog<String>(
      context: context,
      builder: (_) => const _ProcurementBarcodeDialog(),
    );
    if (!mounted || barcode == null || barcode.isEmpty) return;
    setState(() => _barcode.text = barcode);
    _save();
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.line['status']?.toString() ?? 'NEW';
    return Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
            padding: const EdgeInsets.all(12),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.line['itemName']?.toString() ?? 'Unnamed item',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              Text('Status: $status'),
              Text(
                  'AI confidence: ${widget.line['extractionConfidence'] ?? 'Not available'}${widget.line['userEdited'] == true ? ' | User edited' : ''}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey)),
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: _barcode,
                        decoration: const InputDecoration(
                            labelText: 'Barcode / SKU'))),
                IconButton(
                    tooltip: 'Scan barcode',
                    onPressed: _scanBarcode,
                    icon: const Icon(Icons.qr_code_scanner)),
              ]),
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: _qty,
                        decoration:
                            const InputDecoration(labelText: 'Quantity'),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true))),
                const SizedBox(width: 8),
                Expanded(
                    child: TextField(
                        controller: _pack,
                        decoration:
                            const InputDecoration(labelText: 'Pack size'),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true))),
                const SizedBox(width: 8),
                Expanded(
                    child: TextField(
                        controller: _mrp,
                        decoration: const InputDecoration(labelText: 'MRP'),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true))),
                const SizedBox(width: 8),
                Expanded(
                    child: TextField(
                        controller: _rate,
                        decoration:
                            const InputDecoration(labelText: 'Purchase rate'),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true)))
              ]),
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: _selling,
                        decoration:
                            const InputDecoration(labelText: 'Sale price'),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true))),
                const SizedBox(width: 8),
                Expanded(
                    child: TextField(
                        controller: _wholesale,
                        decoration:
                            const InputDecoration(labelText: 'Wholesale rate'),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true)))
              ]),
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: _batch,
                        decoration: const InputDecoration(labelText: 'Batch'))),
                const SizedBox(width: 8),
                Expanded(
                    child: TextField(
                        controller: _expiry,
                        decoration: const InputDecoration(
                            labelText: 'Expiry (MM/YY or date)'))),
                const SizedBox(width: 8),
                Expanded(
                    child: TextField(
                        controller: _tax,
                        decoration: const InputDecoration(labelText: 'GST %'),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true)))
              ]),
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: _manufacturer,
                        decoration:
                            const InputDecoration(labelText: 'Manufacturer'))),
                const SizedBox(width: 8),
                Expanded(
                    child: TextField(
                        controller: _hsn,
                        decoration: const InputDecoration(labelText: 'HSN')))
              ]),
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: _style,
                        decoration:
                            const InputDecoration(labelText: 'Style / SKU'))),
                const SizedBox(width: 8),
                Expanded(
                    child: TextField(
                        controller: _size,
                        decoration: const InputDecoration(labelText: 'Size'))),
                const SizedBox(width: 8),
                Expanded(
                    child: TextField(
                        controller: _color,
                        decoration: const InputDecoration(labelText: 'Color')))
              ]),
              Row(children: [
                TextButton(onPressed: _save, child: const Text('Save')),
                if (status != 'MATCHED')
                  TextButton.icon(
                      onPressed: () => context
                          .read<ProcurementProvider>()
                          .createItem(widget.index),
                      icon: const Icon(Icons.add),
                      label: const Text('Create item'))
              ]),
            ])));
  }
}

class _ProcurementBarcodeDialog extends StatefulWidget {
  const _ProcurementBarcodeDialog();

  @override
  State<_ProcurementBarcodeDialog> createState() =>
      _ProcurementBarcodeDialogState();
}

class _ProcurementBarcodeDialogState extends State<_ProcurementBarcodeDialog> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    facing: CameraFacing.back,
  );
  bool _captured = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_captured) return;
    final value = capture.barcodes.firstOrNull?.rawValue?.trim();
    if (value == null || value.isEmpty) return;
    _captured = true;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Scan barcode'),
      content: SizedBox(
        width: 320,
        height: 240,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
