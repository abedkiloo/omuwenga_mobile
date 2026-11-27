import 'dart:convert';

import 'package:completebyte_pos_mobile/app/providers.dart';
import 'package:completebyte_pos_mobile/app/routes.dart';
import 'package:completebyte_pos_mobile/core/env/app_env.dart';
import 'package:completebyte_pos_mobile/core/network/api_client.dart';
import 'package:completebyte_pos_mobile/core/secure/token_store.dart';
import 'package:completebyte_pos_mobile/features/auth/domain/auth_session.dart';
import 'package:completebyte_pos_mobile/features/auth/domain/permission_set.dart';
import 'package:completebyte_pos_mobile/features/auth/domain/persona.dart';
import 'package:completebyte_pos_mobile/features/auth/presentation/store_shell.dart';
import 'package:completebyte_pos_mobile/features/expenses/domain/expense.dart';
import 'package:completebyte_pos_mobile/features/expenses/presentation/expenses_list_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../auth/auth_fixtures.dart';

AuthSession _expenseUser({bool admin = false}) {
  return AuthSession(
    user: AuthUser(
      id: 3,
      username: admin ? 'admin' : 'mgr',
      firstName: 'Mo',
      isSuperuser: admin,
    ),
    profile: UserProfileSnapshot(
      role: admin ? 'admin' : 'manager',
      isSuperAdmin: admin,
      isAdmin: admin,
      isManager: !admin,
    ),
    permissions: PermissionSet(const [
      PermissionGrant(module: 'expenses', action: 'view'),
      PermissionGrant(module: 'expenses', action: 'create'),
      PermissionGrant(module: 'expenses', action: 'update'),
      PermissionGrant(module: 'expenses', action: 'delete'),
      PermissionGrant(module: 'customers', action: 'view'),
    ]),
    persona: admin ? AppPersona.admin : AppPersona.manager,
  );
}

List<Override> _overrides(AuthSession session) {
  final tokens = InMemoryTokenStore();
  var needsRedo = false;
  return [
    ...seedOverrides(session, tokens: tokens),
    apiClientProvider.overrideWith((ref) {
      return ApiClient(
        env: const AppEnv(
          flavor: AppFlavor.dev,
          apiBaseUrl: 'http://example.com/api',
        ),
        tokenStore: tokens,
        httpClient: MockClient((request) async {
          final path = request.url.path;
          needsRedo = needsRedo || path.contains('redo');
          if (path.contains('store-settings')) {
            return http.Response(
              jsonEncode({'maker_checker_enabled': false}),
              200,
            );
          }
          if (path.contains('expenses/categories')) {
            return http.Response(
              jsonEncode({
                'results': [
                  {
                    'id': 1,
                    'name': 'Rent',
                    'description': '',
                    'is_active': true,
                    'expense_count': 0,
                  },
                ],
              }),
              200,
            );
          }
          if (path.contains('expenses') && request.method == 'GET') {
            return http.Response(
              jsonEncode({
                'results': [
                  {
                    'id': 11,
                    'expense_number': 'EXP-1',
                    'amount': '2500.00',
                    'description': 'Shop rent',
                    'status': 'pending',
                    'category': 1,
                    'category_name': 'Rent',
                    'payment_method': 'mpesa',
                    'vendor': 'Landlord',
                    'receipt_number': '',
                    'expense_date': '2026-10-10',
                    'notes': '',
                    'needs_redo': needsRedo,
                    'created_by': 3,
                    'created_by_name': 'mgr',
                  },
                ],
              }),
              200,
            );
          }
          if (path.contains('/redo/')) {
            return http.Response(
              jsonEncode({
                'id': 11,
                'expense_number': 'EXP-1',
                'amount': '2500.00',
                'description': 'Shop rent',
                'status': 'pending',
                'needs_redo': true,
              }),
              200,
            );
          }
          if (path.contains('expenses') && request.method == 'POST') {
            return http.Response(
              jsonEncode({
                'id': 12,
                'expense_number': 'EXP-2',
                'amount': '100.00',
                'description': 'Airtime',
                'status': 'pending',
                'category': 1,
                'category_name': 'Rent',
                'payment_method': 'cash',
                'vendor': '',
                'receipt_number': '',
                'expense_date': '2026-10-10',
                'notes': '',
              }),
              201,
            );
          }
          return http.Response('{}', 404);
        }),
      );
    }),
  ];
}

