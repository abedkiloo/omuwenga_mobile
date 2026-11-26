import 'package:completebyte_pos_mobile/features/inventory/data/stock_purchase_api.dart';
import 'package:completebyte_pos_mobile/features/inventory/domain/delivery_payload.dart';
import 'package:completebyte_pos_mobile/features/pos/domain/cart.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a new delivery starts without a selling price', () {
    final body = deliveryWriteBody(productId: 4, quantity: 2, newPrice: true);
    expect(body['price_mode'], 'new');
    expect(body.containsKey('unit_sell_price'), isFalse);
    expect(body.containsKey('unit_cost'), isFalse);
    expect(CatalogProduct.newSalePriceUnsetLabel, 'New sale price has not been set');
  });

  test('old price keeps the current selling price and still omits cost', () {
    final body = deliveryWriteBody(
      productId: 4,
      quantity: 3,
      newPrice: false,
      sellingPrice: '90',
    );
    expect(body['price_mode'], 'old');
    expect(body.containsKey('unit_sell_price'), isFalse);
    expect(body.containsKey('unit_cost'), isFalse);
  });

  test('a delivery already priced keeps that selling price for a later update', () {
    final layer = DeliveryLayer.fromJson({
      'layer_id': 8,
      'quantity': 3,
      'unit_sell_price': '50.00',
      'sale_price_pending': false,
    });
    expect(layer.unitSellPrice, '50.00');
    expect(layer.salePricePending, isFalse);
  });

  test('a correction sends the returned purchase id and a reason', () {
    final row = ReturnedPurchase.fromJson({
      'id': 12,
      'entity_repr': 'Nails',
      'rejection_reason': 'Wrong quantity',
      'apply_payload': {
        'product_id': 4,
        'quantity': 6,
        'price_mode': 'new',
        'unit_sell_price': '15',
      },
    });
    expect(row, isNotNull);
    expect(row!.reason, 'Wrong quantity');
    final body = deliveryWriteBody(
      productId: row.productId,
      quantity: 9,
      newPrice: true,
      sellingPrice: '15',
      rejectedChangeId: row.id,
    );
    expect(body['rejected_change_id'], 12);
    expect(body['reason'], 'Corrected the purchase that was sent back');
    expect(body.containsKey('unit_cost'), isFalse);
  });

  test('a typed new selling price is sent with the delivery', () {
    final body = deliveryWriteBody(
      productId: 4,
      quantity: 1,
      newPrice: true,
      sellingPrice: '75.00',
      mrp: '90',
    );
    expect(body['unit_sell_price'], '75.00');
    expect(body['unit_mrp'], '90');
    expect(body.containsKey('variant_id'), isFalse);
  });

  test('a size and colour is sent with that delivery only', () {
    final body = deliveryWriteBody(
      productId: 4,
      quantity: 2,
      newPrice: false,
      variantId: 9,
    );
    expect(body['variant_id'], 9);
    expect(body['price_mode'], 'old');
  });

  test('a size with no stock yet is called out before save', () {
    expect(
      deliveryConfirmDescription(variantStock: 0),
      'This size has no stock yet. Confirm to record these pieces as its first stock.',
    );
    expect(
      deliveryConfirmDescription(variantStock: 4),
      'Check what you entered, then save.',
    );
    expect(
      deliveryConfirmDescription(),
      'Check what you entered, then save.',
    );
  });
}
