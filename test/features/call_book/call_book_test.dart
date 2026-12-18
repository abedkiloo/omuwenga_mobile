import 'dart:convert';

import 'package:completebyte_pos_mobile/core/env/app_env.dart';
import 'package:completebyte_pos_mobile/core/network/api_client.dart';
import 'package:completebyte_pos_mobile/core/secure/token_store.dart';
import 'package:completebyte_pos_mobile/core/result/result.dart';
import 'package:completebyte_pos_mobile/features/auth/domain/module_features.dart';
import 'package:completebyte_pos_mobile/features/auth/domain/permission_set.dart';
import 'package:completebyte_pos_mobile/features/auth/domain/persona.dart';
import 'package:completebyte_pos_mobile/features/call_book/application/call_book_controller.dart';
import 'package:completebyte_pos_mobile/features/call_book/data/call_book_api.dart';
import 'package:completebyte_pos_mobile/features/call_book/domain/call_book.dart';
import 'package:completebyte_pos_mobile/features/call_book/presentation/call_book_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Counties, sub-counties, and wards the place-filter fake offers.
const _places = [
  CallBookLocation(
    county: 'Nairobi',
    subCounties: ['Starehe', 'Westlands'],
    wardsBySubCounty: {
      'Starehe': ['Landimawe'],
      'Westlands': ['Kangemi', 'Parklands'],
    },
  ),
  CallBookLocation(
    county: 'Kiambu',
    subCounties: ['Kiambu Town'],
    wardsBySubCounty: {'Kiambu Town': ['Ndumberi']},
  ),
];

CallBookPageData _page({
  required List<CallBookRow> rows,
  int count = 1,
  int page = 1,
  int weekday = 0,
  List<CallBookLocation> locations = const [],
}) {
  return CallBookPageData(
    summary: CallBookSummary(
      isCallDay: true,
      weekday: weekday,
      callable: 2,
      called: 1,
      notCalled: 1,
      days: const [
        CallDayCount(
          weekday: 0,
          callable: 2,
          called: 1,
          notCalled: 1,
          subCounties: ['Starehe'],
        ),
        CallDayCount(weekday: 1, callable: 0, called: 0, notCalled: 0),
      ],
    ),
    count: count,
    page: page,
    pageSize: kCallBookPageSize,
    results: rows,
    locations: locations,
  );
}

CallBookRow _row({
  required int id,
  required String name,
  bool called = false,
  bool due = false,
  String heldBy = '',
  bool heldByMe = false,
}) {
  return CallBookRow(
    customerId: id,
    name: name,
    phone: '071800000$id',
    county: 'Nairobi',
    subCounty: 'Starehe',
    ward: 'Landimawe',
    weekday: 0,
    calledThisWeek: called,
    callLaterDue: due,
    previousSummary: '',
    requestSummary: called ? 'Existing note' : '',
    outcome: called ? 'called' : '',
    heldBy: heldBy,
    heldByMe: heldByMe,
  );
}

class _FakeApi extends CallBookApi {
  _FakeApi()
      : super(
          ApiClient(
            env: const AppEnv(
              flavor: AppFlavor.dev,
              apiBaseUrl: 'http://example.com/api',
            ),
            tokenStore: InMemoryTokenStore(),
            httpClient: MockClient((request) async => http.Response('{}', 200)),
          ),
        );

  bool saved = false;

  String lastSearch = '';

  String lastCounty = '';
  String lastSubCounty = '';
  String lastWard = '';

  @override
  Future<Result<CallBookPageData>> fetch({
    required int weekday,
    int page = 1,
    int pageSize = kCallBookPageSize,
    String search = '',
    String county = '',
    String subCounty = '',
    String ward = '',
  }) async {
    lastSearch = search;
    lastCounty = county;
    lastSubCounty = subCounty;
    lastWard = ward;
    if (search.trim().isNotEmpty) {
      return Success(_page(rows: [_row(id: 2, name: 'Called Shop', called: true)]));
    }
    if (saved) {
      return Success(_page(rows: const [], count: 0));
    }
    if (page == 2) {
      return Success(_page(
        rows: [_row(id: 50, name: 'Page Two Shop')],
        count: 25,
        page: 2,
      ));
    }
    return Success(_page(
      rows: [
        _row(id: 1, name: 'Not Called Shop'),
        _row(id: 2, name: 'Called Shop', called: true),
      ],
      count: 25,
    ));
  }

