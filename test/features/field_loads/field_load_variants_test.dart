import 'package:completebyte_pos_mobile/features/auth/domain/module_features.dart';
import 'package:completebyte_pos_mobile/features/field_loads/domain/field_load.dart';
import 'package:completebyte_pos_mobile/features/pos/domain/cart.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('field load variants', () {
    test('unit: catalog has_variants parses for field-load search hits', () {
      final product = CatalogProduct.fromJson({
        'id': 22,
        'name': 'Field Shirt',
        'selling_price': '50.00',
        'stock_quantity': 0,
        'has_variants': true,
        'track_stock': true,
      });
      expect(product.hasVariants, isTrue);
      expect(product.id, 22);
    });

    test('corrected: issue body keeps multiple variant lines distinct', () {
      final body = fieldLoadIssueBody(
        agentId: 3,
        lines: const [
          {'product_id': 22, 'variant_id': 55, 'quantity': 2},
          {'product_id': 22, 'variant_id': 56, 'quantity': 1},
        ],
      );
      expect(body['lines'], hasLength(2));
      expect(body['lines'][0]['variant_id'], 55);
      expect(body['lines'][1]['variant_id'], 56);
    });

    test('corrected: sell lines body keeps variant_id per load line', () {
      final body = fieldLoadSellLinesBody(
        lines: const [
          {'product_id': 22, 'variant_id': 55, 'quantity': 2},
          {'product_id': 22, 'variant_id': 56, 'quantity': 1},
        ],
        amountPaid: '150',
        customerId: 7,
      );
      expect(body['lines'], [
        {'product_id': 22, 'variant_id': 55, 'quantity': 2},
        {'product_id': 22, 'variant_id': 56, 'quantity': 1},
      ]);
    });

    test('module: product_variants flag readable from enabled_modules', () {
      final on = ModuleFeatures.fromEnabledModules({
        'products': {
          'is_enabled': true,
          'features': {
            'product_variants': {'is_enabled': true},
          },
        },
        'sales': {
          'is_enabled': true,
          'features': {
            'field_load': {'is_enabled': true},
          },
        },
      });
      expect(on.isProductVariantsEnabled, isTrue);
      expect(on.isFieldLoadEnabled, isTrue);

      final off = ModuleFeatures.fromEnabledModules({
        'products': {
          'is_enabled': true,
          'features': {
            'product_variants': {'is_enabled': false},
          },
        },
      });
      expect(off.isProductVariantsEnabled, isFalse);
    });

    test('stress: many variant issue lines stay under the 40-line cap', () {
      final lines = [
        for (var i = 1; i <= 50; i++)
          {'product_id': 22, 'variant_id': i, 'quantity': 1},
      ];
      final body = fieldLoadIssueBody(agentId: 1, lines: lines);
      expect((body['lines'] as List).length, 40);
    });

    test('security: sell body without customer keeps variant_id for cash', () {
      final body = fieldLoadSellBody(
        productId: 22,
        variantId: 55,
        quantity: 1,
        amountPaid: '50',
      );
      expect(body['variant_id'], 55);
      expect(body.containsKey('customer_id'), isTrue);
      expect(body['customer_id'], isNull);
      expect(body['payment_method'], 'cash');
    });
  });
}
