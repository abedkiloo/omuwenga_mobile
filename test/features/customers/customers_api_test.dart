import 'dart:convert';

import 'package:completebyte_pos_mobile/core/env/app_env.dart';
import 'package:completebyte_pos_mobile/core/network/api_client.dart';
import 'package:completebyte_pos_mobile/core/secure/token_store.dart';
import 'package:completebyte_pos_mobile/features/customers/data/customers_api.dart';
import 'package:completebyte_pos_mobile/features/customers/domain/customer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _CapturingClient extends http.BaseClient {
  _CapturingClient(this._handler);

  final Future<http.Response> Function(http.BaseRequest request) _handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await _handler(request);
    return http.StreamedResponse(
      Stream<List<int>>.fromIterable([response.bodyBytes]),
      response.statusCode,
      headers: response.headers,
      request: request,
      reasonPhrase: response.reasonPhrase,
    );
  }
}

void main() {
  late InMemoryTokenStore tokens;

  setUp(() async {
    tokens = InMemoryTokenStore();
    await tokens.writeTokens(access: 'a', refresh: 'r');
  });

  CustomersApi apiWith(MockClient client) {
    return CustomersApi(
      ApiClient(
        env: const AppEnv(
          flavor: AppFlavor.dev,
          apiBaseUrl: 'http://example.com/api',
        ),
        tokenStore: tokens,
        httpClient: client,
      ),
    );
  }

  test('list maps results and search query', () async {
    final api = apiWith(
      MockClient((request) async {
        expect(request.url.path, contains('/sales/customers/'));
        expect(request.url.queryParameters['search'], 'ann');
        expect(request.url.queryParameters['page'], '1');
        expect(request.url.queryParameters['page_size'], '25');
        return http.Response(
          jsonEncode({
            'count': 1,
            'next': null,
            'previous': null,
            'results': [
              {
                'id': 3,
                'name': 'Ann',
                'phone': '0700',
                'wallet_balance': '-40.00',
              },
            ],
          }),
          200,
        );
      }),
    );
    final page = (await api.list(search: 'ann')).getOrThrow();
    expect(page.results.single.name, 'Ann');
    expect(page.results.single.debtAmount, 40);
    expect(page.hasNext, isFalse);
  });

  test('list passes engagement_tier and buyer_segment', () async {
    final api = apiWith(
      MockClient((request) async {
        expect(request.url.queryParameters['engagement_tier'], 'buyer');
        expect(request.url.queryParameters['buyer_segment'], 'at_risk');
        return http.Response(
          jsonEncode({
            'count': 1,
            'next': null,
            'previous': null,
            'results': [
              {
                'id': 9,
                'name': 'Cooling',
                'engagement_tier': 'buyer',
                'buyer_segment': 'at_risk',
                'purchase_count': 2,
                'wallet_balance': '0',
              },
            ],
          }),
          200,
        );
      }),
    );
    final page = (await api.list(
      engagementTier: 'buyer',
      buyerSegment: 'at_risk',
    )).getOrThrow();
    expect(page.results.single.isBuyer, isTrue);
    expect(page.results.single.buyerSegment.name, 'coolingOff');
  });

  test('list pagination follows next page', () async {
    final api = apiWith(
      MockClient((request) async {
        expect(request.url.queryParameters['page'], '2');
        expect(request.url.queryParameters['page_size'], '25');
        return http.Response(
          jsonEncode({
            'count': 30,
            'next': 'http://example.com/api/sales/customers/?page=3',
            'previous': 'http://example.com/api/sales/customers/?page=1',
            'results': [
              {'id': 12, 'name': 'Zed', 'wallet_balance': '0'},
            ],
          }),
          200,
        );
      }),
    );
    final page = (await api.list(page: 2)).getOrThrow();
    expect(page.results.single.name, 'Zed');
    expect(page.hasNext, isTrue);
    expect(page.count, 30);
  });

  test('detail parses standing, orders and ledger', () async {
    final api = apiWith(
      MockClient((request) async {
        expect(request.url.path, contains('/detail/'));
        return http.Response(
          jsonEncode({
            'customer': {
              'id': 3,
              'name': 'Ann',
              'wallet_balance': '-100.00',
              'standing': 'debt',
              'typical_goods': ['Cement', null, '  ', 'Nails'],
            },
            'standing_summary': {
              'standing': 'debt',
              'wallet_debt': '100.00',
              'wallet_credit': '0.00',
              'total_debt_incurred': '150.00',
              'total_debt_collected': '50.00',
            },
            'orders': [
              {
                'id': 9,
                'sale_number': 'S-9',
                'total': '50.00',
                'debt_amount': '50.00',
                'payment_status': 'debt',
                'created_at': '2026-01-01',
              },
            ],
            'ledger': [
              {
                'id': 1,
                'transaction_type': 'credit',
                'source_type': 'debt_settlement',
                'amount': '50.00',
                'payment_amount': '50.00',
                'new_debt': '50.00',
                'balance_after': '-50.00',
                'sale': 9,
                'reference': 'MPESA',
                'created_at': '2026-01-02T00:00:00Z',
              },
            ],
          }),
          200,
        );
      }),
    );
    final detail = (await api.detail(3)).getOrThrow();
    expect(detail.debtAmount, 100);
    expect(detail.recentOrders.single.saleNumber, 'S-9');
    expect(detail.recentOrders.single.debtAmount, 50);
    expect(detail.ledger.single.isSettlement, isTrue);
    expect(detail.ledger.single.stillOwes, isTrue);
    expect(detail.ledger.single.remainingDebt, 50);
    expect(detail.ledger.single.saleId, 9);
    expect(detail.typicalGoods, ['Cement', 'Nails']);
    expect(
      CustomerDetail.fromDetailJson({
        'customer': {'id': 4, 'name': 'B', 'typical_goods': 'nope'},
      }).typicalGoods,
      isEmpty,
    );

    final withPin = CustomerDetail.fromDetailJson({
      'customer': {
        'id': 5,
        'name': 'Pinned Duka',
        'latitude': -1.2921,
        'longitude': 36.8219,
        'location_accuracy': 12.5,
        'address': 'Near stage',
        'county': 'Nairobi',
      },
    });
    expect(withPin.hasLocationPing, isTrue);
    expect(withPin.latitude, closeTo(-1.2921, 0.0001));
    expect(withPin.longitude, closeTo(36.8219, 0.0001));
    expect(withPin.locationAccuracy, closeTo(12.5, 0.01));

    final byBalance = CustomerLedgerEntry.fromJson({
      'id': 2,
      'transaction_type': 'credit',
      'source_type': 'debt_settlement',
      'amount': '10',
      'balance_after': '-15.00',
      'receipt_image_url': '/media/debt_receipts/pay.jpg',
    });
    expect(byBalance.stillOwes, isTrue);
    expect(byBalance.remainingDebt, 15);
    expect(byBalance.receiptImageUrl, '/media/debt_receipts/pay.jpg');

    final cleared = CustomerLedgerEntry.fromJson({
      'id': 3,
      'transaction_type': 'credit',
      'source_type': 'debt_settlement',
      'amount': '10',
      'new_debt': '0',
      'balance_after': '0',
    });
    expect(cleared.stillOwes, isFalse);
    expect(cleared.remainingDebt, 0);
  });

  test('receive wallet payment success', () async {
    final api = apiWith(
      MockClient((request) async {
        expect(request.url.path, contains('/receive-wallet-payment/'));
        expect(request.headers['Idempotency-Key'], 'idem-1');
        final body = jsonDecode(request.body) as Map;
        expect(body['amount'], 40);
        expect(body['payment_method'], 'cash');
        expect(body['notes'], 'Something happened with duka');
        expect(body.containsKey('payer_name'), isFalse);
        expect(body.containsKey('payer_phone'), isFalse);
        return http.Response(
          jsonEncode({
            'wallet_balance': '-60.00',
            'transaction': {'id': 12},
          }),
          201,
        );
      }),
    );
    final result = await api.receiveWalletPayment(
      customerId: 3,
      amount: 40,
      paymentMethod: 'cash',
      notes: 'Something happened with duka',
      idempotencyKey: 'idem-1',
    );
    expect(result.getOrThrow().walletBalance, -60);
    expect(result.getOrThrow().transactionId, 12);
    expect(result.getOrThrow().pendingApproval, isFalse);
  });

  test('receive wallet payment sends till destination with mpesa code', () async {
    final api = apiWith(
      MockClient((request) async {
        final body = jsonDecode(request.body) as Map;
        expect(body['payment_method'], 'mpesa');
        expect(body['reference'], 'QHX7K2L9M1');
        expect(body['mpesa_destination'], 'till');
        expect(body['payer_name'], 'Mary');
        return http.Response(
          jsonEncode({
            'wallet_balance': '-20.00',
            'transaction': {'id': 44},
          }),
          200,
        );
      }),
    );
    final result = await api.receiveWalletPayment(
      customerId: 3,
      amount: 80,
      paymentMethod: 'mpesa',
      reference: 'QHX7K2L9M1',
      payerName: 'Mary',
      payerPhone: '0700111222',
      mpesaDestination: 'till',
      idempotencyKey: 'idem-till',
    );
    expect(result.getOrThrow().transactionId, 44);
  });

  test('receive wallet payment multipart includes receipt and past payment_date',
      () async {
    final jpeg = <int>[0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4, 5, 6];
    http.BaseRequest? captured;
    final client = _CapturingClient((request) async {
      captured = request;
      return http.Response(
        jsonEncode({
          'wallet_balance': '-20.00',
          'transaction': {
            'id': 55,
            'receipt_image_url': '/media/debt_receipts/x.jpg',
            'is_backdated': true,
          },
        }),
        201,
      );
    });
    final api = CustomersApi(
      ApiClient(
        env: const AppEnv(
          flavor: AppFlavor.dev,
          apiBaseUrl: 'http://example.com/api',
        ),
        tokenStore: tokens,
        httpClient: client,
      ),
    );
    final result = await api.receiveWalletPayment(
      customerId: 3,
      amount: 80,
      paymentMethod: 'mpesa',
      reference: 'QHX7K2L9M1',
      payerName: 'Mary',
      payerPhone: '0700111222',
      mpesaDestination: 'till',
      paymentDate: '2026-11-08',
      receiptImageBytes: jpeg,
      receiptFileName: 'mpesa_receipt.jpg',
      receiptContentType: 'image/jpeg',
      idempotencyKey: 'idem-receipt',
    );
    expect(result.getOrThrow().transactionId, 55);
    expect(captured, isA<http.MultipartRequest>());
    final multi = captured! as http.MultipartRequest;
    expect(multi.fields['payment_method'], 'mpesa');
    expect(multi.fields['reference'], 'QHX7K2L9M1');
    expect(multi.fields['payment_date'], '2026-11-08');
    expect(multi.fields['mpesa_destination'], 'till');
    expect(multi.headers['Idempotency-Key'], 'idem-receipt');
    expect(multi.files, hasLength(1));
    expect(multi.files.single.field, 'receipt_image');
    expect(multi.files.single.filename, 'mpesa_receipt.jpg');
  });

  test('receiveWalletPayment maps queued 202 as pending approval', () async {
    final api = apiWith(
      MockClient((request) async {
        return http.Response(
          jsonEncode({
            'wallet_balance': '-100.00',
            'message': 'queued',
            'pending_change': {'id': 4, 'action_type': 'debt_collection'},
          }),
          202,
        );
      }),
    );
    final result = await api.receiveWalletPayment(
      customerId: 3,
      amount: 40,
      paymentMethod: 'cash',
      idempotencyKey: 'idem-pending',
    );
    expect(result.getOrThrow().pendingApproval, isTrue);
    expect(result.getOrThrow().walletBalance, -100);
    expect(result.getOrThrow().message, 'queued');
  });

  test('create and update and settings nested', () async {
    var calls = 0;
    final api = apiWith(
      MockClient((request) async {
        calls++;
        if (request.method == 'POST') {
          return http.Response(jsonEncode({'id': 8, 'name': 'New'}), 201);
        }
        if (request.method == 'PUT' || request.method == 'PATCH') {
          return http.Response(jsonEncode({'id': 8, 'name': 'Updated'}), 200);
        }
        return http.Response(
          jsonEncode({
            'module': 'customers',
            'settings': {
              'enable_wallet_payment': {'value': false},
              'show_wallet_balance': {'value': true},
            },
          }),
          200,
        );
      }),
    );
    expect(
      (await api.create(const CustomerDraft(name: 'New'))).getOrThrow().id,
      8,
    );
    expect(
      const CustomerDraft(
        name: 'Wambua Hardware',
        ownerName: 'Jane',
        contactPerson: 'Ann',
        city: 'Nairobi',
        address: 'Next to the market',
        typicalGoods: ['Cement', '', 'Nails'],
      ).toJson(),
      {
        'name': 'Wambua Hardware',
        'phone': '',
        'owner_name': 'Jane',
        'contact_person': 'Ann',
        'city': 'Nairobi',
        'county': '',
        'sub_county': '',
        'ward': '',
        'address': 'Next to the market',
        'typical_goods': ['Cement', 'Nails'],
      },
    );
    expect(
      (await api.update(
        8,
        const CustomerDraft(name: 'Updated'),
      )).getOrThrow().name,
      'Updated',
    );
    final settings = (await api.loadSettings()).getOrThrow();
    expect(settings.enableWalletPayment, isFalse);
    expect(settings.showWalletBalance, isTrue);
    expect(calls, 3);
  });

  test('api errors surface message', () async {
    final api = apiWith(
      MockClient(
        (_) async => http.Response(jsonEncode({'error': 'Nope'}), 400),
      ),
    );
    final fail = await api.list();
    expect(fail.isFailure, isTrue);
    expect(
      fail.when(success: (_) => '', failure: (e, _) => e.toString()),
      'Nope',
    );
  });

  test('create surfaces field validation from the API', () async {
    final api = apiWith(
      MockClient(
        (_) async => http.Response(
          jsonEncode({
            'phone': [
              'This phone is already used by Wambua Hardware. '
                  'Open that duka instead of registering again.',
            ],
          }),
          400,
        ),
      ),
    );
    final fail = await api.create(const CustomerDraft(name: 'New Duka'));
    expect(fail.isFailure, isTrue);
    expect(
      fail.when(success: (_) => '', failure: (e, _) => e.toString()),
      contains('Phone: This phone is already used by Wambua Hardware'),
    );
  });

  test('create surfaces permission and server errors clearly', () async {
    final forbidden = await apiWith(
      MockClient((_) async => http.Response('<html>forbidden</html>', 403)),
    ).create(const CustomerDraft(name: 'Blocked'));
    expect(
      forbidden.when(success: (_) => '', failure: (e, _) => e.toString()),
      'You do not have permission to save this duka.',
    );

    final server = await apiWith(
      MockClient((_) async => http.Response('<html>boom</html>', 500)),
    ).create(const CustomerDraft(name: 'Boom'));
    expect(
      server.when(success: (_) => '', failure: (e, _) => e.toString()),
      'Server error while saving this duka. Try again in a moment.',
    );
  });

  test('receiveWalletPayment surfaces HTML errors as payment messages', () async {
    final forbidden = await apiWith(
      MockClient((_) async => http.Response('<html>forbidden</html>', 403)),
    ).receiveWalletPayment(
      customerId: 3,
      amount: 40,
      paymentMethod: 'cash',
      idempotencyKey: 'idem-forbidden',
    );
    expect(
      forbidden.when(success: (_) => '', failure: (e, _) => e.toString()),
      'You do not have permission to record this payment.',
    );

    final server = await apiWith(
      MockClient((_) async => http.Response('<html>boom</html>', 500)),
    ).receiveWalletPayment(
      customerId: 3,
      amount: 40,
      paymentMethod: 'cash',
      idempotencyKey: 'idem-boom',
    );
    expect(
      server.when(success: (_) => '', failure: (e, _) => e.toString()),
      'Server error while recording this payment. Try again in a moment.',
    );

    final tooLarge = await apiWith(
      MockClient((_) async => http.Response('<html>too large</html>', 413)),
    ).receiveWalletPayment(
      customerId: 3,
      amount: 40,
      paymentMethod: 'mpesa',
      reference: 'QHX7K2L9M1',
      receiptImageBytes: const [1, 2, 3],
      idempotencyKey: 'idem-413',
    );
    expect(
      tooLarge.when(success: (_) => '', failure: (e, _) => e.toString()),
      contains('Receipt photo is too large'),
    );
  });

  test('create retries without GPS when first attempt fails', () async {
    var calls = 0;
    Map<String, dynamic>? secondBody;
    final api = apiWith(
      MockClient((request) async {
        calls++;
        if (calls == 1) {
          return http.Response(
            jsonEncode({'error': 'Failed to create customer: site missing'}),
            400,
          );
        }
        secondBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'id': 9, 'name': 'Retry Duka'}), 201);
      }),
    );
    final result = await api.create(
      const CustomerDraft(
        name: 'Retry Duka',
        latitude: -1.29,
        longitude: 36.82,
        locationAccuracy: 10,
      ),
    );
    expect(result.getOrThrow().id, 9);
    expect(calls, 2);
    expect(secondBody!.containsKey('latitude'), isFalse);
    expect(secondBody!.containsKey('longitude'), isFalse);
  });
}
