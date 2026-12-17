import 'dart:convert';

import 'package:completebyte_pos_mobile/app/providers.dart';
import 'package:completebyte_pos_mobile/core/env/app_env.dart';
import 'package:completebyte_pos_mobile/core/network/api_client.dart';
import 'package:completebyte_pos_mobile/core/secure/token_store.dart';
import 'package:completebyte_pos_mobile/features/auth/domain/auth_session.dart';
import 'package:completebyte_pos_mobile/features/auth/domain/module_features.dart';
import 'package:completebyte_pos_mobile/features/auth/domain/permission_set.dart';
import 'package:completebyte_pos_mobile/features/auth/domain/persona.dart';
import 'package:completebyte_pos_mobile/features/leave/application/leave_controller.dart';
import 'package:completebyte_pos_mobile/features/leave/data/leave_api.dart';
import 'package:completebyte_pos_mobile/features/leave/domain/leave.dart';
import 'package:completebyte_pos_mobile/features/leave/presentation/leave_page.dart';
import 'package:completebyte_pos_mobile/features/leave/presentation/leave_settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../auth/auth_fixtures.dart';

ModuleFeatures _leaveFeatures() {
  return ModuleFeatures.fromEnabledModules({
    'employees': {
      'is_enabled': true,
      'features': {
        'leave_requests': {'is_enabled': true},
      },
    },
  });
}

AuthSession leaveStaffSession() {
  return AuthSession(
    user: const AuthUser(
      id: 9,
      username: 'mercy',
      firstName: 'Mercy',
      lastName: 'Njeri',
    ),
    profile: const UserProfileSnapshot(
      role: 'cashier',
      isSuperAdmin: false,
      isAdmin: false,
      isManager: false,
    ),
    permissions: PermissionSet(const [
      PermissionGrant(module: 'employees', action: 'leave_request'),
      PermissionGrant(module: 'pos', action: 'view'),
    ]),
    persona: AppPersona.cashier,
    features: _leaveFeatures(),
  );
}

AuthSession leaveManagerSession() {
  return AuthSession(
    user: const AuthUser(
      id: 2,
      username: 'manager',
      firstName: 'Mo',
      lastName: 'Lead',
    ),
    profile: const UserProfileSnapshot(
      role: 'manager',
      isSuperAdmin: false,
      isAdmin: false,
      isManager: true,
    ),
    permissions: PermissionSet(const [
      PermissionGrant(module: 'employees', action: 'leave_request'),
      PermissionGrant(module: 'employees', action: 'leave_approve'),
      PermissionGrant(module: 'pos', action: 'view'),
      PermissionGrant(module: 'sales', action: 'view'),
      PermissionGrant(module: 'sales', action: 'approve'),
    ]),
    persona: AppPersona.manager,
    features: _leaveFeatures(),
  );
}

AuthSession leaveAdminSession() {
  return AuthSession(
    user: const AuthUser(
      id: 1,
      username: 'admin',
      firstName: 'Ada',
      lastName: 'Admin',
    ),
    profile: const UserProfileSnapshot(
      role: 'admin',
      roleDisplay: 'Admin',
      isSuperAdmin: false,
      isAdmin: true,
      isManager: false,
    ),
    permissions: PermissionSet(const [
      PermissionGrant(module: 'employees', action: 'leave_request'),
      PermissionGrant(module: 'employees', action: 'leave_approve'),
      PermissionGrant(module: 'pos', action: 'view'),
      PermissionGrant(module: 'sales', action: 'view'),
      PermissionGrant(module: 'settings', action: 'view'),
    ]),
    persona: AppPersona.manager,
    features: _leaveFeatures(),
  );
}

Map<String, dynamic> _rowJson({
  int id = 4,
  int userId = 8,
  String status = 'pending',
  bool canDecide = true,
  String note = 'Fever',
  String decisionNote = '',
}) {
  return {
    'id': id,
    'user_id': userId,
    'kind': 'sick',
    'day': '2026-11-20',
    'note': note,
    'status': status,
    'requester_name': 'Asha',
    'decision_note': decisionNote,
    'decided_by_name': decisionNote.isEmpty ? '' : 'Mo Lead',
    'decided_at': decisionNote.isEmpty ? '' : '2026-11-19T10:00:00Z',
    'can_decide': canDecide,
  };
}

List<Override> _leaveOverrides(
  AuthSession session,
  MockClient client,
) {
  final tokens = InMemoryTokenStore();
  return [
    ...seedOverrides(session, tokens: tokens),
    apiClientProvider.overrideWith((ref) {
      return ApiClient(
        env: const AppEnv(
          flavor: AppFlavor.dev,
          apiBaseUrl: 'http://example.com/api',
        ),
        tokenStore: tokens,
        httpClient: client,
      );
    }),
  ];
}

