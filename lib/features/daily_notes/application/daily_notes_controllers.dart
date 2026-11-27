import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/result/result.dart';
import '../data/daily_notes_api.dart';
import '../domain/daily_note.dart';

final dailyNotesApiProvider = Provider<DailyNotesApi>((ref) {
  return DailyNotesApi(ref.watch(apiClientProvider));
});

class DailyNotesState {
  const DailyNotesState({
    this.date = '',
    this.notes = const [],
    this.tasks = const [],
    this.staff = const [],
    this.reviewers = const [],
    this.roles = const [],
    this.loading = false,
    this.acting = false,
    this.error,
  });

  final String date;
  final List<DailyNote> notes;
  final List<DailyTaskItem> tasks;
  final List<DailyStaffOption> staff;
  final List<DailyStaffOption> reviewers;
  final List<DailyRoleOption> roles;
  final bool loading;
  final bool acting;
  final String? error;

  DailyNotesState copyWith({
    String? date,
    List<DailyNote>? notes,
    List<DailyTaskItem>? tasks,
    List<DailyStaffOption>? staff,
    List<DailyStaffOption>? reviewers,
    List<DailyRoleOption>? roles,
    bool? loading,
    bool? acting,
    String? error,
    bool clearError = false,
  }) {
    return DailyNotesState(
      date: date ?? this.date,
      notes: notes ?? this.notes,
      tasks: tasks ?? this.tasks,
      staff: staff ?? this.staff,
      reviewers: reviewers ?? this.reviewers,
      roles: roles ?? this.roles,
      loading: loading ?? this.loading,
      acting: acting ?? this.acting,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class DailyNotesController extends StateNotifier<DailyNotesState> {
  DailyNotesController(this._api) : super(DailyNotesState(date: todayIsoDate()));

  final DailyNotesApi _api;

  Future<void> load({String? date, bool loadStaff = false}) async {
    final day = date ?? state.date;
    state = state.copyWith(loading: true, date: day, clearError: true);
    final notes = await _api.listNotes(noteDate: day);
    final tasks = await _api.listTasks(taskDate: day);
    if (notes.isFailure) {
      state = state.copyWith(
        loading: false,
        error: (notes as Failure).error.toString(),
      );
      return;
    }
    var staff = state.staff;
    var roles = state.roles;
    if (loadStaff) {
      final staffResult = await _api.staff();
      if (staffResult.isSuccess) staff = staffResult.getOrThrow();
      final rolesResult = await _api.roles();
      if (rolesResult.isSuccess) roles = rolesResult.getOrThrow();
    }
    state = state.copyWith(
      notes: notes.getOrThrow(),
      tasks: tasks.isSuccess
          ? sortDailyTasks(tasks.getOrThrow())
          : const [],
      staff: staff,
      roles: roles,
      loading: false,
      error: tasks.isFailure ? (tasks as Failure).error.toString() : null,
      clearError: tasks.isSuccess,
    );
  }

  Future<void> loadAssignees() async {
    final staffResult = await _api.staff();
    final rolesResult = await _api.roles();
    state = state.copyWith(
      staff: staffResult.isSuccess ? staffResult.getOrThrow() : state.staff,
      roles: rolesResult.isSuccess ? rolesResult.getOrThrow() : state.roles,
    );
  }

  Future<bool> createNote({
    required String content,
    String title = '',
    String priority = kPriorityMedium,
    bool isSticky = false,
    int? assignedTo,
    int? assignedRole,
    bool assignToAll = false,
    List<int>? imageBytes,
    String imageFileName = 'note.jpg',
    String imageContentType = 'image/jpeg',
  }) async {
    if (content.trim().isEmpty) {
      state = state.copyWith(error: 'Write the note before saving');
      return false;
    }
    state = state.copyWith(acting: true, clearError: true);
    final result = await _api.createNote(
      createNotePayload(
        noteDate: state.date,
        content: content,
        title: title,
        priority: priority,
        isSticky: isSticky,
        assignedTo: assignedTo,
        assignedRole: assignedRole,
        assignToAll: assignToAll,
      ),
      imageBytes: imageBytes,
      imageFileName: imageFileName,
      imageContentType: imageContentType,
    );
    if (result.isFailure) {
      state = state.copyWith(
        acting: false,
        error: (result as Failure).error.toString(),
      );
      return false;
    }
    state = state.copyWith(acting: false);
    await load();
    return true;
  }

  Future<bool> updateNote({
    required int id,
    required String content,
    String title = '',
    String priority = kPriorityMedium,
    bool isSticky = false,
    int? assignedTo,
    int? assignedRole,
    List<int>? imageBytes,
    String imageFileName = 'note.jpg',
    String imageContentType = 'image/jpeg',
  }) async {
    if (content.trim().isEmpty) {
      state = state.copyWith(error: 'Write the note before saving');
      return false;
    }
    state = state.copyWith(acting: true, clearError: true);
    final result = await _api.updateNote(
      id,
      createNotePayload(
        noteDate: state.date,
        content: content,
        title: title,
        priority: priority,
        isSticky: isSticky,
        assignedTo: assignedTo,
        assignedRole: assignedRole,
      ),
      imageBytes: imageBytes,
      imageFileName: imageFileName,
      imageContentType: imageContentType,
    );
    if (result.isFailure) {
      state = state.copyWith(
        acting: false,
        error: (result as Failure).error.toString(),
      );
      return false;
    }
    final updated = result.getOrThrow();
    state = state.copyWith(
      acting: false,
      notes: [
        for (final n in state.notes)
          if (n.id == id) updated else n,
      ],
    );
    return true;
  }

  Future<bool> moveNote(int id, String column) async {
    state = state.copyWith(acting: true, clearError: true);
    final result = await _api.moveNote(id, column);
    if (result.isFailure) {
      state = state.copyWith(
        acting: false,
        error: (result as Failure).error.toString(),
      );
      return false;
    }
    final updated = result.getOrThrow();
    state = state.copyWith(
      acting: false,
      notes: [
        for (final n in state.notes)
          if (n.id == id) updated else n,
      ],
    );
    return true;
  }

  Future<bool> toggleNote(int id) async {
    state = state.copyWith(acting: true, clearError: true);
    final result = await _api.toggleNote(id);
    if (result.isFailure) {
      state = state.copyWith(
        acting: false,
        error: (result as Failure).error.toString(),
      );
      return false;
    }
    final updated = result.getOrThrow();
    state = state.copyWith(
      acting: false,
      notes: [
        for (final n in state.notes)
          if (n.id == id) updated else n,
      ],
    );
    return true;
  }

  /// Load colleagues who can review a finished note.
  ///
  /// Stores at most the list the server returns. A failure leaves the
  /// previous list and sets [DailyNotesState.error].
  ///
  /// Returns when the request finishes.
  Future<void> loadReviewers() async {
    final result = await _api.reviewers();
    if (result.isFailure) {
      state = state.copyWith(error: (result as Failure).error.toString());
      return;
    }
    state = state.copyWith(reviewers: result.getOrThrow());
  }

  /// Ask one colleague to review a finished note.
  ///
  /// [noteId] is the note. [userId] is the colleague, 1 or greater.
  ///
  /// Returns true when the note was updated.
  Future<bool> requestReview(int noteId, int userId) async {
    if (userId < 1) return false;
    state = state.copyWith(acting: true, clearError: true);
    final result = await _api.requestReview(noteId, [userId]);
    return _replaceNote(noteId, result);
  }

  /// Mark the review that was asked of the signed-in person.
  ///
  /// [noteId] and [reviewId] are positive ids. [comment] is 0–500 characters.
  ///
  /// Returns true when the note was updated.
  Future<bool> completeReview(int noteId, int reviewId, String comment) async {
    state = state.copyWith(acting: true, clearError: true);
    final result = await _api.completeReview(noteId, reviewId, comment);
    return _replaceNote(noteId, result);
  }

  /// Swap one note after a successful write.
  ///
  /// [id] is the note that was changed. [result] is the server result.
  ///
  /// Returns true on success. A failure stores the message and returns false.
  bool _replaceNote(int id, Result<DailyNote> result) {
    if (result.isFailure) {
      state = state.copyWith(
        acting: false,
        error: (result as Failure).error.toString(),
      );
      return false;
    }
    final updated = result.getOrThrow();
    state = state.copyWith(
      acting: false,
      notes: [
        for (final note in state.notes)
          if (note.id == id) updated else note,
      ],
    );
    return true;
  }

  Future<bool> toggleTask(int id) async {
    state = state.copyWith(acting: true, clearError: true);
    final result = await _api.toggleTask(id);
    if (result.isFailure) {
      state = state.copyWith(
        acting: false,
        error: (result as Failure).error.toString(),
      );
      return false;
    }
    final updated = result.getOrThrow();
    state = state.copyWith(
      acting: false,
      tasks: sortDailyTasks([
        for (final t in state.tasks)
          if (t.id == id) updated else t,
      ]),
    );
    return true;
  }
}

final dailyNotesProvider =
    StateNotifierProvider.autoDispose<DailyNotesController, DailyNotesState>(
      (ref) => DailyNotesController(ref.watch(dailyNotesApiProvider)),
    );

class StickyNotesGateState {
  const StickyNotesGateState({
    this.notes = const [],
    this.loading = false,
    this.acting = false,
    this.dismissedGeneral = false,
    this.releasedIds = const {},
    this.error,
  });

  final List<DailyNote> notes;
  final bool loading;
  final bool acting;
  final bool dismissedGeneral;
  final Set<int> releasedIds;
  final String? error;

  List<DailyNote> get openNotes => [
        for (final n in unresolvedInboxNotes(notes))
          if (!releasedIds.contains(n.id)) n,
      ];

  bool get isBlocking => hasBlockingStickyNotes(openNotes);

  bool get shouldShow {
    if (openNotes.isEmpty) return false;
    if (isBlocking) return true;
    return !dismissedGeneral;
  }

  StickyNotesGateState copyWith({
    List<DailyNote>? notes,
    bool? loading,
    bool? acting,
    bool? dismissedGeneral,
    Set<int>? releasedIds,
    String? error,
    bool clearError = false,
  }) {
    return StickyNotesGateState(
      notes: notes ?? this.notes,
      loading: loading ?? this.loading,
      acting: acting ?? this.acting,
      dismissedGeneral: dismissedGeneral ?? this.dismissedGeneral,
      releasedIds: releasedIds ?? this.releasedIds,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class StickyNotesGateController extends StateNotifier<StickyNotesGateState> {
  StickyNotesGateController(this._api) : super(const StickyNotesGateState());

  final DailyNotesApi _api;

  Future<void> load() async {
    state = state.copyWith(loading: true, clearError: true);
    final result = await _api.blocking();
    if (result.isFailure) {
      state = state.copyWith(
        loading: false,
        notes: const [],
        error: (result as Failure).error.toString(),
      );
      return;
    }
    state = state.copyWith(
      loading: false,
      notes: result.getOrThrow(),
      dismissedGeneral: false,
      releasedIds: const {},
      clearError: true,
    );
  }

  Future<bool> tick(int id) async {
    DailyNote? note;
    for (final n in state.notes) {
      if (n.id == id) {
        note = n;
        break;
      }
    }
    if (note != null && note.requiresSaleFix) {
      state = state.copyWith(
        error:
            'Open this sale, resolve the manager comment, then send it back for approval.',
      );
      return false;
    }
    state = state.copyWith(acting: true, clearError: true);
    final result = await _api.toggleNote(id);
    if (result.isFailure) {
      state = state.copyWith(
        acting: false,
        error: (result as Failure).error.toString(),
      );
      return false;
    }
    final updated = result.getOrThrow();
    state = state.copyWith(
      acting: false,
      notes: [
        for (final n in state.notes)
          if (n.id == id) updated else n,
      ].where((n) => !n.isDone).toList(),
    );
    return true;
  }

  void dismissGeneral() {
    state = state.copyWith(dismissedGeneral: true);
  }

  void releaseForFix(int id) {
    state = state.copyWith(releasedIds: {...state.releasedIds, id});
  }

  void reset() {
    state = const StickyNotesGateState();
  }
}

final stickyNotesGateProvider =
    StateNotifierProvider<StickyNotesGateController, StickyNotesGateState>(
      (ref) => StickyNotesGateController(ref.watch(dailyNotesApiProvider)),
    );
