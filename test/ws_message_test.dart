import 'package:flutter_test/flutter_test.dart';
import 'package:pos_scanner/models/ws_message.dart';

void main() {
  test('parses a desktop item response and removes the type field', () {
    final message = WsMessage.fromJson({
      'type': 'ITEM_FOUND',
      'barcode': '8901234567890',
      'name': 'Paracetamol',
      'quantity': 2,
    });

    expect(message.type, WsMessageType.itemFound);
    expect(message.rawType, 'ITEM_FOUND');
    expect(message.getString('barcode'), '8901234567890');
    expect(message.getDouble('quantity'), 2.0);
    expect(message.payload.containsKey('type'), isFalse);
  });

  test('maps an unknown message type safely', () {
    final message = WsMessage.fromJson({'type': 'FUTURE_MESSAGE'});

    expect(message.type, WsMessageType.unknown);
    expect(message.rawType, 'FUTURE_MESSAGE');
  });

  test('uses an empty type when the server omits type', () {
    final message = WsMessage.fromJson({'message': 'hello'});

    expect(message.type, WsMessageType.unknown);
    expect(message.rawType, isEmpty);
    expect(message.getString('message'), 'hello');
  });

  test('maps mobile procurement draft updates including invoice number', () {
    final message = WsMessage.fromJson({
      'type': 'PROCUREMENT_DRAFT_UPDATED',
      'draftId': 'draft-1',
      'invoiceNumber': 'INV-42',
    });

    expect(message.type, WsMessageType.procurementDraftUpdated);
    expect(message.getString('draftId'), 'draft-1');
    expect(message.getString('invoiceNumber'), 'INV-42');
  });
}
