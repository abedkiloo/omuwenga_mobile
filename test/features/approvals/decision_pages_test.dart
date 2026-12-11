import 'dart:convert';

import 'package:completebyte_pos_mobile/app/providers.dart';
import 'package:completebyte_pos_mobile/core/env/app_env.dart';
import 'package:completebyte_pos_mobile/core/network/api_client.dart';
import 'package:completebyte_pos_mobile/core/secure/token_store.dart';
import 'package:completebyte_pos_mobile/features/approvals/domain/decision_row.dart';
import 'package:completebyte_pos_mobile/features/expenses/presentation/expense_decisions_page.dart';
import 'package:completebyte_pos_mobile/features/sales_history/presentation/sale_decisions_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Overrides the API client. Every request is recorded in [seen]; [respond]
/// builds the JSON body from the request URL.
List<Override> _apiOverrides(
  List<http.Request> seen, {
  required Object Function(Uri url) respond,
}) {
  final tokens = InMemoryTokenStore();
  return [
    apiClientProvider.overrideWith((ref) {
      return ApiClient(
        env: const AppEnv(
          flavor: AppFlavor.dev,
          apiBaseUrl: 'http://example.com/api',
        ),
        tokenStore: tokens,
        httpClient: MockClient((request) async {
          seen.add(request);
          return http.Response(jsonEncode(respond(request.url)), 200);
        }),
      );
    }),
  ];
}

void main() {
  testWidgets('Sale decisions opens on today and asks for sale actions only',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final seen = <http.Request>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: _apiOverrides(
          seen,
          respond: (_) => [
            {
              'id': 1,
              'status': 'approved',
              'action_type': 'sale_complete',
              'entity_repr': 'Sale S-9',
              'made_by_username': 'ann',
              'checked_by_username': 'mo',
              'reason': 'Paid in full',
              'checked_at': '2026-12-10T09:15:00Z',
            },
          ],
        ),
        child: const MaterialApp(home: SaleDecisionsPage()),
      ),
    );
    await tester.pumpAndSettle();

    final decisionCalls =
        seen.where((r) => r.url.path.contains('my-decisions')).toList();
    expect(decisionCalls, hasLength(1));
    final q = decisionCalls.single.url.queryParameters;
    final today = isoDay(DateTime.now());
    expect(q['date_from'], today);
    expect(q['date_to'], today);
    expect(q['action_type'], contains('sale_complete'));
    expect(q['action_type'], isNot(contains('debt_collection')));
    expect(q.containsKey('status'), isFalse);

    expect(find.byKey(const Key('decision_card')), findsOneWidget);
    expect(find.text('Sale · Sale S-9'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('decision_card')),
        matching: find.text('Approved'),
      ),
      findsOneWidget,
    );
    expect(find.text('Requested by ann · Decided by mo'), findsOneWidget);
    expect(find.text('Paid in full'), findsOneWidget);
  });

  testWidgets('Expense decisions merges approved and returned, newest first',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final seen = <http.Request>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: _apiOverrides(
          seen,
          respond: (url) {
            final status = url.queryParameters['status'];
            if (status == 'rejected') {
              return {
                'results': [
                  {
                    'id': 2,
                    'expense_number': 'EXP-2',
                    'description': 'Lunch',
                    'status': 'rejected',
                    'notes': '[Rejected by Mo] Too high',
                    'created_by_name': 'Ann',
                    'updated_at': '2026-12-10T12:00:00Z',
                  },
                ],
              };
            }
            return {
              'results': [
                {
                  'id': 1,
                  'expense_number': 'EXP-1',
                  'description': 'Fuel',
                  'status': 'approved',
                  'notes': '',
                  'created_by_name': 'Ann',
                  'approved_by_name': 'Mo',
                  'updated_at': '2026-12-10T11:00:00Z',
                },
              ],
            };
          },
        ),
        child: const MaterialApp(home: ExpenseDecisionsPage()),
      ),
    );
    await tester.pumpAndSettle();

    final expenseCalls =
        seen.where((r) => r.url.path.contains('expenses')).toList();
    expect(expenseCalls, hasLength(2));
    final statuses =
        expenseCalls.map((r) => r.url.queryParameters['status']).toSet();
    expect(statuses, {'approved', 'rejected'});
    final today = isoDay(DateTime.now());
    for (final call in expenseCalls) {
      expect(call.url.queryParameters['decided_from'], today);
      expect(call.url.queryParameters['decided_to'], today);
    }

    expect(find.byKey(const Key('decision_card')), findsNWidgets(2));
    expect(find.text('Expense · Lunch'), findsOneWidget);
    expect(find.text('Expense · Fuel'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('decision_card')).first,
        matching: find.text('Rejected'),
      ),
      findsOneWidget,
    );
    expect(
      find.text('Requested by Ann · Decided by Mo'),
      findsNWidgets(2),
    );

    final lunchY = tester.getTopLeft(find.text('Expense · Lunch')).dy;
    final fuelY = tester.getTopLeft(find.text('Expense · Fuel')).dy;
    expect(lunchY, lessThan(fuelY), reason: 'newest decision comes first');
  });
}