void main() {
  test('LeaveRequest and allowance parse notes and status labels', () {
    final row = LeaveRequest.fromJson(_rowJson(
      status: 'approved',
      canDecide: false,
      decisionNote: 'Rest',
    ));
    expect(row.kindLabel, 'Sick leave');
    expect(row.statusLabel, 'Approved');
    expect(row.note, 'Fever');
    expect(row.decisionNote, 'Rest');
    expect(row.userId, 8);

    final allowance = LeaveAllowance.fromJson({
      'limit': 2,
      'used': 1,
      'remaining': 1,
      'custom': false,
      'month': '2026-11',
    });
    expect(allowance.remaining, 1);
    expect(allowance.month, '2026-11');

    final coverage = LeaveCoverageWeek.fromJson({
      'week_start': '2026-11-16',
      'week_end': '2026-11-22',
      'days': ['2026-11-16', '2026-11-20'],
      'staff': [
        {
          'user_id': 8,
          'name': 'Asha',
          'role': 'Cashier',
          'cells': {
            '2026-11-20': {
              'status': 'asked',
              'leave_id': 4,
              'kind': 'sick',
            },
          },
        },
      ],
    });
    expect(coverage.staff, hasLength(1));
    expect(coverage.staff.first.cells['2026-11-20']!.status, 'asked');
  });

  test('PermissionSet leave gates', () {
    expect(leaveStaffSession().permissions.canRequestLeave, isTrue);
    expect(leaveStaffSession().permissions.canApproveLeave, isFalse);
    expect(leaveManagerSession().permissions.canApproveLeave, isTrue);
    expect(leaveManagerSession().features.isLeaveRequestsEnabled, isTrue);
    expect(
      sessionIsAdminOrSuperAdmin(profile: leaveManagerSession().profile),
      isFalse,
    );
    expect(
      sessionIsAdminOrSuperAdmin(profile: leaveAdminSession().profile),
      isTrue,
    );
  });

  test('LeaveApi list create decide coverage and decline note error', () async {
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/leave-requests/') &&
          request.method == 'GET') {
        return http.Response(
          jsonEncode({
            'results': [_rowJson()],
            'allowance': {
              'limit': 1,
              'used': 0,
              'remaining': 1,
              'custom': false,
              'month': '2026-11',
            },
            'can_configure': true,
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path.endsWith('/leave-requests/') &&
          request.method == 'POST') {
        return http.Response(
          jsonEncode(_rowJson(id: 5, userId: 9, canDecide: false)),
          201,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path.contains('/decide/') && request.method == 'POST') {
        final body = jsonDecode(request.body) as Map;
        if (body['decision'] == 'rejected' &&
            ((body['note'] as String?) ?? '').trim().isEmpty) {
          return http.Response(
            jsonEncode({
              'note': ['Add a note to staff when you decline.'],
            }),
            400,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode(_rowJson(
            status: body['decision'] == 'approved' ? 'approved' : 'rejected',
            canDecide: false,
            decisionNote: (body['note'] as String?) ?? '',
          )),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path.contains('/leave-coverage/')) {
        return http.Response(
          jsonEncode({
            'week_start': '2026-11-16',
            'week_end': '2026-11-22',
            'days': ['2026-11-16', '2026-11-20'],
            'staff': <Object>[],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path.endsWith('/leave-allowance/')) {
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode({
              'shop_days': 1,
              'people': [
                {
                  'id': 8,
                  'name': 'Asha',
                  'monthly_leave_days': null,
                  'effective': 1,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({'shop_days': 2}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('not found', 404);
    });

    final api = LeaveApi(
      ApiClient(
        env: const AppEnv(
          flavor: AppFlavor.dev,
          apiBaseUrl: 'http://example.com/api',
        ),
        tokenStore: InMemoryTokenStore(),
        httpClient: client,
      ),
    );

    final list = await api.list();
    expect(list.isSuccess, isTrue);
    expect(list.getOrThrow().results, hasLength(1));

    final created = await api.create(
      kind: 'leave',
      day: '2026-11-21',
      note: 'Travel',
    );
    expect(created.isSuccess, isTrue);

    final declinedBlank = await api.decide(4, 'rejected', note: '  ');
    expect(declinedBlank.isFailure, isTrue);

    final approved = await api.decide(4, 'approved');
    expect(approved.isSuccess, isTrue);

    final coverage = await api.coverage(weekStart: '2026-11-16');
    expect(coverage.isSuccess, isTrue);

    final config = await api.allowanceConfig();
    expect(config.isSuccess, isTrue);
    expect(config.getOrThrow().shopDays, 1);

    final saved = await api.saveAllowance(monthlyLeaveDays: 2);
    expect(saved.isSuccess, isTrue);
  });

  test('LeaveController decide blocks blank decline locally', () async {
    final api = LeaveApi(
      ApiClient(
        env: const AppEnv(
          flavor: AppFlavor.dev,
          apiBaseUrl: 'http://example.com/api',
        ),
        tokenStore: InMemoryTokenStore(),
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      ),
    );
    final controller = LeaveController(api);
    final err = await controller.decide(4, 'rejected', note: '');
    expect(err, contains('note'));
  });

  testWidgets('My leave shows KPI and opens day detail with notes',
      (tester) async {
    final client = MockClient((request) async {
      return http.Response(
        jsonEncode({
          'results': [
            _rowJson(
              id: 7,
              userId: 9,
              status: 'approved',
              canDecide: false,
              note: 'Family travel upcountry.',
              decisionNote: 'Cover arranged with Grace.',
            ),
          ],
          'allowance': {
            'limit': 2,
            'used': 1,
            'remaining': 1,
            'custom': false,
            'month': '2026-12',
          },
          'can_configure': false,
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: _leaveOverrides(leaveStaffSession(), client),
        child: const MaterialApp(home: LeavePage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('leave_kpi_annual')), findsOneWidget);
    expect(find.textContaining('1 of 2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('leave_row_7')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('leave_day_detail')), findsOneWidget);
    expect(find.textContaining('Family travel'), findsWidgets);
    expect(find.textContaining('Cover arranged'), findsOneWidget);
  });

  testWidgets('Manager approvals require decline note', (tester) async {
    var decided = false;
    final client = MockClient((request) async {
      if (request.url.path.contains('/decide/')) {
        final body = jsonDecode(request.body) as Map;
        if (body['decision'] == 'rejected' &&
            ((body['note'] as String?) ?? '').trim().isEmpty) {
          return http.Response(
            jsonEncode({
              'note': ['Add a note to staff when you decline.'],
            }),
            400,
            headers: {'content-type': 'application/json'},
          );
        }
        decided = true;
        return http.Response(
          jsonEncode(_rowJson(
            status: 'rejected',
            canDecide: false,
            decisionNote: body['note'] as String? ?? '',
          )),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path.contains('/leave-coverage/')) {
        return http.Response(
          jsonEncode({
            'week_start': '2026-11-16',
            'week_end': '2026-11-22',
            'days': <String>[],
            'staff': <Object>[],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        jsonEncode({
          'results': [_rowJson()],
          'allowance': {
            'limit': 1,
            'used': 0,
            'remaining': 1,
            'custom': false,
            'month': '2026-11',
          },
          'can_configure': true,
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: _leaveOverrides(leaveManagerSession(), client),
        child: const MaterialApp(home: LeavePage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Leave approvals'), findsOneWidget);
    await tester.tap(find.byKey(const Key('leave_row_4')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('leave_day_detail')), findsOneWidget);

    await tester.tap(find.byKey(const Key('leave_decline')));
    await tester.pumpAndSettle();
    expect(decided, isFalse);
    expect(find.textContaining('Add a note'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('leave_decision_note')),
      'Need you in',
    );
    await tester.tap(find.byKey(const Key('leave_decline')));
    await tester.pumpAndSettle();
    expect(decided, isTrue);
  });

  testWidgets('manager cannot open leave settings', (tester) async {
    final client = MockClient((request) async {
      return http.Response('{}', 403, headers: {'content-type': 'application/json'});
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: _leaveOverrides(leaveManagerSession(), client),
        child: const MaterialApp(home: LeaveSettingsPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('leave_settings_shop')), findsNothing);
    expect(find.textContaining('Admin or Super Admin'), findsOneWidget);
  });

  testWidgets('Leave settings saves shop days without approve buttons',
      (tester) async {
    final client = MockClient((request) async {
      if (request.method == 'PATCH') {
        return http.Response(
          jsonEncode({'shop_days': 2}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        jsonEncode({
          'shop_days': 1,
          'people': [
            {
              'id': 8,
              'name': 'Asha',
              'monthly_leave_days': null,
              'effective': 1,
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: _leaveOverrides(leaveAdminSession(), client),
        child: const MaterialApp(home: LeaveSettingsPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('leave_settings_shop')), findsOneWidget);
    expect(find.text('Approve'), findsNothing);
    await tester.enterText(find.byKey(const Key('leave_shop_days')), '2');
    await tester.tap(find.byKey(const Key('leave_save_shop')));
    await tester.pumpAndSettle();
    expect(find.textContaining('saved'), findsOneWidget);
  });
}
