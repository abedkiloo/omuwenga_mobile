import 'package:completebyte_pos_mobile/features/auth/domain/module_features.dart';
import 'package:completebyte_pos_mobile/features/auth/domain/permission_set.dart';
import 'package:completebyte_pos_mobile/features/auth/domain/persona.dart';
import 'package:completebyte_pos_mobile/features/field_loads/application/field_loads_controller.dart';
import 'package:completebyte_pos_mobile/features/field_loads/domain/field_load.dart';
import 'package:completebyte_pos_mobile/features/field_loads/presentation/field_loads_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _openLoad(WidgetTester tester, {int id = 4}) async {
  await tester.tap(find.byKey(Key('field_load_row_$id')));
  await tester.pumpAndSettle();
}


FieldLoadBook _book({
  required String status,
  bool canApprove = false,
  bool canIssue = false,
}) {
  return FieldLoadBook(
    canIssue: canIssue,
    canApprove: canApprove,
    loads: [
      FieldLoad(
        id: 4,
        status: status,
        agentName: 'Asha',
        expected: '750.00',
        collected: '750.00',
        lines: const [
          FieldLoadLine(
            id: 1,
            productId: 9,
            productName: 'Cups',
            taken: 40,
            sold: 15,
            returned: null,
            missing: null,
            stillOut: 25,
            available: 25,
            unitPrice: '150.00',
            wholesalePrice: '150.00',
            retailPrice: '150.00',
          ),
        ],
      ),
    ],
  );
}

class _ReadyLoads extends FieldLoadsController {
  _ReadyLoads(this.book);
  final FieldLoadBook book;

  @override
  FieldLoadsState build() => FieldLoadsState(book: book);
}