  @override
  Future<Result<bool>> mark({
    required int customerId,
    required String outcome,
    String summary = '',
    String followUpOn = '',
    String followUpTime = '',
  }) async {
    saved = true;
    return const Success(true);
  }

  @override
  Future<Result<bool>> hold(int customerId) async => const Success(true);

  @override
  Future<Result<CallDayLog>> dayLog({
    String date = '',
    int page = 1,
    int pageSize = 50,
  }) async {
    return Success(
      CallDayLog(
        day: date.isEmpty ? '2026-11-25' : date,
        count: 1,
        page: 1,
        pageSize: 50,
        callers: const ['Ada'],
        results: const [
          CallDayLogEntry(
            customerId: 3,
            name: 'Called Shop',
            calledBy: 'Ada',
            outcome: 'called',
            calledAt: '2026-11-25T09:15:00+03:00',
          ),
        ],
      ),
    );
  }
}

class _BlockedApi extends _FakeApi {
  @override
  Future<Result<CallBookPageData>> fetch({
    required int weekday,
    int page = 1,
    int pageSize = kCallBookPageSize,
    String search = '',
    String county = '',
    String subCounty = '',
    String ward = '',
  }) async {
    return Success(_page(rows: [
      _row(id: 9, name: 'Held Shop', heldBy: 'Mercy'),
    ]));
  }
}

/// Place-filter fake: records each request and answers with places.
///
/// Without a county, sub-county, or ward it returns the day list. With one,
/// it returns both called and not-called customers from different weekdays.
class _PlaceApi extends _FakeApi {
  final List<String> placeCalls = [];

  @override
  Future<Result<CallBookPageData>> fetch({
    required int weekday,
    int page = 1,
    int pageSize = kCallBookPageSize,
    String search = '',
    String county = '',
    String subCounty = '',
    String ward = '',
  }) async {
    placeCalls.add('$county|$subCounty|$ward|$page|$weekday');
    lastCounty = county;
    lastSubCounty = subCounty;
    lastWard = ward;
    final inPlace = county.isNotEmpty || subCounty.isNotEmpty || ward.isNotEmpty;
    if (!inPlace) {
      return Success(_page(
        rows: [_row(id: 1, name: 'Not Called Shop')],
        count: 1,
        locations: _places,
      ));
    }
    return Success(_page(
      rows: [
        _row(id: 21, name: 'Westlands Shop'),
        _row(id: 22, name: 'Called Westlands Shop', called: true),
      ],
      count: 2,
      locations: _places,
    ));
  }
}

