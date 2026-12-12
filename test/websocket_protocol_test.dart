import 'package:flutter_test/flutter_test.dart';
import 'package:pos_scanner/services/websocket_service.dart';

void main() {
  test('accepts the current desktop protocol', () {
    expect(
      WebSocketService.protocolMismatchReason({'protocolVersion': 2}),
      isNull,
    );
  });

  test('rejects an incompatible advertised desktop protocol', () {
    expect(
      WebSocketService.protocolMismatchReason({'protocolVersion': 1}),
      'Scanner app is incompatible with this desktop. Update the mobile app and retry.',
    );
  });

  test('keeps older desktops compatible when protocol is omitted', () {
    expect(WebSocketService.protocolMismatchReason({}), isNull);
  });
}