void main() {
  test('a load parses money, the gap, and a missing count', () {
    final book = FieldLoadBook.fromJson({
      'can_issue': false,
      'can_approve': true,
      'results': [
        {
          'id': 3,
          'status': 'pending_review',
          'agent_name': 'Asha',
          'money': {'expected': '100.00', 'collected': '40.00'},
          'lines': [
            {
              'id': 8,
              'product_id': 2,
              'product_name': 'Cups',
              'quantity_taken': 40,
              'quantity_sold': 15,
              'quantity_returned': 20,
              'quantity_missing': 5,
              'still_out': 5,
            },
          ],
        },
      ],
    });
    expect(book.canApprove, isTrue);
    expect(book.loads.single.lines.single.missing, 5);
    expect(book.loads.single.collected, '40.00');
    expect(
      fieldLoadSellBody(productId: 2, quantity: 1, amountPaid: '50', customerId: 7),
      {
        'product_id': 2,
        'quantity': 1,
        'customer_id': 7,
        'amount_paid': '50',
        'payment_method': 'cash',
        'client_channel': 'mobile',
      },
    );
    expect(
      fieldLoadSellLinesBody(
        lines: const [
          {'product_id': 2, 'quantity': 1},
          {'product_id': 3, 'quantity': 2},
        ],
        amountPaid: '150',
        customerId: 7,
      ),
      {
        'lines': [
          {'product_id': 2, 'quantity': 1},
          {'product_id': 3, 'quantity': 2},
        ],
        'customer_id': 7,
        'amount_paid': '150',
        'payment_method': 'cash',
        'client_channel': 'mobile',
      },
    );
    expect(
      fieldLoadSellLinesBody(
        lines: const [
          {'product_id': 2, 'quantity': 1},
        ],
        amountPaid: '99',
        customerId: 7,
        paymentMethod: 'credit',
      ),
      {
        'lines': [
          {'product_id': 2, 'quantity': 1},
        ],
        'customer_id': 7,
        'amount_paid': '0',
        'payment_method': 'debt',
        'client_channel': 'mobile',
      },
    );
    expect(fieldLoadPaymentIsDebt('credit'), isTrue);
    expect(fieldLoadPaymentIsDebt('debt'), isTrue);
    expect(fieldLoadPaymentIsDebt('cash'), isFalse);
    expect(fieldLoadMissing(taken: 20, sold: 10, returned: 8), 2);
    expect(fieldLoadMissing(taken: 20, sold: 10, returned: null), isNull);
    expect(
      fieldLoadIssueBody(
        agentId: 9,
        lines: const [
          {'product_id': 2, 'quantity': 4},
          {'product_id': 3, 'quantity': 1},
        ],
      ),
      {
        'agent_id': 9,
        'lines': [
          {'product_id': 2, 'quantity': 4},
          {'product_id': 3, 'quantity': 1},
        ],
      },
    );
  });

  test('unit: field-load sell lines may carry unit_price at or above catalog', () {
    expect(
      fieldLoadSellLinesBody(
        lines: const [
          {'product_id': 2, 'quantity': 1, 'unit_price': '65.00'},
          {'product_id': 3, 'quantity': 2, 'unit_price': '50.00'},
        ],
        amountPaid: '165',
        customerId: 7,
      ),
      {
        'lines': [
          {'product_id': 2, 'quantity': 1, 'unit_price': '65.00'},
          {'product_id': 3, 'quantity': 2, 'unit_price': '50.00'},
        ],
        'customer_id': 7,
        'amount_paid': '165',
        'payment_method': 'cash',
        'client_channel': 'mobile',
      },
    );
  });

  test('corrected: issue and sell bodies keep variant_id on load lines', () {
    expect(
      fieldLoadIssueBody(
        agentId: 3,
        lines: const [
          {'product_id': 22, 'variant_id': 55, 'quantity': 2},
        ],
      ),
      {
        'agent_id': 3,
        'lines': [
          {'product_id': 22, 'variant_id': 55, 'quantity': 2},
        ],
      },
    );
    expect(
      fieldLoadSellBody(
        productId: 22,
        variantId: 55,
        quantity: 1,
        amountPaid: '50',
        customerId: 7,
      ),
      {
        'product_id': 22,
        'variant_id': 55,
        'quantity': 1,
        'customer_id': 7,
        'amount_paid': '50',
        'payment_method': 'cash',
        'client_channel': 'mobile',
      },
    );
    final parsed = FieldLoadLine.fromJson({
      'id': 9,
      'product_id': 22,
      'variant_id': 55,
      'product_name': 'Field Shirt · L / Gold',
      'quantity_taken': 2,
      'quantity_sold': 0,
      'still_out': 2,
      'available': 2,
      'unit_price': '50.00',
    });
    expect(parsed.variantId, 55);
    expect(parsed.productId, 22);
  });

  test('unit: no-sales helpers match open vs closed loads', () {
    const empty = FieldLoad(
      id: 1,
      status: 'open',
      agentName: 'Asha',
      expected: '0.00',
      collected: '0.00',
      lines: [
        FieldLoadLine(
          id: 1,
          productId: 2,
          productName: 'Cups',
          taken: 10,
          sold: 0,
          returned: null,
          missing: null,
          stillOut: 10,
          available: 10,
        ),
      ],
    );
    expect(fieldLoadHasSales(empty), isFalse);
    expect(fieldLoadNoSalesLabel(empty), 'No sales yet on this load.');
    expect(
      fieldLoadNoSalesLabel(empty.copyWithClosed()),
      'No sales on this load.',
    );
  });

  test('unit: field_load_issue permission is separate from approve', () {
    final issuer = PermissionSet([
      const PermissionGrant(module: 'agents', action: 'field_load'),
      const PermissionGrant(module: 'agents', action: 'field_load_issue'),
    ]);
    expect(issuer.canViewFieldLoad, isTrue);
    expect(issuer.canIssueFieldLoad, isTrue);
    expect(issuer.canApproveFieldLoad, isFalse);
  });

  test('the feature flag and permission both have to be on', () {
    final allowed = PermissionSet([
      const PermissionGrant(module: 'agents', action: 'field_load'),
    ]);
    expect(
      sessionCanViewFieldLoads(permissions: allowed),
      isTrue,
    );
    expect(
      sessionCanViewFieldLoads(
        permissions: allowed,
        features: ModuleFeatures.fromEnabledModules({
          'sales': {
            'is_enabled': true,
            'features': {'field_load': false},
          },
        }),
      ),
      isFalse,
    );
    expect(
      sessionCanViewFieldLoads(permissions: PermissionSet(const [])),
      isFalse,
    );
  });

  testWidgets('an open load can record a sale and a return, not accept it', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fieldLoadsProvider.overrideWith(() => _ReadyLoads(_book(status: 'open'))),
        ],
        child: const MaterialApp(home: FieldLoadsPage()),
      ),
    );
    expect(find.byKey(const Key('field_load_filter_all')), findsOneWidget);
    expect(find.text('In the field'), findsWidgets);
    await _openLoad(tester);
    expect(find.text('Cups'), findsWidgets);
    expect(find.textContaining('Left: 25'), findsOneWidget);
    expect(find.byKey(const Key('field_load_lifecycle')), findsOneWidget);
    expect(find.text('Sell from this load'), findsOneWidget);
    expect(find.text("I'm returning to shop"), findsOneWidget);
    await tester.tap(find.text("I'm returning to shop"));
    await tester.pumpAndSettle();
    expect(find.text('Send return to manager'), findsOneWidget);
    expect(find.text('Approve reconciliation'), findsNothing);
    expect(find.textContaining('07'), findsNothing);
  });

  testWidgets('corrected: agent with canIssue can create when no load is out', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fieldLoadsProvider.overrideWith(
            () => _ReadyLoads(
              const FieldLoadBook(canIssue: true, canApprove: false, loads: []),
            ),
          ),
        ],
        child: const MaterialApp(home: FieldLoadsPage()),
      ),
    );
    expect(find.byKey(const Key('field_load_create')), findsOneWidget);
    expect(find.text('New field load'), findsOneWidget);
    expect(find.byKey(const Key('field_load_list_empty')), findsOneWidget);
    expect(find.textContaining('07'), findsNothing);
  });

  testWidgets('corrected: sent-back load shows revise for the issuer', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fieldLoadsProvider.overrideWith(
            () => _ReadyLoads(_book(status: 'issue_rejected', canIssue: true)),
          ),
        ],
        child: const MaterialApp(home: FieldLoadsPage()),
      ),
    );
    await _openLoad(tester);
    expect(find.byKey(const Key('field_load_revise')), findsOneWidget);
    expect(find.text('Correct and send again'), findsOneWidget);
    expect(find.text('Sell from this load'), findsNothing);
  });

  testWidgets('a manager can accept a load that is waiting', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fieldLoadsProvider.overrideWith(
            () => _ReadyLoads(_book(status: 'pending_review', canApprove: true)),
          ),
        ],
        child: const MaterialApp(home: FieldLoadsPage()),
      ),
    );
    expect(find.text('Return to check'), findsWidgets);
    await _openLoad(tester);
    expect(find.text('Stock accountability'), findsOneWidget);
    expect(find.text('Approve reconciliation'), findsOneWidget);
    expect(find.text('Send back to recount'), findsOneWidget);
    expect(find.byKey(const Key('field_load_send_back_return')), findsOneWidget);
    expect(find.text('Sell from this load'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a narrow phone keeps the sale on its own step', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fieldLoadsProvider.overrideWith(() => _ReadyLoads(_book(status: 'open'))),
        ],
        child: const MaterialApp(home: FieldLoadsPage()),
      ),
    );
    expect(tester.takeException(), isNull);
    await _openLoad(tester);
    expect(find.text('Sell from this load'), findsOneWidget);
    await tester.tap(find.text('Sell from this load'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('field_load_sale_customer')), findsOneWidget);
    expect(find.text('Who is buying?'), findsOneWidget);
    expect(find.textContaining('Choose the customer first'), findsOneWidget);
    expect(find.byKey(const Key('field_load_sale_goods')), findsNothing);
    expect(find.text('Save sale'), findsNothing);
    expect(find.text('In my bag'), findsNothing);
    await tester.tap(find.byKey(const Key('field_load_sale_continue_customer')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('field_load_sale_goods')), findsOneWidget);
    expect(find.text('What are they taking?'), findsOneWidget);
    expect(find.byKey(const Key('field_load_price_1')), findsOneWidget);
    expect(find.text('Continue to payment'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('field_load_price_1')), '100');
    await tester.enterText(find.byKey(const Key('field_load_qty_1')), '1');
    await tester.pump();
    expect(find.textContaining('KES 100'), findsWidgets);
    await tester.enterText(find.byKey(const Key('field_load_price_1')), '40');
    await tester.pump();
    await tester.tap(find.byKey(const Key('field_load_sale_continue')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('field_load_sale_goods')), findsOneWidget);
    expect(
      find.text('Unit price cannot be below wholesale (150).'),
      findsOneWidget,
    );
    await tester.enterText(find.byKey(const Key('field_load_price_1')), '150');
    await tester.pump();
    await tester.tap(find.byKey(const Key('field_load_sale_continue')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('field_load_sale_pay')), findsOneWidget);
    expect(find.text('Save sale'), findsOneWidget);
    expect(find.text('Debt'), findsOneWidget);
    expect(find.text('Credit'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('corrected: field sale starts with customer before products', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fieldLoadsProvider.overrideWith(() => _ReadyLoads(_book(status: 'open'))),
        ],
        child: const MaterialApp(home: FieldLoadsPage()),
      ),
    );
    await _openLoad(tester);
    await tester.tap(find.text('Sell from this load'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('field_load_sale_customer')), findsOneWidget);
    expect(find.byKey(const Key('field_load_sale_pick_customer')), findsOneWidget);
    expect(find.byKey(const Key('field_load_qty_1')), findsNothing);
    expect(find.text('Step 1 of 3'), findsOneWidget);
    await tester.tap(find.byKey(const Key('field_load_sale_continue_customer')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('field_load_sale_goods')), findsOneWidget);
    expect(find.text('Step 2 of 3'), findsOneWidget);
    expect(find.byKey(const Key('field_load_qty_1')), findsOneWidget);
    expect(find.byKey(const Key('field_load_price_1')), findsOneWidget);
    expect(find.textContaining('Wholesale'), findsWidgets);
  });

  testWidgets('corrected: open load with no sales shows empty-state copy', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fieldLoadsProvider.overrideWith(
            () => _ReadyLoads(
              FieldLoadBook(
                canIssue: false,
                canApprove: false,
                loads: [
                  FieldLoad(
                    id: 4,
                    status: 'open',
                    agentName: 'Asha',
                    expected: '0.00',
                    collected: '0.00',
                    unitsTaken: 10,
                    unitsSold: 0,
                    lines: const [
                      FieldLoadLine(
                        id: 1,
                        productId: 9,
                        productName: 'Cups',
                        taken: 10,
                        sold: 0,
                        returned: null,
                        missing: null,
                        stillOut: 10,
                        available: 10,
                        unitPrice: '150.00',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: FieldLoadsPage()),
      ),
    );
    await _openLoad(tester);
    expect(find.byKey(const Key('field_load_no_sales')), findsOneWidget);
    expect(find.text('No sales yet on this load.'), findsWidgets);
    expect(find.textContaining('07'), findsNothing);
  });

  testWidgets('security: debt sale requires a customer before save', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fieldLoadsProvider.overrideWith(() => _ReadyLoads(_book(status: 'open'))),
        ],
        child: const MaterialApp(home: FieldLoadsPage()),
      ),
    );
    await _openLoad(tester);
    await tester.tap(find.text('Sell from this load'));
    await tester.pumpAndSettle();
    // Walk-in through customer step, then products, then debt without a name.
    await tester.tap(find.byKey(const Key('field_load_sale_continue_customer')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('field_load_qty_1')), '1');
    await tester.pump();
    await tester.tap(find.byKey(const Key('field_load_sale_continue')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Debt'));
    await tester.pump();
    expect(find.text('Choose customer (required for debt)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('field_load_save')));
    await tester.pumpAndSettle();
    expect(find.text('Choose a customer for a debt sale.'), findsOneWidget);
    expect(find.byKey(const Key('field_load_sale_customer')), findsOneWidget);
    expect(find.textContaining('07'), findsNothing);
  });


  testWidgets('module: list filters and opens detail with lifecycle stepper', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fieldLoadsProvider.overrideWith(() => _ReadyLoads(_book(status: 'open'))),
        ],
        child: const MaterialApp(home: FieldLoadsPage()),
      ),
    );
    expect(find.text('Field loads'), findsOneWidget);
    expect(find.byKey(const Key('field_load_filter_open')), findsOneWidget);
    await tester.tap(find.byKey(const Key('field_load_filter_open')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('field_load_row_4')), findsOneWidget);
    await _openLoad(tester);
    expect(find.byKey(const Key('field_load_lifecycle')), findsOneWidget);
    expect(find.text('In my bag'), findsOneWidget);
    expect(find.text('Written'), findsOneWidget);
    expect(find.text('Count'), findsOneWidget);
    expect(find.text('Closed'), findsOneWidget);
    await tester.tap(find.byKey(const Key('field_load_back_list')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('field_load_row_4')), findsOneWidget);
  });

  test('unit: pending field-load sale parses waiting status', () {
    final sale = FieldLoadSale.fromJson({
      'id': 9,
      'sale_number': 'S-9',
      'total': '150.00',
      'amount_paid': '150.00',
      'payment_method': 'cash',
      'customer_name': 'Duka',
      'status': 'pending_approval',
    });
    expect(sale.isAwaitingApproval, isTrue);
    expect(sale.status, 'pending_approval');
  });
}

extension on FieldLoad {
  FieldLoad copyWithClosed() {
    return FieldLoad(
      id: id,
      status: 'accepted',
      agentName: agentName,
      expected: expected,
      collected: collected,
      lines: lines,
      sales: sales,
      unitsTaken: unitsTaken,
      unitsSold: unitsSold,
    );
  }
}
