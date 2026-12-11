import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/result/result.dart';
import '../../../sync/domain/client_uuid.dart';
import '../../auth/application/auth_controller.dart';
import '../../expenses/application/expenses_controller.dart';
import '../../expenses/domain/expense.dart';
import '../../sales_history/domain/sale.dart';
import '../data/approvals_api.dart';
import '../domain/decision_row.dart';

final approvalsApiProvider = Provider<ApprovalsApi>((ref) {
  return ApprovalsApi(ref.watch(apiClientProvider));
});

String todayIsoDate() {
  final now = DateTime.now();
  final y = now.year.toString().padLeft(4, '0');
  final m = now.month.toString().padLeft(2, '0');
  final d = now.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

class ApprovalsState {
  const ApprovalsState({
    this.sales = const [],
    this.collections = const [],
    this.expenses = const [],
    this.decisions = const [],
    this.decisionsLoading = false,
    this.decisionsDateFrom = '',
    this.decisionsDateTo = '',
    this.decisionsStatus = 'all',
    this.loading = false,
    this.acting = false,
    this.error,
  });

  final List<SaleSummary> sales;
  final List<PendingDebtCollection> collections;
  final List<Expense> expenses;
  final List<Map<String, dynamic>> decisions;
  final bool decisionsLoading;
  final String decisionsDateFrom;
  final String decisionsDateTo;
  final String decisionsStatus;
  final bool loading;
  final bool acting;
  final String? error;

  int get totalCount => sales.length + collections.length + expenses.length;

  ApprovalsState copyWith({
    List<SaleSummary>? sales,
    List<PendingDebtCollection>? collections,
    List<Expense>? expenses,
    List<Map<String, dynamic>>? decisions,
    bool? decisionsLoading,
    String? decisionsDateFrom,
    String? decisionsDateTo,
    String? decisionsStatus,
    bool? loading,
    bool? acting,
    String? error,
    bool clearError = false,
  }) {
    return ApprovalsState(
      sales: sales ?? this.sales,
      collections: collections ?? this.collections,
      expenses: expenses ?? this.expenses,
      decisions: decisions ?? this.decisions,
      decisionsLoading: decisionsLoading ?? this.decisionsLoading,
      decisionsDateFrom: decisionsDateFrom ?? this.decisionsDateFrom,
      decisionsDateTo: decisionsDateTo ?? this.decisionsDateTo,
      decisionsStatus: decisionsStatus ?? this.decisionsStatus,
      loading: loading ?? this.loading,
      acting: acting ?? this.acting,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class ApprovalsController extends StateNotifier<ApprovalsState> {
  ApprovalsController(this._ref)
      : super(
          ApprovalsState(
            decisionsDateFrom: todayIsoDate(),
            decisionsDateTo: todayIsoDate(),
          ),
        );

  final Ref _ref;
  final _uuid = ClientUuid();

  ApprovalsApi get _api => _ref.read(approvalsApiProvider);

  bool get canApproveSales {
    final perms = _ref.read(authControllerProvider).session?.permissions;
    return perms?.canApproveSales ?? false;
  }

  bool get canApproveCollections {
    final perms = _ref.read(authControllerProvider).session?.permissions;
    return perms?.canApproveDebtManagement ?? false;
  }

  bool get canApproveExpenses {
    return sessionCanApproveExpenses(
      _ref.read(authControllerProvider).session,
    );
  }

  bool get canOpen =>
      canApproveSales || canApproveCollections || canApproveExpenses;

  Future<void> load() async {
    if (!canOpen) {
      state = state.copyWith(
        sales: const [],
        collections: const [],
        expenses: const [],
        loading: false,
      );
      return;
    }
    state = state.copyWith(loading: true, clearError: true);
    try {
      final salesFuture = canApproveSales
          ? _api.listPendingSales()
          : Future.value(const Success(<SaleSummary>[]));
      final collectionsFuture = canApproveCollections
          ? _api.listPendingCollections()
          : Future.value(const Success(<PendingDebtCollection>[]));
      final expensesFuture = canApproveExpenses
          ? _api.listPendingExpenses()
          : Future.value(const Success(<Expense>[]));
      final salesResult = await salesFuture;
      final collectionsResult = await collectionsFuture;
      final expensesResult = await expensesFuture;

      String? error;
      var sales = <SaleSummary>[];
      var collections = <PendingDebtCollection>[];
      var expenses = <Expense>[];
      if (salesResult.isFailure) {
        error = salesResult.when(
          success: (_) => null,
          failure: (e, _) => e.toString(),
        );
      } else {
        sales = salesResult.getOrThrow();
      }
      if (collectionsResult.isFailure) {
        error ??= collectionsResult.when(
          success: (_) => null,
          failure: (e, _) => e.toString(),
        );
      } else {
        collections = collectionsResult.getOrThrow();
      }
      if (expensesResult.isFailure) {
        error ??= expensesResult.when(
          success: (_) => null,
          failure: (e, _) => e.toString(),
        );
      } else {
        expenses = expensesResult.getOrThrow();
      }
      state = state.copyWith(
        sales: sales,
        collections: collections,
        expenses: expenses,
        loading: false,
        error: error,
        clearError: error == null,
      );
    } on Object catch (e) {
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  /// Load decided approval rows for the current date and status filter.
  ///
  /// Defaults to today. The Approvals tab shows other items only: sale
  /// decisions live under Sales and expense decisions under Expenses.
  Future<void> loadDecisions() async {
    state = state.copyWith(decisionsLoading: true, clearError: true);
    final result = await _api.listDecisions(
      dateFrom: state.decisionsDateFrom,
      dateTo: state.decisionsDateTo,
      status: state.decisionsStatus,
      excludeActionTypes: kSaleDecisionActionTypes,
    );
    if (result.isFailure) {
      final err = result.when(
        success: (_) => null,
        failure: (e, _) => e.toString(),
      );
      state = state.copyWith(decisionsLoading: false, error: err);
      return;
    }
    state = state.copyWith(
      decisions: result.getOrThrow(),
      decisionsLoading: false,
      clearError: true,
    );
  }

  Future<void> setDecisionsDateRange({
    required String dateFrom,
    required String dateTo,
  }) async {
    state = state.copyWith(
      decisionsDateFrom: dateFrom,
      decisionsDateTo: dateTo,
    );
    await loadDecisions();
  }

  Future<void> setDecisionsStatus(String status) async {
    state = state.copyWith(decisionsStatus: status);
    await loadDecisions();
  }

  Future<String?> approveSale(int saleId) async {
    state = state.copyWith(acting: true, clearError: true);
    final result = await _api.approveSale(
      saleId,
      idempotencyKey: _uuid.next(),
    );
    state = state.copyWith(acting: false);
    if (result.isFailure) {
      return result.when(
        success: (_) => null,
        failure: (e, _) => e.toString(),
      );
    }
    await load();
    return null;
  }

  Future<String?> rejectSale(int saleId, String reason) async {
    if (reason.trim().isEmpty) return 'Please say why you are returning this sale';
    state = state.copyWith(acting: true, clearError: true);
    final result = await _api.rejectSale(
      saleId: saleId,
      reason: reason,
      idempotencyKey: _uuid.next(),
    );
    state = state.copyWith(acting: false);
    if (result.isFailure) {
      return result.when(
        success: (_) => null,
        failure: (e, _) => e.toString(),
      );
    }
    await load();
    return null;
  }

  Future<String?> approveCollection(int changeId) async {
    state = state.copyWith(acting: true, clearError: true);
    final result = await _api.approveChange(
      changeId,
      idempotencyKey: _uuid.next(),
    );
    state = state.copyWith(acting: false);
    if (result.isFailure) {
      return result.when(
        success: (_) => null,
        failure: (e, _) => e.toString(),
      );
    }
    await load();
    return null;
  }

  Future<String?> rejectCollection(int changeId, String reason) async {
    if (reason.trim().isEmpty) {
      return 'Please say why this collection should not apply';
    }
    state = state.copyWith(acting: true, clearError: true);
    final result = await _api.rejectChange(
      changeId: changeId,
      reason: reason,
      idempotencyKey: _uuid.next(),
    );
    state = state.copyWith(acting: false);
    if (result.isFailure) {
      return result.when(
        success: (_) => null,
        failure: (e, _) => e.toString(),
      );
    }
    await load();
    return null;
  }

  Future<String?> approveExpense(int expenseId) async {
    state = state.copyWith(acting: true, clearError: true);
    final result = await _api.approveExpense(expenseId);
    state = state.copyWith(acting: false);
    if (result.isFailure) {
      return result.when(
        success: (_) => null,
        failure: (e, _) => e.toString(),
      );
    }
    await load();
    return null;
  }

  Future<String?> rejectExpense(int expenseId, String reason) async {
    if (reason.trim().isEmpty) {
      return 'Please say why you are returning this expense';
    }
    state = state.copyWith(acting: true, clearError: true);
    final result = await _api.rejectExpense(
      expenseId: expenseId,
      reason: reason,
    );
    state = state.copyWith(acting: false);
    if (result.isFailure) {
      return result.when(
        success: (_) => null,
        failure: (e, _) => e.toString(),
      );
    }
    await load();
    return null;
  }
}

final approvalsProvider =
    StateNotifierProvider<ApprovalsController, ApprovalsState>((ref) {
      return ApprovalsController(ref);
    });
