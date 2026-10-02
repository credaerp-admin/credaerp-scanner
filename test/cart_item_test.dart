import 'package:flutter_test/flutter_test.dart';
import 'package:pos_scanner/models/cart_item.dart';

void main() {
  test('uses netQty for the cart display when package and piece counts differ',
      () {
    final item = CartItem.fromJson({
      'barcode': '890123',
      'name': 'Test medicine',
      'qty': 4,
      'netQty': 42,
      'mrp': '10.00',
      'lineTotal': '420.00',
    });

    expect(item.quantity, 42);
  });

  test('falls back to package qty for older cart payloads', () {
    final item = CartItem.fromJson({
      'barcode': '890123',
      'name': 'Test medicine',
      'qty': 4,
      'mrp': '10.00',
    });

    expect(item.quantity, 4);
  });
}