void main() {
  test('unit: day plan ticker shows called vs not called', () {
    const day = CallDayCount(
      weekday: 0,
      callable: 5,
      called: 2,
      notCalled: 3,
    );
    expect(callDayPlanTicker(day), '2 called · 3 not called');
    expect(
      callDayPlanTicker(day, includeCallable: true),
      '2 called · 3 not called · 5 on plan',
    );
    expect(callDayPlanTicker(null), '');
  });

  test('unit: summary parses called_today for calendar-day volume', () {
    final summary = CallBookSummary.fromJson({
      'is_call_day': true,
      'weekday': 0,
      'callable': 10,
      'called': 4,
      'not_called': 6,
      'called_today': 7,
      'days': const [],
    });
    expect(summary.calledToday, 7);
  });

  test('corrected: called_today stays separate from plan called', () {
    final summary = CallBookSummary.fromJson({
      'is_call_day': true,
      'weekday': 0,
      'callable': 2,
      'called': 1,
      'not_called': 1,
      'called_today': 3,
      'days': [
        {
          'weekday': 0,
          'callable': 2,
          'called': 1,
          'not_called': 1,
        },
      ],
    });
    expect(summary.calledToday, 3);
    expect(callDayPlanCounts(summary, 0)?.called, 1);
  });

  test('corrected: called_on_day drives ticker like day-log count', () {
    final summary = CallBookSummary.fromJson({
      'is_call_day': true,
      'weekday': 0,
      'callable': 2,
      'called': 1,
      'not_called': 1,
      'called_today': 3,
      'days': [
        {
          'weekday': 0,
          'callable': 2,
          'called': 1,
          'not_called': 1,
          'called_on_day': 3,
        },
      ],
    });
    final monday = callDayPlanCounts(summary, 0);
    expect(monday?.called, 1);
    expect(monday?.calledOnDay, 3);
    expect(callDayRecordedCount(monday), 3);
    expect(callDayPlanTicker(monday), '3 called · 1 not called');
  });

  test('corrected: ticker never includes a phone number', () {
    final line = callDayPlanTicker(
      const CallDayCount(weekday: 0, callable: 2, called: 1, notCalled: 1),
      includeCallable: true,
    );
    expect(line.contains('07'), isFalse);
    expect(line.toLowerCase().contains('phone'), isFalse);
  });

  test('stress: day ticker stays stable across many weekdays', () {
    for (var i = 0; i < 250; i++) {
      final day = CallDayCount(
        weekday: i % 5,
        callable: i + 1,
        called: i,
        notCalled: 1,
      );
      expect(callDayPlanTicker(day), '$i called · 1 not called');
    }
  });

  test('unit: recorded rows keep this week note fields for updates', () {
    final row = CallBookRow.fromJson({
      'customer_id': 11,
      'name': 'Update Note Shop',
      'called_this_week': true,
      'outcome': 'called',
      'request_summary': 'Wants webbing',
      'previous_summary': 'Old week',
      'follow_up_on': '2026-11-20',
      'follow_up_at': '2026-11-20T14:30:00+03:00',
    });
    expect(row.calledThisWeek, isTrue);
    expect(row.requestSummary, 'Wants webbing');
    expect(row.outcome, 'called');
    expect(row.followUpOn, '2026-11-20');
    expect(row.followUpAt, '2026-11-20T14:30:00+03:00');
    expect(row.previousSummary, 'Old week');
  });

  test('a customer held by someone else is blocked', () {
    final row = CallBookRow.fromJson({
      'customer_id': 4,
      'name': 'Held Shop',
      'hold': {'held_by': 'Mercy', 'held_by_me': false, 'day_claim': true},
      'missed_last_week': true,
      'caller_changed': true,
      'callers_this_week': [
        {'called_by': 'Ada'},
      ],
      'callers_last_week': [
        {'called_by': 'Ben'},
      ],
    });
    expect(row.blockedForMe, isTrue);
    expect(row.heldBy, 'Mercy');
    expect(row.dayClaim, isTrue);
    expect(row.missedLastWeek, isTrue);
    expect(
      dayClaimBlockedLine(heldBy: row.heldBy, heldByMe: false),
      'Mercy claimed this customer for today. Only one person can call them today.',
    );
    expect(callerChangedLine(row), 'This week: Ada. Last week: Ben.');
    final info = CallBookRow.fromJson({
      'customer_id': 8,
      'name': 'Info Shop',
      'owner_name': 'Asha',
      'typical_goods': ['Zippers'],
      'last_purchased_at': '2026-11-01T10:00:00+03:00',
    });
    expect(info.ownerName, 'Asha');
    expect(info.typicalGoods, ['Zippers']);
    final mine = CallBookRow.fromJson({
      'customer_id': 5,
      'name': 'Mine',
      'hold': {'held_by': 'Ann', 'held_by_me': true},
    });
    expect(mine.blockedForMe, isFalse);
  });

  test('unit: day log parses callers without phones', () {
    final log = CallDayLog.fromJson({
      'day': '2026-11-24',
      'count': 1,
      'page': 1,
      'page_size': 50,
      'callers': ['Ada', 'Ben'],
      'results': [
        {
          'customer_id': 9,
          'name': 'Market Stall',
          'called_by': 'Ada',
          'outcome': 'called',
          'request_summary': 'Wants cups',
          'called_at': '2026-11-24T10:00:00+03:00',
        },
      ],
    });
    expect(log.callers, ['Ada', 'Ben']);
    expect(log.results.single.calledBy, 'Ada');
    expect(callOutcomeLabel('ask_later'), 'Call later');
    expect(jsonEncode(log.callers).contains('07'), isFalse);
  });

  test('stress: claim and caller helpers stay stable', () {
    for (var i = 0; i < 200; i++) {
      final name = 'Staff$i';
      expect(
        dayClaimBlockedLine(heldBy: name, heldByMe: false),
        contains('claimed this customer for today'),
      );
      expect(dayClaimBlockedLine(heldBy: name, heldByMe: true), '');
      final line = callerNamesLine(List.filled((i % 8) + 1, name));
      expect(line.contains('0718'), isFalse);
      expect(line.toLowerCase().contains('phone'), isFalse);
    }
  });

  test('security: day claim and day log never embed phones', () {
    final line = dayClaimBlockedLine(heldBy: 'Mercy', heldByMe: false);
    expect(line.contains('0718'), isFalse);
    expect(line.toLowerCase().contains('phone'), isFalse);
    final log = CallDayLog.fromJson({
      'day': '2026-11-24',
      'count': 0,
      'page': 1,
      'page_size': 50,
      'callers': ['Ada'],
      'results': [],
    });
    expect(log.callers.join(',').contains('07'), isFalse);
  });

  test('a recorded customer stays off the working list', () {
    final rows = visibleCallRows([
      _row(id: 1, name: 'Not Called Shop'),
      _row(id: 2, name: 'Called Shop', called: true),
      _row(id: 3, name: 'Due Shop', called: true, due: true),
    ]);
    expect(rows.map((row) => row.name), ['Not Called Shop', 'Due Shop']);
  });

  test('the book request asks for the uncalled page of ten', () async {
    Uri? seen;
    final tokens = InMemoryTokenStore();
    await tokens.writeTokens(access: 'a', refresh: 'r');
    final api = CallBookApi(
      ApiClient(
        env: const AppEnv(flavor: AppFlavor.dev, apiBaseUrl: 'http://example.com/api'),
        tokenStore: tokens,
        httpClient: MockClient((request) async {
          seen = request.url;
          if (request.url.path.endsWith('/mark/')) {
            return http.Response(
              jsonEncode({'error': 'Could not save this call.'}),
              400,
            );
          }
          return http.Response(
            jsonEncode({
              'summary': {
                'is_call_day': true,
                'weekday': 0,
                'callable': 1,
                'called': 0,
                'not_called': 1,
                'days': [],
              },
              'count': 1,
              'page': 1,
              'page_size': 10,
              'results': [],
            }),
            200,
          );
        }),
      ),
    );
    final page = await api.fetch(weekday: 0, page: 1);
    expect(page.isSuccess, isTrue);
    expect(seen!.queryParameters['status'], 'not_called');
    expect(seen!.queryParameters['page_size'], '10');
    expect(seen!.queryParameters['weekday'], '0');
    expect(seen!.queryParameters.containsKey('search'), isFalse);
    final found = await api.fetch(weekday: 0, search: 'Javala');
    expect(found.isSuccess, isTrue);
    expect(seen!.queryParameters['search'], 'Javala');
    final failed = await api.mark(customerId: 4, outcome: 'called');
    expect(failed.isFailure, isTrue);
    expect('${(failed as Failure).error}', 'Could not save this call.');
    expect('${(failed as Failure).error}'.contains('0718'), isFalse);
  });

  test('field sales and a switched-off feature cannot open the call centre', () {
    final grants = PermissionSet([
      const PermissionGrant(module: 'customers', action: 'call_book'),
    ]);
    const staff = UserProfileSnapshot(
      role: 'sales',
      isSuperAdmin: false,
      isAdmin: false,
      isManager: false,
      roleDisplay: 'Sales',
    );
    const field = UserProfileSnapshot(
      role: 'field_sales',
      isSuperAdmin: false,
      isAdmin: false,
      isManager: false,
      roleDisplay: 'Field Sales',
    );
    expect(
      sessionCanUseCallBook(permissions: grants, profile: staff),
      isTrue,
    );
    expect(
      sessionCanUseCallBook(permissions: grants, profile: field),
      isFalse,
    );
    expect(
      sessionCanUseCallBook(
        permissions: grants,
        profile: staff,
        features: ModuleFeatures.fromEnabledModules({
          'customers': {
            'is_enabled': true,
            'features': {'call_book': false},
          },
        }),
      ),
      isFalse,
    );
  });

  testWidgets('pages the list and clears a customer after the call is saved', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [callBookApiProvider.overrideWithValue(_FakeApi())],
        child: const MaterialApp(home: CallBookPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Not Called Shop'), findsOneWidget);
    expect(find.text('Monday · Starehe'), findsOneWidget);
    expect(find.byKey(const Key('call_book_summary')), findsOneWidget);
    expect(
      find.text('1 called · 1 not called · 2 on plan · 0 recorded today'),
      findsOneWidget,
    );
    expect(find.text('Called Shop'), findsNothing);
    expect(find.text('Page 1 of 3'), findsOneWidget);
    await tester.tap(find.byKey(const Key('call_next_page')));
    await tester.pumpAndSettle();
    expect(find.text('Page Two Shop'), findsOneWidget);

    await tester.tap(find.byKey(const Key('call_previous_page')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('call_customer_1')));
    await tester.tap(find.byKey(const Key('call_customer_1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('call_save')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('call_save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('call_save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('call_customer_1')), findsNothing);
    expect(find.textContaining('already has a result'), findsOneWidget);
  });

  testWidgets('search keeps a customer who was already called', (tester) async {
    final api = _FakeApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [callBookApiProvider.overrideWithValue(api)],
        child: const MaterialApp(home: CallBookPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('call_book_search')), 'Called');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(api.lastSearch, 'Called');
    expect(find.text('Called Shop'), findsOneWidget);
    expect(find.textContaining('0718'), findsNothing);
  });

  testWidgets('a customer someone else has cannot be opened', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [callBookApiProvider.overrideWithValue(_BlockedApi())],
        child: const MaterialApp(home: CallBookPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Mercy claimed this customer for today'),
      findsOneWidget,
    );
    expect(find.text('Blocked'), findsOneWidget);
    await tester.tap(find.byKey(const Key('call_customer_9')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('call_save')), findsNothing);
    expect(find.textContaining('0718'), findsNothing);
  });

  testWidgets('integration: who called tab loads the day log without phones', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [callBookApiProvider.overrideWithValue(_FakeApi())],
        child: const MaterialApp(home: CallBookPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('call_tab_day_log')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('call_day_log')), findsOneWidget);
    expect(find.textContaining('Callers that day: Ada'), findsOneWidget);
    expect(find.text('Called Shop'), findsOneWidget);
    expect(find.textContaining('0718'), findsNothing);
  });

  testWidgets('module: day log request hits the shared day-log endpoint', (tester) async {
    Uri? seen;
    final tokens = InMemoryTokenStore();
    await tokens.writeTokens(access: 'a', refresh: 'r');
    final api = CallBookApi(
      ApiClient(
        env: const AppEnv(flavor: AppFlavor.dev, apiBaseUrl: 'http://example.com/api'),
        tokenStore: tokens,
        httpClient: MockClient((request) async {
          seen = request.url;
          return http.Response(
            jsonEncode({
              'day': '2026-11-25',
              'count': 0,
              'page': 1,
              'page_size': 50,
              'callers': [],
              'results': [],
            }),
            200,
          );
        }),
      ),
    );
    final log = await api.dayLog(date: '2026-11-25');
    expect(log.isSuccess, isTrue);
    expect(seen!.path, contains('call-book/day-log'));
    expect(seen!.queryParameters['date'], '2026-11-25');
  });

  test('corrected: hold then mark posts save after calling', () async {
    final seen = <String>[];
    final tokens = InMemoryTokenStore();
    await tokens.writeTokens(access: 'a', refresh: 'r');
    final api = CallBookApi(
      ApiClient(
        env: const AppEnv(flavor: AppFlavor.dev, apiBaseUrl: 'http://example.com/api'),
        tokenStore: tokens,
        httpClient: MockClient((request) async {
          seen.add('${request.method} ${request.url.path}');
          if (request.url.path.contains('/hold/')) {
            return http.Response(
              jsonEncode({'day_claim': true, 'expires_at': '2026-11-26T23:59:59+03:00'}),
              200,
            );
          }
          return http.Response(
            jsonEncode({'called_this_week': true, 'updated': false, 'outcome': 'called'}),
            200,
          );
        }),
      ),
    );
    final held = await api.hold(22);
    final marked = await api.mark(
      customerId: 22,
      outcome: 'called',
      summary: 'Called her informed her about the arrival of vecro in two weeks time',
    );
    expect(held.isSuccess, isTrue);
    expect(marked.isSuccess, isTrue);
    expect(seen.any((row) => row.contains('/hold/')), isTrue);
    expect(seen.any((row) => row.contains('/mark/')), isTrue);
  });

  test('security: hold error body does not invent a phone number', () async {
    final tokens = InMemoryTokenStore();
    await tokens.writeTokens(access: 'a', refresh: 'r');
    final api = CallBookApi(
      ApiClient(
        env: const AppEnv(flavor: AppFlavor.dev, apiBaseUrl: 'http://example.com/api'),
        tokenStore: tokens,
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({'error': 'Could not reserve this customer. Please try again.'}),
            500,
          );
        }),
      ),
    );
    final failed = await api.hold(9);
    expect(failed.isFailure, isTrue);
    expect('${(failed as Failure).error}', isNot(contains('0718')));
    expect('${(failed as Failure).error}', contains('Could not reserve'));
  });

  test('stress: many mark attempts stay successful for empty notes', () async {
    var marks = 0;
    final tokens = InMemoryTokenStore();
    await tokens.writeTokens(access: 'a', refresh: 'r');
    final api = CallBookApi(
      ApiClient(
        env: const AppEnv(flavor: AppFlavor.dev, apiBaseUrl: 'http://example.com/api'),
        tokenStore: tokens,
        httpClient: MockClient((request) async {
          marks += 1;
          return http.Response(
            jsonEncode({'called_this_week': true, 'updated': marks > 1, 'outcome': 'unreachable'}),
            200,
          );
        }),
      ),
    );
    for (var i = 0; i < 40; i++) {
      final result = await api.mark(customerId: 3, outcome: 'unreachable', summary: '');
      expect(result.isSuccess, isTrue);
    }
    expect(marks, 40);
  });

  test('unit: place filter parses counties and drops blank ones', () {
    final book = CallBookPageData.fromJson({
      'results': [],
      'count': 0,
      'locations': [
        {'county': 'Nairobi', 'sub_counties': ['Westlands', '  ', 'Kasarani']},
        {'county': '   ', 'sub_counties': ['Ghost']},
        {'county': 'Kiambu'},
      ],
    });
    expect(book.locations.map((item) => item.county), ['Nairobi', 'Kiambu']);
    expect(book.locations.first.subCounties, ['Westlands', 'Kasarani']);
    expect(book.locations.last.subCounties, isEmpty);
  });

  test('unit: sub-counties and place label follow the chosen county', () {
    expect(subCountiesFor(_places, 'nairobi'), ['Starehe', 'Westlands']);
    expect(subCountiesFor(_places, 'KIAMBU'), ['Kiambu Town']);
    expect(subCountiesFor(_places, ''), isEmpty);
    expect(subCountiesFor(_places, 'Mombasa'), isEmpty);
    expect(callPlaceLabel('Nairobi', 'Westlands'), 'Nairobi · Westlands');
    expect(callPlaceLabel('Nairobi'), 'Nairobi');
    expect(callPlaceLabel('', ''), '');
  });

  test('security: place names are clipped and carry no phone field', () {
    final location = CallBookLocation.fromJson({
      'county': 'N' * 150,
      'sub_counties': ['S' * 150],
      'phone': '0718100001',
    });
    expect(location.county.length, 100);
    expect(location.subCounties.single.length, 100);
    expect(jsonEncode(location.subCounties).contains('0718'), isFalse);
  });

  test('stress: a hundred and fifty places are capped at one hundred', () {
    final book = CallBookPageData.fromJson({
      'results': [],
      'count': 0,
      'locations': [
        for (var i = 0; i < 150; i++)
          {
            'county': 'County $i',
            'sub_counties': [for (var j = 0; j < 150; j++) 'Sub $j'],
          },
      ],
    });
    expect(book.locations.length, 100);
    expect(book.locations.first.subCounties.length, 100);
  });

  test('unit: place query sends county and sub-county, encoded', () async {
    Uri? seen;
    final tokens = InMemoryTokenStore();
    await tokens.writeTokens(access: 'a', refresh: 'r');
    final api = CallBookApi(
      ApiClient(
        env: const AppEnv(flavor: AppFlavor.dev, apiBaseUrl: 'http://example.com/api'),
        tokenStore: tokens,
        httpClient: MockClient((request) async {
          seen = request.url;
          return http.Response(jsonEncode({'results': [], 'count': 0}), 200);
        }),
      ),
    );
    final result = await api.fetch(
      weekday: 3,
      county: 'Nairobi',
      subCounty: 'Westlands & Co',
    );
    expect(result.isSuccess, isTrue);
    expect(seen!.queryParameters['county'], 'Nairobi');
    expect(seen!.queryParameters['sub_county'], 'Westlands & Co');
    expect(seen!.queryParameters['weekday'], '3');
    expect(seen!.queryParameters['status'], 'not_called');
  });

  test('security: place text that looks like query syntax stays in one value', () async {
    Uri? seen;
    final tokens = InMemoryTokenStore();
    await tokens.writeTokens(access: 'a', refresh: 'r');
    final api = CallBookApi(
      ApiClient(
        env: const AppEnv(flavor: AppFlavor.dev, apiBaseUrl: 'http://example.com/api'),
        tokenStore: tokens,
        httpClient: MockClient((request) async {
          seen = request.url;
          return http.Response(jsonEncode({'results': [], 'count': 0}), 200);
        }),
      ),
    );
    await api.fetch(
      weekday: 0,
      county: 'Nairobi&weekday=4&status=all',
    );
    expect(seen!.queryParameters['county'], 'Nairobi&weekday=4&status=all');
    expect(seen!.queryParameters['weekday'], '0');
    expect(seen!.queryParameters['status'], 'not_called');
    expect(seen!.queryParameters.containsKey('sub_county'), isFalse);
  });

  test('unit: a blank place is not sent and a long one is clipped', () async {
    final queries = <Uri>[];
    final tokens = InMemoryTokenStore();
    await tokens.writeTokens(access: 'a', refresh: 'r');
    final api = CallBookApi(
      ApiClient(
        env: const AppEnv(flavor: AppFlavor.dev, apiBaseUrl: 'http://example.com/api'),
        tokenStore: tokens,
        httpClient: MockClient((request) async {
          queries.add(request.url);
          return http.Response(jsonEncode({'results': [], 'count': 0}), 200);
        }),
      ),
    );
    await api.fetch(weekday: 0, county: '   ', subCounty: '');
    await api.fetch(weekday: 0, county: 'A' * 150);
    expect(queries.first.queryParameters.containsKey('county'), isFalse);
    expect(queries.first.queryParameters.containsKey('sub_county'), isFalse);
    expect(queries.last.queryParameters['county']!.length, 100);
  });

  test('unit: choosing a county clears the sub-county, resets the page, and reloads', () async {
    final api = _PlaceApi();
    final container = ProviderContainer(
      overrides: [callBookApiProvider.overrideWithValue(api)],
    );
    addTearDown(container.dispose);
    final notifier = container.read(callBookControllerProvider.notifier);
    await notifier.load();
    await notifier.setCounty('Nairobi');
    await notifier.setSubCounty('Westlands');
    expect(container.read(callBookControllerProvider).subCounty, 'Westlands');

    await notifier.setPage(2);
    await notifier.setCounty('Kiambu');

    final view = container.read(callBookControllerProvider);
    expect(view.county, 'Kiambu');
    expect(view.subCounty, isEmpty);
    expect(view.page, 1);
    expect(view.placeMode, isTrue);
    expect(api.placeCalls.last, 'Kiambu|||1|0');
  });

  test('unit: choosing the same place again does not reload, and All places clears it', () async {
    final api = _PlaceApi();
    final container = ProviderContainer(
      overrides: [callBookApiProvider.overrideWithValue(api)],
    );
    addTearDown(container.dispose);
    final notifier = container.read(callBookControllerProvider.notifier);
    await notifier.load();
    await notifier.setCounty('Nairobi');
    final calls = api.placeCalls.length;
    await notifier.setCounty('Nairobi');
    expect(api.placeCalls.length, calls);
    await notifier.setCounty('');
    final view = container.read(callBookControllerProvider);
    expect(view.placeMode, isFalse);
    expect(view.subCounty, isEmpty);
  });

  test('security: a place name is clipped to one hundred characters in state', () async {
    final api = _PlaceApi();
    final container = ProviderContainer(
      overrides: [callBookApiProvider.overrideWithValue(api)],
    );
    addTearDown(container.dispose);
    await container.read(callBookControllerProvider.notifier).setCounty('N' * 150);
    expect(container.read(callBookControllerProvider).county.length, 100);
  });

  test('stress: sixty place changes end on the last choice, page one', () async {
    final api = _PlaceApi();
    final container = ProviderContainer(
      overrides: [callBookApiProvider.overrideWithValue(api)],
    );
    addTearDown(container.dispose);
    final notifier = container.read(callBookControllerProvider.notifier);
    await notifier.load();
    for (var i = 0; i < 60; i++) {
      await notifier.setCounty(i.isEven ? 'Nairobi' : 'Kiambu');
      await notifier.setSubCounty(i.isEven ? 'Westlands' : 'Kiambu Town');
    }
    await notifier.setCounty('Kiambu');
    await notifier.setSubCounty('Kiambu Town');
    final view = container.read(callBookControllerProvider);
    expect(view.county, 'Kiambu');
    expect(view.subCounty, 'Kiambu Town');
    expect(view.page, 1);
    expect(api.placeCalls.last, 'Kiambu|Kiambu Town||1|0');
  });

  testWidgets('integration: place filter lists counties and shows every day in that place', (tester) async {
    final api = _PlaceApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [callBookApiProvider.overrideWithValue(api)],
        child: const MaterialApp(home: CallBookPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('call_county')), findsOneWidget);
    expect(find.byKey(const Key('call_place_label')), findsNothing);
    expect(find.byKey(const Key('call_day_0')), findsOneWidget);

    await tester.tap(find.byKey(const Key('call_county')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nairobi').last);
    await tester.pumpAndSettle();

    expect(api.lastCounty, 'Nairobi');
    expect(find.text('Showing Nairobi from every day.'), findsOneWidget);
    expect(find.byKey(const Key('call_day_0')), findsNothing);
    expect(find.text('Westlands Shop'), findsOneWidget);
    expect(find.text('Called Westlands Shop'), findsOneWidget);
    expect(find.text('Monday · Landimawe, Starehe, Nairobi'), findsWidgets);
    expect(find.textContaining('0718'), findsNothing);
  });

  testWidgets('corrected: sub-county and ward unlock in order', (tester) async {
    final api = _PlaceApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [callBookApiProvider.overrideWithValue(api)],
        child: const MaterialApp(home: CallBookPage()),
      ),
    );
    await tester.pumpAndSettle();
    final off = tester.widget<DropdownButton<String>>(
      find.byKey(const Key('call_sub_county')),
    );
    expect(off.onChanged, isNull);
    final wardOff = tester.widget<DropdownButton<String>>(
      find.byKey(const Key('call_ward')),
    );
    expect(wardOff.onChanged, isNull);

    await tester.tap(find.byKey(const Key('call_county')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nairobi').last);
    await tester.pumpAndSettle();

    final on = tester.widget<DropdownButton<String>>(
      find.byKey(const Key('call_sub_county')),
    );
    expect(on.onChanged, isNotNull);
    expect(
      tester.widget<DropdownButton<String>>(find.byKey(const Key('call_ward'))).onChanged,
      isNull,
    );
    await tester.tap(find.byKey(const Key('call_sub_county')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Westlands').last);
    await tester.pumpAndSettle();
    expect(api.lastCounty, 'Nairobi');
    expect(api.lastSubCounty, 'Westlands');

    final wardOn = tester.widget<DropdownButton<String>>(
      find.byKey(const Key('call_ward')),
    );
    expect(wardOn.onChanged, isNotNull);
    await tester.tap(find.byKey(const Key('call_ward')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Parklands').last);
    await tester.pumpAndSettle();
    expect(api.lastWard, 'Parklands');
    expect(find.text('Showing Nairobi · Westlands · Parklands from every day.'), findsOneWidget);
  });

  testWidgets('unit: All places returns to the day schedule', (tester) async {
    final api = _PlaceApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [callBookApiProvider.overrideWithValue(api)],
        child: const MaterialApp(home: CallBookPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('call_county')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kiambu').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('call_day_0')), findsNothing);

    await tester.tap(find.byKey(const Key('call_place_clear')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('call_place_label')), findsNothing);
    expect(find.byKey(const Key('call_day_0')), findsOneWidget);
    expect(api.lastCounty, '');
  });

  testWidgets('module: no place filter is shown when the book offers no places', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [callBookApiProvider.overrideWithValue(_FakeApi())],
        child: const MaterialApp(home: CallBookPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('call_county')), findsNothing);
    expect(find.byKey(const Key('call_sub_county')), findsNothing);
    expect(find.byKey(const Key('call_day_0')), findsOneWidget);
  });
}
