import 'dart:convert';

import 'package:completebyte_pos_mobile/core/env/app_env.dart';
import 'package:completebyte_pos_mobile/core/network/api_client.dart';
import 'package:completebyte_pos_mobile/core/secure/token_store.dart';
import 'package:completebyte_pos_mobile/features/auth/application/auth_controller.dart';
import 'package:completebyte_pos_mobile/features/auth/domain/auth_session.dart';
import 'package:completebyte_pos_mobile/features/auth/domain/permission_set.dart';
import 'package:completebyte_pos_mobile/features/auth/domain/persona.dart';
import 'package:completebyte_pos_mobile/features/daily_notes/application/daily_notes_controllers.dart';
import 'package:completebyte_pos_mobile/features/daily_notes/data/daily_notes_api.dart';
import 'package:completebyte_pos_mobile/features/daily_notes/domain/approval_return.dart';
import 'package:completebyte_pos_mobile/features/daily_notes/domain/daily_note.dart';
import 'package:completebyte_pos_mobile/features/daily_notes/presentation/daily_notes_page.dart';
import 'package:completebyte_pos_mobile/features/daily_notes/presentation/sticky_notes_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

AuthSession _notesSession({bool viewAll = true}) {
  return AuthSession(
    user: const AuthUser(
      id: 20,
      username: 'ann',
      firstName: 'Ann',
      lastName: 'Cash',
    ),
    profile: const UserProfileSnapshot(
      role: 'manager',
      isSuperAdmin: false,
      isAdmin: false,
      isManager: true,
    ),
    permissions: PermissionSet([
      const PermissionGrant(module: 'daily_notes', action: 'view'),
      const PermissionGrant(module: 'daily_notes', action: 'create'),
      const PermissionGrant(module: 'daily_notes', action: 'update'),
      if (viewAll)
        const PermissionGrant(module: 'daily_notes', action: 'view_all'),
    ]),
    persona: AppPersona.manager,
  );
}

Map<String, dynamic> _noteJson({
  int id = 1,
  bool sticky = true,
  bool done = false,
  bool inProgress = false,
  int assigned = 20,
}) {
  return {
    'id': id,
    'note_date': '2026-09-24',
    'title': sticky ? 'Till' : 'Handover',
    'content': sticky ? 'Count first' : 'Quiet day',
    'is_sticky': sticky,
    'is_done': done,
    'in_progress': done ? false : inProgress,
    'board_column': done ? 'past' : (inProgress ? 'doing' : 'todo'),
    'author': 9,
    'author_name': 'Bea',
    'assigned_to': assigned,
    'assigned_to_name': 'Ann',
  };
}

Map<String, dynamic> _taskJson({int id = 3, bool done = false}) {
  return {
    'id': id,
    'task_date': '2026-09-24',
    'title': 'Restock',
    'description': 'Sugar',
    'is_done': done,
    'author': 9,
    'assigned_to': 20,
    'assigned_to_name': 'Ann',
  };
}

DailyNotesApi _api(MockClient client) {
  return DailyNotesApi(
    ApiClient(
      env: const AppEnv(
        flavor: AppFlavor.dev,
        apiBaseUrl: 'http://example.com/api',
      ),
      tokenStore: InMemoryTokenStore(),
      httpClient: client,
    ),
  );
}

