import 'package:completebyte_pos_mobile/features/pos/domain/cart.dart';
import 'package:completebyte_pos_mobile/features/pos/domain/sale_unit_price.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('saleUnitPriceOverrideError', () {
    test('allows catalog price or higher', () {
      expect(
        saleUnitPriceOverrideError(catalogPrice: 20, requestedPrice: 20),
        isNull,
      );
      expect(
        saleUnitPriceOverrideError(catalogPrice: 20, requestedPrice: 50),
        isNull,
      );
      expect(
        isSaleUnitPriceOverrideAllowed(catalogPrice: 20, requestedPrice: 50),
        isTrue,
      );
    });

    test('blocks undercutting selling price', () {
      expect(
        saleUnitPriceOverrideError(catalogPrice: 20, requestedPrice: 15),
        contains('below the selling price'),
      );
      expect(
        isSaleUnitPriceOverrideAllowed(catalogPrice: 20, requestedPrice: 15),
        isFalse,
      );
    });

    test('rejects invalid prices', () {
      expect(
        saleUnitPriceOverrideError(catalogPrice: 20, requestedPrice: -1),
        contains('valid unit price'),
      );
      expect(
        saleUnitPriceOverrideError(catalogPrice: 20, requestedPrice: null),
        contains('valid unit price'),
      );
    });
  });

  group('PosCart unit price', () {
    const product = CatalogProduct(id: 1, name: 'Zipper', price: 20);

    test('stores catalog floor when product is added', () {
      final cart = const PosCart().addProduct(product);
      expect(cart.lines.single.catalogPrice, 20);
      expect(cart.lines.single.unitPrice, 20);
    });

    test('allows raising unit price above selling price', () {
      var cart = const PosCart().addProduct(product);
      cart = cart.updateUnitPrice(cart.lines.single.entryId, 55);
      expect(cart.lines.single.unitPrice, 55);
      expect(cart.lines.single.catalogPrice, 20);
      expect(cart.total, 55);
    });

    test('rejects unit price below selling price', () {
      final cart = const PosCart().addProduct(product);
      expect(
        cart.tryUpdateUnitPrice(cart.lines.single.entryId, 10),
        contains('below the selling price'),
      );
      expect(
        () => cart.updateUnitPrice(cart.lines.single.entryId, 10),
        throwsA(isA<ArgumentError>()),
      );
      expect(cart.lines.single.unitPrice, 20);
    });

    test('corrected: editing one duplicate-SKU row does not change siblings', () {
      resetCartEntryIdSequence();
      final a = CartLine(
        productId: 56,
        name: 'Alloy Handles',
        sku: 'SKU-C56A0529',
        unitPrice: 50,
        catalogPrice: 50,
        quantity: 50,
      );
      final b = CartLine(
        productId: 56,
        name: 'Alloy Handles',
        sku: 'SKU-C56A0529',
        unitPrice: 50,
        catalogPrice: 50,
        quantity: 50,
      );
      expect(a.lineKey, b.lineKey);
      expect(a.entryId, isNot(b.entryId));
      var cart = PosCart(lines: [a, b]);
      cart = cart.updateUnitPrice(a.entryId, 60);
      expect(cart.lines[0].unitPrice, 60);
      expect(cart.lines[1].unitPrice, 50);
      expect(
        cart.tryUpdateUnitPrice(b.entryId, 40),
        contains('below the selling price'),
      );
      expect(cart.lines[1].unitPrice, 50);
    });

    test('security: unknown entryId cannot change prices', () {
      final cart = const PosCart().addProduct(product);
      expect(cart.tryUpdateUnitPrice('missing-row', 99), contains('not found'));
      expect(cart.lines.single.unitPrice, 20);
    });

    test('stress: many same-SKU rows keep independent prices above floor', () {
      resetCartEntryIdSequence();
      final lines = [
        for (var i = 0; i < 12; i++)
          CartLine(
            productId: 56,
            name: 'Alloy Handles',
            sku: 'SKU-C56A0529',
            unitPrice: 50,
            catalogPrice: 50,
            quantity: 10,
          ),
      ];
      var cart = PosCart(lines: lines);
      for (var i = 0; i < lines.length; i++) {
        cart = cart.updateUnitPrice(lines[i].entryId, 50 + i.toDouble());
      }
      for (var i = 0; i < cart.lines.length; i++) {
        expect(cart.lines[i].unitPrice, 50 + i);
      }
      expect(
        cart.tryUpdateUnitPrice(lines.first.entryId, 49),
        contains('below the selling price'),
      );
    });
  });
}
