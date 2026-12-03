import 'dart:convert';

import 'package:completebyte_pos_mobile/features/pos/domain/cart.dart';
import 'package:completebyte_pos_mobile/features/pos/domain/payment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const product = CatalogProduct(
    id: 1,
    name: 'Cement 50kg',
    price: 150,
    sku: 'CEM-50',
    stockQuantity: 10,
  );

  group('PosCart', () {
    test('totals add update remove', () {
      var cart = const PosCart().addProduct(product).addProduct(product);
      expect(cart.lines, hasLength(1));
      expect(cart.lines.single.quantity, 2);
      expect(cart.subtotal, 300);
      expect(cart.total, 300);

      cart = cart.updateQuantity(cart.lines.single.entryId, 3);
      expect(cart.total, 450);

      cart = cart.copyWith(taxAmount: 10, discountAmount: 5);
      expect(cart.total, 455);

      cart = cart.removeProduct(1);
      expect(cart.isEmpty, isTrue);
      expect(cart.isDirty, isFalse);
    });

    test('customer attach and sale items json', () {
      final cart = const PosCart()
          .addProduct(product)
          .attachCustomer(id: 9, name: 'Ada');
      expect(cart.customerId, 9);
      expect(cart.clearCustomer().customerId, isNull);
      expect(cart.toSaleItemsJson().single['product_id'], 1);
    });
  });

  group('checkout validation', () {
    test('pay disabled until valid', () {
      const settings = PosSettings();
      const empty = PosCart();
      expect(
        canSubmitCheckout(
          cart: empty,
          settings: settings,
          draft: const CheckoutDraft(
            method: PosPaymentMethod.cash,
            amountPaid: 0,
          ),
        ),
        isFalse,
      );

      final cart = const PosCart().addProduct(product);
      expect(
        canSubmitCheckout(
          cart: cart,
          settings: settings,
          draft: CheckoutDraft(
            method: PosPaymentMethod.cash,
            amountPaid: cart.total,
          ),
        ),
        isTrue,
      );
      expect(
        canSubmitCheckout(
          cart: cart,
          settings: settings,
          draft: const CheckoutDraft(
            method: PosPaymentMethod.mpesa,
            amountPaid: 150,
          ),
        ),
        isFalse,
      );
      expect(
        canSubmitCheckout(
          cart: cart,
          settings: settings,
          draft: const CheckoutDraft(
            method: PosPaymentMethod.mpesa,
            amountPaid: 150,
            paymentReference: 'QHX7K2L9M1',
            mpesaDestination: 'till',
            paymentReceiptBytes: [1, 2, 3],
          ),
        ),
        isTrue,
      );
      expect(
        canSubmitCheckout(
          cart: cart,
          settings: settings,
          draft: const CheckoutDraft(
            method: PosPaymentMethod.card,
            amountPaid: 150,
          ),
        ),
        isFalse,
      );
    });

    test('require customer and settings parse', () {
      final settings = PosSettings.fromApis(
        sales: {'require_customer': true, 'show_tax': true},
        store: {
          'enabled_payment_methods': ['cash', 'wallet', 'mpesa', 'crypto'],
        },
      );
      expect(settings.requireCustomer, isTrue);
      expect(settings.showTax, isTrue);
      expect(settings.enabledPaymentMethods, [
        PosPaymentMethod.cash,
        PosPaymentMethod.mpesa,
      ]);
      expect(settings.storeName, 'Omuwenga Suppliers');
      expect(settings.receiptFooter, 'Thank you for your business!');
      expect(settings.showSku, isFalse);
      expect(PosPaymentMethod.card.label, 'Card');
      expect(PosPaymentMethodX.tryParse('other'), PosPaymentMethod.other);

      final branded = PosSettings.fromApis(
        store: {
          'store_name': 'Test Duka',
          'branch_name': 'Westlands',
          'address': 'Nairobi',
          'phone': '0700',
          'tax_id': 'P051',
          'receipt_header_text': 'Welcome',
          'receipt_footer_text': 'Karibu tena',
          'receipt_show_sku': true,
          'enabled_payment_methods': ['cash'],
        },
      );
      expect(branded.storeName, 'Test Duka');
      expect(branded.branchName, 'Westlands');
      expect(branded.receiptHeader, 'Welcome');
      expect(branded.receiptFooter, 'Karibu tena');
      expect(branded.showSku, isTrue);
    });

    test('partial and pay-later need customer account', () {
      final cart = const PosCart()
          .addProduct(product)
          .attachCustomer(id: 4, name: 'Ada');
      const settings = PosSettings(allowPartialPayment: true);
      expect(
        canSubmitCheckout(
          cart: cart,
          settings: settings,
          draft: const CheckoutDraft(
            method: PosPaymentMethod.cash,
            amountPaid: 50,
          ),
        ),
        isFalse,
      );
      expect(
        canSubmitCheckout(
          cart: cart,
          settings: settings,
          draft: const CheckoutDraft(
            method: PosPaymentMethod.cash,
            amountPaid: 50,
            paymentOnAccount: true,
          ),
        ),
        isTrue,
      );
      expect(checkoutKind(total: 150, paid: 50), CheckoutKind.partial);
      expect(
        canSubmitCheckout(
          cart: cart,
          settings: settings,
          draft: const CheckoutDraft(
            method: PosPaymentMethod.cash,
            amountPaid: 0,
            paymentOnAccount: true,
          ),
        ),
        isTrue,
      );
      expect(checkoutKind(total: 150, paid: 0), CheckoutKind.payLater);
      expect(accountBalanceDue(150, 40), 110);
      final body = posSaleRequestBody(
        cart: cart,
        draft: const CheckoutDraft(
          method: PosPaymentMethod.cash,
          amountPaid: 40,
          paymentOnAccount: true,
        ),
      );
      expect(body['allow_partial_payment'], isTrue);
      expect(body['amount_paid'], 40);
      expect(body['customer_id'], 4);
      expect(body['client_channel'], 'mobile');
      final payLaterBody = posSaleRequestBody(
        cart: cart,
        draft: const CheckoutDraft(
          method: PosPaymentMethod.cash,
          amountPaid: 0,
          paymentOnAccount: true,
        ),
      );
      expect(payLaterBody['payment_method'], 'on_account');
    });

    test('mpesa collection requires till/bank and screenshot', () {
      final cart = const PosCart().addProduct(product);
      expect(
        validateCheckout(
          cart: cart,
          settings: const PosSettings(
            enabledPaymentMethods: [PosPaymentMethod.mpesa],
          ),
          draft: const CheckoutDraft(
            method: PosPaymentMethod.mpesa,
            amountPaid: 150,
            paymentReference: 'QHX7K2L9M1',
          ),
        ),
        contains('till or bank'),
      );
      expect(
        validateCheckout(
          cart: cart,
          settings: const PosSettings(
            enabledPaymentMethods: [PosPaymentMethod.mpesa],
          ),
          draft: const CheckoutDraft(
            method: PosPaymentMethod.mpesa,
            amountPaid: 150,
            paymentReference: 'QHX7K2L9M1',
            mpesaDestination: 'till',
          ),
        ),
        contains('screenshot'),
      );
      expect(
        validateCheckout(
          cart: cart,
          settings: const PosSettings(
            enabledPaymentMethods: [PosPaymentMethod.mpesa],
          ),
          draft: const CheckoutDraft(
            method: PosPaymentMethod.mpesa,
            amountPaid: 150,
            paymentReference: 'QHX7K2L9M1',
            mpesaDestination: 'till',
          ),
          mpesaScreenshotRequired: false,
        ),
        isNull,
      );
      expect(
        canSubmitCheckout(
          cart: cart,
          settings: const PosSettings(
            enabledPaymentMethods: [PosPaymentMethod.mpesa],
          ),
          draft: CheckoutDraft(
            method: PosPaymentMethod.mpesa,
            amountPaid: 150,
            paymentReference: 'QHX7K2L9M1',
            mpesaDestination: 'bank',
            paymentReceiptBytes: const [1, 2, 3],
          ),
        ),
        isTrue,
      );
      final body = posSaleRequestBody(
        cart: cart,
        draft: const CheckoutDraft(
          method: PosPaymentMethod.mpesa,
          amountPaid: 150,
          paymentReference: 'QHX7K2L9M1',
          mpesaDestination: 'bank',
        ),
      );
      expect(body['mpesa_destination'], 'bank');
      expect(body['payment_method'], 'mpesa');
      expect(body['pos_surface'], 'mobile');
      // Multipart receipt uploads send items as one JSON string of line maps.
      final encodedItems = jsonEncode(body['items']);
      final decoded = jsonDecode(encodedItems);
      expect(decoded, isA<List>());
      expect(decoded, hasLength(1));
      expect(decoded.single, isA<Map>());
      expect(decoded.single['product_id'], 1);
      expect(decoded.single['quantity'], 1);
    });

    test('partial payment blocked when store setting is off', () {
      final cart = const PosCart()
          .addProduct(product)
          .attachCustomer(id: 4, name: 'Ada');
      expect(
        validateCheckout(
          cart: cart,
          settings: const PosSettings(allowPartialPayment: false),
          draft: const CheckoutDraft(
            method: PosPaymentMethod.cash,
            amountPaid: 10,
            paymentOnAccount: true,
          ),
        ),
        contains('disabled'),
      );
    });

    test('queued sales still require a recorded payment', () {
      expect(
        validateCheckout(
          cart: const PosCart().addProduct(product),
          settings: const PosSettings(),
          draft: const CheckoutDraft(
            method: PosPaymentMethod.cash,
            amountPaid: 0,
          ),
          deferPayment: true,
        ),
        isNotNull,
      );
    });
  });
}