void main() {
  group('domain', () {
    test('parse helpers and payload', () {
      final sticky = DailyNote.fromJson(_noteJson());
      final general = DailyNote.fromJson(_noteJson(id: 2, sticky: false));
      expect(sticky.reviews, isEmpty);
      final reviewed = DailyNote.fromJson({
        ..._noteJson(done: true),
        'reviews': [
          {
            'id': 9,
            'reviewer_id': 20,
            'reviewer_name': 'Ann',
            'status': 'pending',
            'comment': '',
            'phone': '0711555001',
          },
        ],
      });
      expect(reviewed.needsReview, isTrue);
      expect(reviewed.reviews.single.reviewerName, 'Ann');
      expect(reviewed.reviews.single.toString().contains('0711'), isFalse);
      expect(sticky.isSticky, isTrue);
      expect(general.isGeneral, isTrue);
      expect(sticky.kindLabel, 'Must tick');
      expect(general.kindLabel, 'Note');
      expect(sticky.boardColumn, 'todo');
      expect(
        DailyNote.fromJson({..._noteJson(done: true)}).boardColumn,
        'past',
      );
      expect(
        DailyNote.fromJson({
          ..._noteJson(done: true),
          'board_column': 'doing',
          'in_progress': true,
        }).boardColumn,
        'past',
      );
      expect(
        DailyNote.fromJson(_noteJson(inProgress: true)).boardColumn,
        'doing',
      );
      expect(
        sortDailyTasks([
          DailyTaskItem.fromJson(_taskJson(id: 1, done: true)),
          DailyTaskItem.fromJson(_taskJson(id: 2, done: false)),
        ]).first.id,
        2,
      );
      expect(
        DailyNote.fromJson({
          ..._noteJson(),
          'board_column': 'doing',
        }).boardColumn,
        'doing',
      );
      expect(
        notesForBoardColumn([
          DailyNote.fromJson(_noteJson()),
          DailyNote.fromJson(_noteJson(id: 2, inProgress: true)),
        ], 'doing').single.id,
        2,
      );
      expect(kNoteBoardColumns.map((c) => c.id).toList(), [
        'todo',
        'doing',
        'past',
      ]);
      expect(hasBlockingStickyNotes([sticky, general]), isTrue);
      expect(unresolvedStickyNotes([sticky, general]).single.id, 1);
      expect(hasInboxNotes([general]), isTrue);
      expect(
        hasInboxNotes([DailyNote.fromJson(_noteJson(done: true))]),
        isFalse,
      );
      expect(canEditDailyNote(sticky, 9), isTrue);
      expect(canEditDailyNote(sticky, 20), isFalse);
      expect(canToggleDailyNote(sticky, 20), isTrue);
      expect(canToggleDailyNote(sticky, 9), isTrue);
      expect(canToggleDailyNote(sticky, 99), isFalse);
      expect(canToggleDailyNote(sticky, 99, viewAll: true), isTrue);
      expect(parseDaysCarriedOver(3), 3);
      expect(parseDaysCarriedOver('2'), 2);
      expect(parseDaysCarriedOver(0), 0);
      expect(parseDaysCarriedOver(-4), 0);
      expect(carriedOverLabel(0), '');
      expect(carriedOverLabel(1), 'Carried over 1 day');
      expect(carriedOverLabel(4), 'Carried over 4 days');
      expect(notePreviewText('  Line one\n\nLine two  '), 'Line one Line two');
      expect(notePreviewText('x' * 130).endsWith('…'), isTrue);
      expect(notePreviewText(null), '');
      expect(notePreviewText(''), '');
      expect(
        DailyNote.fromJson({
          ..._noteJson(),
          'days_carried_over': 2,
        }).daysCarriedOver,
        2,
      );
      expect(
        DailyTaskItem.fromJson({
          ..._taskJson(),
          'days_carried_over': 1,
        }).daysCarriedOver,
        1,
      );
      final returned = DailyNote.fromJson({
        ..._noteJson(),
        'title': 'Approval rejected: sale completion',
        'content':
            'Bea returned sale S-1.\n---\nsource: pending_change\nid: 51\nsale_id: 99\nref: reject/sale/99/',
      });
      expect(returned.requiresSaleFix, isTrue);
      expect(returned.kindLabel, 'Fix sale');
      expect(canToggleDailyNote(returned, 20), isFalse);
      expect(canToggleDailyNote(returned, 20, viewAll: true), isFalse);
      expect(
        rejectedSaleFixPath(content: returned.content, title: returned.title),
        '/pos?sale=99',
      );
      final pastSale = DailyNote.fromJson({
        ..._noteJson(),
        'title': 'Approval rejected: past sale entry',
        'content':
            'Bea returned your past sale entry.\n---\nsource: pending_change\nid: 7\nref: reject/backfill/7/',
      });
      expect(pastSale.requiresSaleFix, isTrue);
      expect(canToggleDailyNote(pastSale, 20), isFalse);
      final expense = DailyNote.fromJson({
        ..._noteJson(),
        'title': 'Approval rejected: expense',
        'content': 'Returned.\n---\nsource: expense\nid: 4\nref: reject/expense/4/',
      });
      expect(expense.requiresSaleFix, isFalse);
      expect(todayIsoDate(DateTime(2026, 9, 24)), '2026-09-24');
      expect(
        createNotePayload(
          noteDate: '2026-09-24',
          content: ' x ',
          isSticky: true,
          assignedTo: 4,
        )['assigned_to'],
        4,
      );
      expect(
        createNotePayload(
          noteDate: '2026-09-24',
          content: 'All staff',
          assignToAll: true,
        )['assign_to_all'],
        true,
      );
      expect(
        createNotePayload(
          noteDate: '2026-09-24',
          content: 'All drivers',
          assignedRole: 9,
        )['assigned_role'],
        9,
      );
      expect(
        createNotePayload(
          noteDate: '2026-09-24',
          content: 'In flight',
          boardColumn: 'doing',
        )['board_column'],
        'doing',
      );
      expect(canEditDailyNote(sticky, null), isFalse);
      expect(sessionCanAssignDailyNotes(viewAll: false, isAdmin: true), isTrue);
      expect(sessionCanAssignDailyNotes(viewAll: false), isFalse);
      expect(
        noteAudienceLabel(
          DailyNote.fromJson({
            ..._noteJson(),
            'assigned_role': 3,
            'assigned_role_name': 'Sales Personnel',
          }),
        ),
        'Assigned to Sales Personnel · Ann',
      );
      expect(
        noteAudienceLabel(
          const DailyNote(id: 8, noteDate: '2026-09-24', content: 'x'),
        ),
        '',
      );
      expect(
        noteAudienceLabel(
          const DailyNote(
            id: 9,
            noteDate: '2026-09-24',
            content: 'x',
            assignedRoleName: 'Delivery Driver',
          ),
        ),
        'Assigned to Delivery Driver',
      );
      expect(
        stickyAssignAudienceSelected(
          isSticky: true,
          canAssign: true,
          assignToRole: false,
          assignToAll: false,
          allowEveryone: true,
          assignedTo: null,
          assignedRole: null,
        ),
        isFalse,
      );
      expect(
        stickyAssignAudienceSelected(
          isSticky: true,
          canAssign: true,
          assignToRole: false,
          assignToAll: false,
          allowEveryone: true,
          assignedTo: 7,
          assignedRole: null,
        ),
        isTrue,
      );
      expect(kAssignModeRole, 'Everyone in a role');
      expect(kAssignSectionLabel, 'Assign to');
      expect(DailyTaskItem.fromJson(_taskJson()).title, 'Restock');
      expect(
        DailyStaffOption.fromJson({'id': 1, 'username': 'a'}).displayName,
        'a',
      );
      expect(
        DailyRoleOption.fromJson({'id': 2, 'name': 'Delivery Driver'}).name,
        'Delivery Driver',
      );
      expect(DailyNotesApiException('e').toString(), 'e');
    });
  });

  group('api', () {
    test('list blocking create toggle and errors', () async {
      final api = _api(
        MockClient((request) async {
          if (request.url.path.contains('/blocking/')) {
            return http.Response(jsonEncode([_noteJson()]), 200);
          }
          if (request.url.path.contains('/staff/')) {
            return http.Response(
              jsonEncode([
                {'id': 4, 'username': 'ken', 'display_name': 'Ken'},
              ]),
              200,
            );
          }
          if (request.url.path.contains('/roles/')) {
            return http.Response(
              jsonEncode([
                {'id': 3, 'name': 'Sales Personnel'},
              ]),
              200,
            );
          }
          if (request.method == 'POST' &&
              request.url.path.contains('/toggle-done/')) {
            return http.Response(jsonEncode(_noteJson(done: true)), 200);
          }
          if (request.method == 'PATCH') {
            return http.Response(
              jsonEncode({
                ..._noteJson(id: 8),
                'board_column': 'doing',
                'in_progress': true,
              }),
              200,
            );
          }
          if (request.method == 'PUT') {
            return http.Response(
              jsonEncode(_noteJson(id: 8, sticky: false)),
              200,
            );
          }
          if (request.method == 'POST' &&
              request.url.path.contains('/notes/')) {
            return http.Response(
              jsonEncode(_noteJson(id: 8, sticky: false)),
              201,
            );
          }
          if (request.url.path.contains('/tasks/') &&
              request.url.path.contains('/toggle-done/')) {
            return http.Response(jsonEncode(_taskJson(done: true)), 200);
          }
          if (request.url.path.contains('/tasks/')) {
            return http.Response(
              jsonEncode({
                'results': [_taskJson()],
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'results': [_noteJson()],
            }),
            200,
          );
        }),
      );
      expect((await api.blocking()).getOrThrow().single.isSticky, isTrue);
      expect((await api.staff()).getOrThrow().single.displayName, 'Ken');
      expect((await api.roles()).getOrThrow().single.name, 'Sales Personnel');
      expect(
        (await api.listNotes(noteDate: '2026-09-24')).getOrThrow().single.id,
        1,
      );
      expect(
        (await api.listTasks(taskDate: '2026-09-24')).getOrThrow().single.title,
        'Restock',
      );
      expect(
        (await api.createNote(
          createNotePayload(noteDate: '2026-09-24', content: 'Hi'),
        )).getOrThrow().id,
        8,
      );
      expect((await api.toggleNote(1)).getOrThrow().isDone, isTrue);
      expect((await api.toggleTask(3)).getOrThrow().isDone, isTrue);
      expect(
        (await api.updateNote(
          8,
          createNotePayload(noteDate: '2026-09-24', content: 'Edited'),
        )).getOrThrow().id,
        8,
      );
      expect(
        (await api.moveNote(8, 'doing')).getOrThrow().boardColumn,
        'doing',
      );

      final bad = _api(MockClient((_) async => http.Response('no', 500)));
      expect((await bad.blocking()).isFailure, isTrue);
      expect((await bad.listNotes()).isFailure, isTrue);
      expect((await bad.createNote({'content': 'x'})).isFailure, isTrue);
      expect((await bad.updateNote(1, {'content': 'x'})).isFailure, isTrue);
      expect((await bad.moveNote(1, 'doing')).isFailure, isTrue);
      expect((await bad.toggleNote(1)).isFailure, isTrue);

      final shaped = _api(
        MockClient((request) async {
          if (request.url.path.contains('/blocking/')) {
            return http.Response('{"results":"nope"}', 200);
          }
          if (request.method == 'PUT') {
            return http.Response('[]', 200);
          }
          if (request.method == 'POST') {
            return http.Response('{"error":"blocked"}', 400);
          }
          return http.Response('not-json', 200);
        }),
      );
      expect((await shaped.listNotes()).isFailure, isTrue);
      expect((await shaped.blocking()).isFailure, isTrue);
      expect((await shaped.createNote({'content': 'x'})).isFailure, isTrue);
      expect((await shaped.updateNote(1, {'content': 'x'})).isFailure, isTrue);

      final details = _api(
        MockClient((_) async => http.Response('{"detail":"nope"}', 400)),
      );
      expect((await details.createNote({'content': 'x'})).isFailure, isTrue);
      final fields = _api(
        MockClient(
          (_) async => http.Response('{"content":["Write the note"]}', 400),
        ),
      );
      expect((await fields.createNote({'content': 'x'})).isFailure, isTrue);
      final emptyErr = _api(
        MockClient((_) async => http.Response('{"a":null}', 400)),
      );
      expect((await emptyErr.createNote({'content': 'x'})).isFailure, isTrue);
      final broken = _api(MockClient((_) async => http.Response('{', 201)));
      expect((await broken.createNote({'content': 'x'})).isFailure, isTrue);
    });
  });

  group('controllers', () {
    test('load create toggle and sticky gate', () async {
      final api = _api(
        MockClient((request) async {
          if (request.url.path.contains('/blocking/')) {
            return http.Response(jsonEncode([_noteJson()]), 200);
          }
          if (request.url.path.contains('/staff/')) {
            return http.Response(jsonEncode([]), 200);
          }
          if (request.url.path.contains('/roles/')) {
            return http.Response(jsonEncode([]), 200);
          }
          if (request.url.path.contains('/toggle-done/') &&
              request.url.path.contains('/notes/')) {
            return http.Response(jsonEncode(_noteJson(done: true)), 200);
          }
          if (request.url.path.contains('/notes/') &&
              request.url.path.contains('/toggle-done/')) {
            return http.Response(
              jsonEncode(_noteJson(done: true, inProgress: false)),
              200,
            );
          }
          if (request.url.path.contains('/tasks/') &&
              request.url.path.contains('/toggle-done/')) {
            return http.Response(jsonEncode(_taskJson(done: true)), 200);
          }
          if (request.method == 'PATCH') {
            return http.Response(
              jsonEncode({
                ..._noteJson(),
                'board_column': 'doing',
                'in_progress': true,
              }),
              200,
            );
          }
          if (request.method == 'PUT') {
            return http.Response(
              jsonEncode(_noteJson(id: 1, sticky: false)),
              200,
            );
          }
          if (request.method == 'POST') {
            return http.Response(
              jsonEncode(_noteJson(id: 9, sticky: true)),
              201,
            );
          }
          if (request.url.path.contains('/tasks/')) {
            return http.Response(jsonEncode([_taskJson()]), 200);
          }
          return http.Response(jsonEncode([_noteJson()]), 200);
        }),
      );
      final notes = DailyNotesController(api);
      await notes.load(date: '2026-09-24', loadStaff: true);
      expect(notes.state.notes, isNotEmpty);
      expect(notes.state.tasks, isNotEmpty);
      await notes.loadAssignees();
      expect(await notes.createNote(content: ''), isFalse);
      expect(
        await notes.createNote(content: 'Hi', isSticky: true, assignedRole: 3),
        isTrue,
      );
      expect(
        await notes.createNote(content: 'All hands', assignToAll: true),
        isTrue,
      );
      expect(await notes.updateNote(id: 1, content: 'Edited copy'), isTrue);
      expect(await notes.moveNote(1, 'doing'), isTrue);
      expect(notes.state.notes.single.boardColumn, 'doing');
      expect(await notes.toggleNote(1), isTrue);
      expect(notes.state.notes.single.isDone, isTrue);
      expect(notes.state.notes.single.boardColumn, 'past');
      expect(await notes.toggleTask(3), isTrue);
      expect(notes.state.tasks.single.isDone, isTrue);

      final gate = StickyNotesGateController(api);
      await gate.load();
      expect(gate.state.isBlocking, isTrue);
      expect(gate.state.shouldShow, isTrue);
      expect(await gate.tick(1), isTrue);
      expect(gate.state.isBlocking, isFalse);
      gate.dismissGeneral();
      expect(gate.state.dismissedGeneral, isTrue);
      gate.reset();
      expect(gate.state.shouldShow, isFalse);

      final failing = DailyNotesController(
        _api(MockClient((_) async => http.Response('x', 400))),
      );
      await failing.load();
      expect(failing.state.error, isNotNull);
      expect(await failing.toggleNote(1), isFalse);
      expect(await failing.toggleTask(3), isFalse);
      expect(await failing.updateNote(id: 1, content: ''), isFalse);
      expect(await failing.updateNote(id: 1, content: ''), isFalse);
      expect(await failing.updateNote(id: 1, content: 'Nope'), isFalse);
      expect(await failing.moveNote(1, 'past'), isFalse);
      expect(await failing.createNote(content: 'Nope'), isFalse);
      final failGate = StickyNotesGateController(
        _api(MockClient((_) async => http.Response('x', 400))),
      );
      await failGate.load();
      expect(failGate.state.isBlocking, isFalse);
      expect(await failGate.tick(1), isFalse);
    });
  });

  group('widgets', () {
    testWidgets('lists notes and ticks sticky overlay', (tester) async {
      final api = _api(
        MockClient((request) async {
          if (request.url.path.contains('/blocking/')) {
            return http.Response(jsonEncode([_noteJson()]), 200);
          }
          if (request.url.path.contains('/notes/') &&
              request.url.path.contains('/toggle-done/')) {
            return http.Response(jsonEncode(_noteJson(done: true)), 200);
          }
          if (request.url.path.contains('/tasks/') &&
              request.url.path.contains('/toggle-done/')) {
            return http.Response(jsonEncode(_taskJson(done: true)), 200);
          }
          if (request.url.path.contains('/tasks/')) {
            return http.Response(jsonEncode([_taskJson()]), 200);
          }
          if (request.method == 'POST') {
            return http.Response(
              jsonEncode(_noteJson(id: 11, sticky: false)),
              201,
            );
          }
          return http.Response(
            jsonEncode([_noteJson(), _noteJson(id: 2, sticky: false)]),
            200,
          );
        }),
      );
      final container = ProviderContainer(
        overrides: [
          authSessionSeedProvider.overrideWithValue(_notesSession()),
          dailyNotesApiProvider.overrideWithValue(api),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: DailyNotesPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('daily_note_1')), findsOneWidget);
      expect(find.byKey(const Key('daily_notes_column_todo')), findsOneWidget);
      expect(find.byKey(const Key('daily_task_3')), findsOneWidget);
      await tester.tap(find.byKey(const Key('daily_task_3')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('daily_note_tick_1')));
      await tester.pumpAndSettle();
      // Mark done moves the note from To do into Past on the board.
      expect(
        find.descendant(
          of: find.byKey(const Key('daily_notes_column_past')),
          matching: find.byKey(const Key('daily_note_1')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('daily_notes_column_todo')),
          matching: find.byKey(const Key('daily_note_1')),
        ),
        findsNothing,
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: Stack(children: [StickyNotesGate()])),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sticky_notes_gate')), findsOneWidget);
      await tester.tap(find.byKey(const Key('sticky_gate_tick_1')));
      await tester.pumpAndSettle();
    });

    testWidgets('moves a note onto Doing', (tester) async {
      final api = _api(
        MockClient((request) async {
          if (request.method == 'PATCH') {
            return http.Response(
              jsonEncode({
                ..._noteJson(),
                'board_column': 'doing',
                'in_progress': true,
              }),
              200,
            );
          }
          if (request.url.path.contains('/tasks/')) {
            return http.Response(jsonEncode([]), 200);
          }
          return http.Response(jsonEncode([_noteJson()]), 200);
        }),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authSessionSeedProvider.overrideWithValue(_notesSession()),
            dailyNotesApiProvider.overrideWithValue(api),
          ],
          child: const MaterialApp(home: DailyNotesPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('daily_notes_board')), findsOneWidget);
      await tester.tap(find.byKey(const Key('daily_note_move_1_doing')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('daily_notes_column_doing')), findsOneWidget);
    });

    testWidgets('saves a general note from the sheet', (tester) async {
      final api = _api(
        MockClient((request) async {
          if (request.url.path.contains('/tasks/')) {
            return http.Response(jsonEncode([]), 200);
          }
          if (request.url.path.contains('/staff/')) {
            return http.Response(
              jsonEncode([
                {'id': 7, 'username': 'ann', 'display_name': 'Ann Cash'},
              ]),
              200,
            );
          }
          if (request.url.path.contains('/roles/')) {
            return http.Response(
              jsonEncode([
                {'id': 3, 'name': 'Sales Personnel'},
              ]),
              200,
            );
          }
          if (request.method == 'POST') {
            return http.Response(
              jsonEncode(_noteJson(id: 12, sticky: false)),
              201,
            );
          }
          return http.Response(jsonEncode([]), 200);
        }),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authSessionSeedProvider.overrideWithValue(_notesSession()),
            dailyNotesApiProvider.overrideWithValue(api),
          ],
          child: const MaterialApp(home: DailyNotesPage()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('daily_notes_add')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('daily_note_assign_section')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('daily_note_assign_person')),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.byKey(const Key('daily_note_assign_person')), findsOneWidget);
      expect(find.text('Everyone in a role'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('daily_note_content')));
      await tester.enterText(
        find.byKey(const Key('daily_note_content')),
        'Quiet shift',
      );
      await tester.ensureVisible(find.byKey(const Key('daily_note_save')));
      await tester.tap(find.byKey(const Key('daily_note_save')));
      await tester.pumpAndSettle();
    });

    testWidgets('opens a note, completes it, and edits own note', (
      tester,
    ) async {
      final api = _api(
        MockClient((request) async {
          if (request.url.path.contains('/tasks/')) {
            return http.Response(jsonEncode([]), 200);
          }
          if (request.url.path.contains('/staff/')) {
            return http.Response(
              jsonEncode([
                {'id': 7, 'username': 'ann', 'display_name': 'Ann Cash'},
              ]),
              200,
            );
          }
          if (request.url.path.contains('/roles/')) {
            return http.Response(
              jsonEncode([
                {'id': 3, 'name': 'Sales Personnel'},
              ]),
              200,
            );
          }
          if (request.method == 'PUT') {
            return http.Response(
              jsonEncode({
                ..._noteJson(id: 6, sticky: false),
                'author': 20,
                'content': 'Updated log',
              }),
              200,
            );
          }
          if (request.url.path.contains('/toggle-done/')) {
            return http.Response(
              jsonEncode({
                ..._noteJson(id: 6, sticky: false, done: true),
                'author': 20,
                'title': 'Mine',
                'content': 'Short log',
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode([
              {
                ..._noteJson(id: 6, sticky: false),
                'author': 20,
                'title': 'Mine',
                'content': 'Short log',
              },
            ]),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authSessionSeedProvider.overrideWithValue(_notesSession()),
            dailyNotesApiProvider.overrideWithValue(api),
          ],
          child: const MaterialApp(home: DailyNotesPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('daily_note_open_6')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('daily_note_open_6')));
      await tester.tap(find.byKey(const Key('daily_note_open_6')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('daily_note_complete')), findsOneWidget);
      await tester.tap(find.byKey(const Key('daily_note_complete')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('daily_note_open_6')));
      await tester.tap(find.byKey(const Key('daily_note_open_6')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('daily_note_edit')), findsOneWidget);
      await tester.tap(find.byKey(const Key('daily_note_edit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('daily_note_assign_section')), findsOneWidget);
      expect(find.text('Everyone in a role'), findsOneWidget);
      expect(find.byKey(const Key('daily_note_assign_person')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('daily_note_content')));
      await tester.enterText(
        find.byKey(const Key('daily_note_content')),
        'Updated log',
      );
      await tester.ensureVisible(find.byKey(const Key('daily_note_save')));
      await tester.tap(find.byKey(const Key('daily_note_save')));
      await tester.pumpAndSettle();
    });

    testWidgets('sends a note to everyone', (tester) async {
      final api = _api(
        MockClient((request) async {
          if (request.url.path.contains('/tasks/')) {
            return http.Response(jsonEncode([]), 200);
          }
          if (request.url.path.contains('/staff/')) {
            return http.Response(
              jsonEncode([
                {'id': 7, 'username': 'ann', 'display_name': 'Ann Cash'},
              ]),
              200,
            );
          }
          if (request.url.path.contains('/roles/')) {
            return http.Response(
              jsonEncode([
                {'id': 3, 'name': 'Sales Personnel'},
              ]),
              200,
            );
          }
          if (request.method == 'POST') {
            return http.Response(
              jsonEncode(_noteJson(id: 14, sticky: false)),
              201,
            );
          }
          return http.Response(jsonEncode([]), 200);
        }),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authSessionSeedProvider.overrideWithValue(_notesSession()),
            dailyNotesApiProvider.overrideWithValue(api),
          ],
          child: const MaterialApp(home: DailyNotesPage()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('daily_notes_everyone')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('daily_note_assign_everyone')),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(
        find.byKey(const Key('daily_note_assign_everyone')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('daily_note_assign_person')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('daily_note_assign_everyone')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('daily_note_content')));
      await tester.enterText(
        find.byKey(const Key('daily_note_content')),
        'All hands',
      );
      await tester.tap(find.byKey(const Key('daily_note_sticky')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('daily_note_save')));
      await tester.tap(find.byKey(const Key('daily_note_save')));
      await tester.pumpAndSettle();
    });

    testWidgets('login inbox shows a general note with continue', (
      tester,
    ) async {
      final api = _api(
        MockClient((request) async {
          if (request.url.path.contains('/blocking/')) {
            return http.Response(
              jsonEncode([_noteJson(id: 11, sticky: false)]),
              200,
            );
          }
          return http.Response(jsonEncode([]), 200);
        }),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authSessionSeedProvider.overrideWithValue(_notesSession()),
            dailyNotesApiProvider.overrideWithValue(api),
          ],
          child: const MaterialApp(
            home: Scaffold(body: Stack(children: [StickyNotesGate()])),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sticky_notes_gate')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('sticky_gate_sign_out')));
      await tester.tap(find.byKey(const Key('sticky_gate_sign_out')));
      await tester.pumpAndSettle();
    });

    testWidgets('sticky gate shows an error when tick fails', (tester) async {
      var toggled = false;
      final api = _api(
        MockClient((request) async {
          if (request.url.path.contains('/toggle-done/')) {
            toggled = true;
            return http.Response('{"error":"nope"}', 400);
          }
          if (request.url.path.contains('/blocking/')) {
            return http.Response(jsonEncode([_noteJson()]), 200);
          }
          return http.Response(jsonEncode([]), 200);
        }),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authSessionSeedProvider.overrideWithValue(_notesSession()),
            dailyNotesApiProvider.overrideWithValue(api),
          ],
          child: const MaterialApp(
            home: Scaffold(body: Stack(children: [StickyNotesGate()])),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sticky_gate_tick_1')));
      await tester.pumpAndSettle();
      expect(toggled, isTrue);
      expect(find.textContaining('nope'), findsOneWidget);
    });

    testWidgets('empty day copy', (tester) async {
      final api = _api(
        MockClient((_) async => http.Response(jsonEncode([]), 200)),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authSessionSeedProvider.overrideWithValue(_notesSession()),
            dailyNotesApiProvider.overrideWithValue(api),
          ],
          child: const MaterialApp(home: DailyNotesPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No tasks for this day.'), findsOneWidget);
      expect(find.text('No notes here'), findsWidgets);
    });

    testWidgets('refresh, done style, and role chip', (tester) async {
      final api = _api(
        MockClient((request) async {
          if (request.url.path.contains('/blocking/')) {
            return http.Response(
              jsonEncode([
                {..._noteJson(id: 11, sticky: false), 'title': ''},
              ]),
              200,
            );
          }
          if (request.url.path.contains('/roles/')) {
            return http.Response(
              jsonEncode([
                {'id': 3, 'name': 'Sales Personnel'},
              ]),
              200,
            );
          }
          if (request.url.path.contains('/staff/')) {
            return http.Response(
              jsonEncode([
                {'id': 4, 'username': 'ken', 'display_name': 'Ken'},
              ]),
              200,
            );
          }
          if (request.url.path.contains('/tasks/')) {
            return http.Response(jsonEncode([_taskJson()]), 200);
          }
          return http.Response(
            jsonEncode([_noteJson(id: 2, sticky: false, done: true)]),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authSessionSeedProvider.overrideWithValue(_notesSession()),
            dailyNotesApiProvider.overrideWithValue(api),
          ],
          child: const MaterialApp(home: DailyNotesPage()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('daily_notes_refresh')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('daily_notes_add')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('daily_note_assign_role')),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.byKey(const Key('daily_note_assign_role')));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).last, const Offset(0, -280));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<int?>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sales Personnel').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('daily_note_sticky')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('daily_note_save')));
      await tester.tap(find.byKey(const Key('daily_note_save')));
      await tester.pumpAndSettle();
    });

    testWidgets('marks a finished note reviewed without showing a phone', (tester) async {
      String? posted;
      final api = _api(
        MockClient((request) async {
          if (request.url.path.contains('/reviewers/')) {
            return http.Response(
              jsonEncode([
                {'id': 7, 'display_name': 'Rita'},
              ]),
              200,
            );
          }
          if (request.url.path.contains('/complete/')) {
            posted = request.body;
            return http.Response(
              jsonEncode({
                ..._noteJson(done: true),
                'reviews': [
                  {
                    'id': 9,
                    'reviewer_id': 20,
                    'reviewer_name': 'Ann',
                    'status': 'reviewed',
                    'comment': 'Looks correct',
                  },
                ],
              }),
              200,
            );
          }
          if (request.url.path.contains('/tasks/')) {
            return http.Response(jsonEncode([]), 200);
          }
          if (request.method == 'GET' && request.url.path.contains('/notes/')) {
            return http.Response(
              jsonEncode([
                {
                  ..._noteJson(done: true),
                  'reviews': [
                    {
                      'id': 9,
                      'reviewer_id': 20,
                      'reviewer_name': 'Ann',
                      'status': 'pending',
                      'comment': '',
                    },
                  ],
                },
              ]),
              200,
            );
          }
          return http.Response(
            jsonEncode({'error': 'Could not mark this reviewed.'}),
            400,
          );
        }),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authSessionSeedProvider.overrideWithValue(_notesSession()),
            dailyNotesApiProvider.overrideWithValue(api),
          ],
          child: const MaterialApp(home: DailyNotesPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('note_review_waiting_1')), findsOneWidget);
      // Done notes live in Past — swipe the board into view, then open.
      await tester.drag(
        find.byKey(const Key('daily_notes_board')),
        const Offset(-640, 0),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('daily_note_open_1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('note_review_comment_1')), findsOneWidget);
      expect(find.textContaining('0711'), findsNothing);
      await tester.enterText(
        find.byKey(const Key('note_review_comment_1')),
        'Looks correct',
      );
      await tester.ensureVisible(find.byKey(const Key('note_review_finish_1')));
      await tester.tap(find.byKey(const Key('note_review_finish_1')));
      await tester.pumpAndSettle();
      expect(posted, contains('Looks correct'));
      expect(posted!.contains('0711'), isFalse);
    });
  });
}