void main() {
  test('expense parses list payload', () {
    final expense = Expense.fromJson({
      'id': 11,
      'expense_number': 'EXP-1',
      'amount': '2500.00',
      'description': 'Shop rent',
      'status': 'pending',
      'category': 1,
      'category_name': 'Rent',
      'payment_method': 'mpesa',
      'expense_date': '2026-10-10',
    });
    expect(expense.amount, 2500);
    expect(expense.isPending, isTrue);
    expect(expense.paymentLabel, 'M-PESA');
    expect(expense.needsRedo, isFalse);
  });

  test('expense redo mark is read from the payload', () {
    final expense = Expense.fromJson({
      'id': 4,
      'expense_number': 'EXP-4',
      'amount': '10.00',
      'description': 'Tea',
      'status': 'rejected',
      'needs_redo': true,
    });
    expect(expense.needsRedo, isTrue);
  });

  test('owner can edit rejected expenses with create or claim', () {
    final rejected = Expense.fromJson({
      'id': 7,
      'expense_number': 'EXP-7',
      'amount': '80.00',
      'description': 'Returned',
      'status': 'rejected',
      'created_by': 3,
      'is_claim': false,
    });
    expect(
      rejected.canUserEdit(
        makerCheckerEnabled: true,
        canUpdate: false,
        canCreate: true,
        canClaim: false,
        currentUserId: 3,
      ),
      isTrue,
    );
    expect(
      rejected.canUserEdit(
        makerCheckerEnabled: true,
        canUpdate: false,
        canCreate: true,
        canClaim: false,
        currentUserId: 9,
      ),
      isFalse,
    );

    final claim = Expense.fromJson({
      'id': 8,
      'expense_number': 'EXP-8',
      'amount': '20.00',
      'description': 'Fare',
      'status': 'rejected',
      'created_by': 4,
      'is_claim': true,
    });
    expect(
      claim.canUserEdit(
        makerCheckerEnabled: false,
        canUpdate: false,
        canCreate: false,
        canClaim: true,
        currentUserId: 4,
      ),
      isTrue,
    );
    expect(
      claim.canUserEdit(
        makerCheckerEnabled: false,
        canUpdate: false,
        canCreate: false,
        canClaim: true,
        currentUserId: 99,
      ),
      isFalse,
    );
  });

  test('a claim keeps the flag and drops a phone field', () {
    final expense = Expense.fromJson({
      'id': 8,
      'expense_number': 'EXP-8',
      'amount': '250.00',
      'description': 'Matatu fare',
      'status': 'pending',
      'is_claim': true,
      'phone': '0711555019',
    });
    expect(expense.isClaim, isTrue);
    expect(expense.description, 'Matatu fare');
    expect(expense.toString().contains('0711'), isFalse);
  });

  testWidgets('more menu shows Expenses when permitted', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final router = GoRouter(
      initialLocation: AppRoutes.home,
      routes: [
        ShellRoute(
          builder: (context, state, child) => StoreShellPage(child: child),
          routes: [
            GoRoute(
              path: AppRoutes.home,
              builder: (_, _) => const Text('home-body'),
            ),
            GoRoute(
              path: AppRoutes.expenses,
              builder: (_, _) => const ExpensesListPage(),
            ),
            GoRoute(
              path: AppRoutes.more,
              builder: (_, _) => const Text('more-body'),
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: _overrides(_expenseUser()),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    // Expenses lives in the More sheet (business tools), not the side drawer.
    await tester.tap(find.byKey(const Key('nav_more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('more_expenses')), findsOneWidget);
    await tester.tap(find.byKey(const Key('more_expenses')));
    await tester.pumpAndSettle();
    expect(find.text('Shop rent'), findsOneWidget);
    expect(find.byKey(const Key('expenses_add')), findsOneWidget);
  });

  testWidgets('admin can mark an expense to be redone', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final router = GoRouter(
      initialLocation: AppRoutes.expenses,
      routes: [
        GoRoute(
          path: AppRoutes.expenses,
          builder: (_, _) => const ExpensesListPage(),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: _overrides(_expenseUser(admin: true)),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expense_row_11')));
    await tester.pumpAndSettle();
    expect(find.text('Needs to be redone'), findsOneWidget);
    await tester.tap(find.byKey(const Key('expense_redo_11')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Needs redo'), findsOneWidget);
  });

  testWidgets('an employee can open a claim', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    String? posted;
    final tokens = InMemoryTokenStore();
    final session = AuthSession(
      user: const AuthUser(id: 4, username: 'ann', firstName: 'Ann'),
      profile: const UserProfileSnapshot(
        role: 'cashier',
        isSuperAdmin: false,
        isAdmin: false,
        isManager: false,
      ),
      permissions: PermissionSet(const [
        PermissionGrant(module: 'expenses', action: 'claim'),
      ]),
      persona: AppPersona.cashier,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...seedOverrides(session, tokens: tokens),
          apiClientProvider.overrideWith((ref) {
            return ApiClient(
              env: const AppEnv(
                flavor: AppFlavor.dev,
                apiBaseUrl: 'http://example.com/api',
              ),
              tokenStore: tokens,
              httpClient: MockClient((request) async {
                if (request.url.path.contains('claims')) {
                  posted = request.body;
                  return http.Response(
                    jsonEncode({
                      'id': 9,
                      'expense_number': 'EXP-9',
                      'amount': '250.00',
                      'description': 'Matatu fare',
                      'status': 'pending',
                      'is_claim': true,
                    }),
                    201,
                  );
                }
                if (request.method == 'GET' && request.url.path.contains('expenses')) {
                  return http.Response(jsonEncode({'results': []}), 200);
                }
                return http.Response('{}', 200);
              }),
            );
          }),
        ],
        child: const MaterialApp(home: ExpensesListPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('expenses_add')), findsNothing);
    await tester.tap(find.byKey(const Key('expenses_claim')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('expense_claim_amount')), '250.00');
    await tester.enterText(find.byKey(const Key('expense_claim_description')), 'Matatu fare');
    await tester.tap(find.byKey(const Key('expense_claim_send')));
    await tester.pumpAndSettle();
    expect(posted, contains('Matatu fare'));
    expect(posted!.contains('0711'), isFalse);
  });
}
