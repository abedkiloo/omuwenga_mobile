import 'package:completebyte_pos_mobile/features/pos/domain/cart.dart';
import 'package:completebyte_pos_mobile/features/pos/domain/sale_unit_price.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('saleUnitPriceOverrideError', () {
    test('allows wholesale or higher', () {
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

    test('blocks undercutting wholesale', () {
      expect(
        saleUnitPriceOverrideError(catalogPrice: 20, requestedPrice: 15),
        contains('below wholesale'),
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

  group('defaultSaleUnitPrice', () {
    test('prefers retail MRP over wholesale', () {
      expect(defaultSaleUnitPrice(wholesale: 400, retail: 500), 500);
      expect(defaultSaleUnitPrice(wholesale: 400, retail: 0), 400);
      expect(defaultSaleUnitPrice(wholesale: 400), 400);
    });
  });

  group('PosCart unit price', () {
    const product = CatalogProduct(id: 1, name: 'Zipper', price: 400, mrp: 500);

    test('defaults charge to Retail and stamps wholesale floor', () {
      final cart = const PosCart().addProduct(product);
      expect(cart.lines.single.catalogPrice, 400);
      expect(cart.lines.single.retailPrice, 500);
      expect(cart.lines.single.unitPrice, 500);
    });

    test('allows wholesale preset and between retail and wholesale', () {
      var cart = const PosCart().addProduct(product);
      cart = cart.updateUnitPrice(cart.lines.single.entryId, 400);
      expect(cart.lines.single.unitPrice, 400);
      cart = cart.updateUnitPrice(cart.lines.single.entryId, 450);
      expect(cart.lines.single.unitPrice, 450);
      cart = cart.updateUnitPrice(cart.lines.single.entryId, 600);
      expect(cart.lines.single.unitPrice, 600);
      expect(cart.lines.single.catalogPrice, 400);
    });

    test('rejects unit price below wholesale', () {
      final cart = const PosCart().addProduct(product);
      expect(
        cart.tryUpdateUnitPrice(cart.lines.single.entryId, 399),
        contains('below wholesale'),
      );
      expect(
        () => cart.updateUnitPrice(cart.lines.single.entryId, 10),
        throwsA(isA<ArgumentError>()),
      );
      expect(cart.lines.single.unitPrice, 500);
    });

    test('corrected: editing one duplicate-SKU row does not change siblings', () {
      resetCartEntryIdSequence();
      final a = CartLine(
        productId: 56,
        name: 'Alloy Handles',
        sku: 'SKU-C56A0529',
        unitPrice: 50,
        catalogPrice: 50,
        retailPrice: 50,
        quantity: 50,
      );
      final b = CartLine(
        productId: 56,
        name: 'Alloy Handles',
        sku: 'SKU-C56A0529',
        unitPrice: 50,
        catalogPrice: 50,
        retailPrice: 50,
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
        contains('below wholesale'),
      );
      expect(cart.lines[1].unitPrice, 50);
    });

    test('security: unknown entryId cannot change prices', () {
      final cart = const PosCart().addProduct(product);
      expect(cart.tryUpdateUnitPrice('missing-row', 99), contains('not found'));
      expect(cart.lines.single.unitPrice, 500);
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
            retailPrice: 55,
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
        contains('below wholesale'),
      );
    });
  });
}
