import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/result/result.dart';
import '../data/leave_api.dart';
import '../domain/leave.dart';

final leaveApiProvider = Provider<LeaveApi>((ref) {
  return LeaveApi(ref.watch(apiClientProvider));
});

/// Hub view: own history, manager queue, or week coverage.
enum LeaveHubView { mine, requests, coverage }

/// State for My leave / Approvals / Coverage.
class LeaveState {
  const LeaveState({
    this.rows = const [],
    this.allowance,
    this.canConfigure = false,
    this.coverage,
    this.view = LeaveHubView.mine,
    this.statusFilter = '',
    this.personFilter,
    this.weekStart = '',
    this.loading = false,
    this.actingId,
    this.error,
  });

  final List<LeaveRequest> rows;
  final LeaveAllowance? allowance;
  final bool canConfigure;
  final LeaveCoverageWeek? coverage;
  final LeaveHubView view;
  final String statusFilter;
  final int? personFilter;
  final String weekStart;
  final bool loading;
  final int? actingId;
  final String? error;

  LeaveState copyWith({
    List<LeaveRequest>? rows,
    LeaveAllowance? allowance,
    bool? canConfigure,
    LeaveCoverageWeek? coverage,
    LeaveHubView? view,
    String? statusFilter,
    int? personFilter,
    bool clearPersonFilter = false,
    String? weekStart,
    bool? loading,
    int? actingId,
    bool clearActing = false,
    String? error,
    bool clearError = false,
  }) {
    return LeaveState(
      rows: rows ?? this.rows,
      allowance: allowance ?? this.allowance,
      canConfigure: canConfigure ?? this.canConfigure,
      coverage: coverage ?? this.coverage,
      view: view ?? this.view,
      statusFilter: statusFilter ?? this.statusFilter,
      personFilter:
          clearPersonFilter ? null : (personFilter ?? this.personFilter),
      weekStart: weekStart ?? this.weekStart,
      loading: loading ?? this.loading,
      actingId: clearActing ? null : (actingId ?? this.actingId),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// Loads leave lists, decides requests, and fetches coverage.
class LeaveController extends StateNotifier<LeaveState> {
  LeaveController(this._api) : super(const LeaveState());

  final LeaveApi _api;

  /// Load rows for the current filters. When [view] is coverage, also loads
  /// the week grid.
  Future<void> load() async {
    state = state.copyWith(loading: true, clearError: true);
    final listResult = await _api.list(
      userId: state.personFilter,
      status: state.statusFilter.isEmpty ? null : state.statusFilter,
    );
    if (listResult.isFailure) {
      state = state.copyWith(
        loading: false,
        error: (listResult as Failure).error.toString(),
      );
      return;
    }
    final payload = listResult.getOrThrow();
    LeaveCoverageWeek? coverage = state.coverage;
    if (state.view == LeaveHubView.coverage) {
      final cov = await _api.coverage(
        weekStart: state.weekStart.isEmpty ? null : state.weekStart,
      );
      if (cov.isSuccess) {
        coverage = cov.getOrThrow();
      }
    }
    state = state.copyWith(
      loading: false,
      rows: payload.results,
      allowance: payload.allowance,
      canConfigure: payload.canConfigure,
      coverage: coverage,
      weekStart: coverage?.weekStart.isNotEmpty == true
          ? coverage!.weekStart
          : state.weekStart,
      clearError: true,
    );
  }

  void setView(LeaveHubView view) {
    state = state.copyWith(view: view);
  }

  void setStatusFilter(String status) {
    state = state.copyWith(statusFilter: status);
  }

  void setPersonFilter(int? userId) {
    if (userId == null) {
      state = state.copyWith(clearPersonFilter: true);
    } else {
      state = state.copyWith(personFilter: userId);
    }
  }

  Future<void> loadCoverage(String weekStart) async {
    state = state.copyWith(loading: true, weekStart: weekStart, clearError: true);
    final result = await _api.coverage(weekStart: weekStart);
    if (result.isFailure) {
      state = state.copyWith(
        loading: false,
        error: (result as Failure).error.toString(),
      );
      return;
    }
    final week = result.getOrThrow();
    state = state.copyWith(
      loading: false,
      coverage: week,
      weekStart: week.weekStart,
      clearError: true,
    );
  }

  /// Create one leave day. Returns null on success, else an error message.
  Future<String?> create({
    required String kind,
    required String day,
    String note = '',
  }) async {
    state = state.copyWith(clearError: true);
    final result = await _api.create(kind: kind, day: day, note: note);
    if (result.isFailure) {
      final msg = (result as Failure).error.toString();
      state = state.copyWith(error: msg);
      return msg;
    }
    await load();
    state = state.copyWith(view: LeaveHubView.mine);
    return null;
  }

  /// Approve or decline. Decline requires a non-blank [note].
  ///
  /// Returns null on success, else an error message.
  Future<String?> decide(
    int id,
    String decision, {
    String note = '',
  }) async {
    if (decision == 'rejected' && note.trim().isEmpty) {
      return 'Add a note to staff when you decline.';
    }
    state = state.copyWith(actingId: id, clearError: true);
    final result = await _api.decide(id, decision, note: note);
    state = state.copyWith(clearActing: true);
    if (result.isFailure) {
      final msg = (result as Failure).error.toString();
      state = state.copyWith(error: msg);
      return msg;
    }
    await load();
    return null;
  }

  void reset() {
    state = const LeaveState();
  }
}

final leaveProvider = StateNotifierProvider<LeaveController, LeaveState>(
  (ref) => LeaveController(ref.watch(leaveApiProvider)),
);

/// State for the separate Leave settings screen.
class LeaveSettingsState {
  const LeaveSettingsState({
    this.config,
    this.loading = false,
    this.saving = false,
    this.error,
  });

  final LeaveAllowanceConfig? config;
  final bool loading;
  final bool saving;
  final String? error;

  LeaveSettingsState copyWith({
    LeaveAllowanceConfig? config,
    bool? loading,
    bool? saving,
    String? error,
    bool clearError = false,
  }) {
    return LeaveSettingsState(
      config: config ?? this.config,
      loading: loading ?? this.loading,
      saving: saving ?? this.saving,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class LeaveSettingsController extends StateNotifier<LeaveSettingsState> {
  LeaveSettingsController(this._api) : super(const LeaveSettingsState());

  final LeaveApi _api;

  Future<void> load() async {
    state = state.copyWith(loading: true, clearError: true);
    final result = await _api.allowanceConfig();
    if (result.isFailure) {
      state = state.copyWith(
        loading: false,
        error: (result as Failure).error.toString(),
      );
      return;
    }
    state = state.copyWith(
      loading: false,
      config: result.getOrThrow(),
      clearError: true,
    );
  }

  Future<String?> saveShopDays(int days) async {
    state = state.copyWith(saving: true, clearError: true);
    final result = await _api.saveAllowance(monthlyLeaveDays: days);
    state = state.copyWith(saving: false);
    if (result.isFailure) {
      final msg = (result as Failure).error.toString();
      state = state.copyWith(error: msg);
      return msg;
    }
    await load();
    return null;
  }

  Future<String?> savePersonDays(int userId, int? days) async {
    state = state.copyWith(saving: true, clearError: true);
    final result = await _api.saveAllowance(
      monthlyLeaveDays: days,
      userId: userId,
    );
    state = state.copyWith(saving: false);
    if (result.isFailure) {
      final msg = (result as Failure).error.toString();
      state = state.copyWith(error: msg);
      return msg;
    }
    await load();
    return null;
  }
}

final leaveSettingsProvider =
    StateNotifierProvider<LeaveSettingsController, LeaveSettingsState>(
      (ref) => LeaveSettingsController(ref.watch(leaveApiProvider)),
    );
