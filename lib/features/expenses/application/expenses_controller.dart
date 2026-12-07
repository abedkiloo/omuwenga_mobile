import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/result/result.dart';
import '../../auth/domain/auth_session.dart';
import '../data/expenses_api.dart';
import '../domain/expense.dart';

final expensesApiProvider = Provider<ExpensesApi>((ref) {
  return ExpensesApi(ref.watch(apiClientProvider));
});

bool sessionCanApproveExpenses(AuthSession? session) {
  if (session == null) return false;
  if (session.user.isSuperuser) return true;
  final profile = session.profile;
  return profile.isAdmin ||
      profile.isSuperAdmin ||
      profile.role == 'admin' ||
      profile.role == 'super_admin';
}

class ExpensesState {
  const ExpensesState({
    this.items = const [],
    this.categories = const [],
    this.filters = const ExpenseListFilters(),
    this.loading = false,
    this.saving = false,
    this.makerCheckerEnabled = false,
    this.error,
  });

  final List<Expense> items;
  final List<ExpenseCategory> categories;
  final ExpenseListFilters filters;
  final bool loading;
  final bool saving;
  final bool makerCheckerEnabled;
  final String? error;

  ExpensesState copyWith({
    List<Expense>? items,
    List<ExpenseCategory>? categories,
    ExpenseListFilters? filters,
    bool? loading,
    bool? saving,
    bool? makerCheckerEnabled,
    String? error,
    bool clearError = false,
  }) {
    return ExpensesState(
      items: items ?? this.items,
      categories: categories ?? this.categories,
      filters: filters ?? this.filters,
      loading: loading ?? this.loading,
      saving: saving ?? this.saving,
      makerCheckerEnabled: makerCheckerEnabled ?? this.makerCheckerEnabled,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class ExpensesController extends StateNotifier<ExpensesState> {
  ExpensesController(this._ref) : super(const ExpensesState());

  final Ref _ref;
  ExpensesApi get _api => _ref.read(expensesApiProvider);

  Future<void> load({ExpenseListFilters? filters}) async {
    state = state.copyWith(
      loading: true,
      clearError: true,
      filters: filters ?? state.filters,
    );
    final listResult = await _api.list(filters: state.filters);
    final catsResult = await _api.listCategories();
    final mcResult = await _api.makerCheckerEnabled();

    String? error;
    var items = <Expense>[];
    var categories = <ExpenseCategory>[];
    if (listResult.isFailure) {
      error = listResult.when(
        success: (_) => null,
        failure: (e, _) => e.toString(),
      );
    } else {
      items = List<Expense>.from(listResult.getOrThrow());
      // Pending claims first so staff can find what still needs action.
      items.sort((a, b) {
        final aPending = a.isClaim &&
            (a.status == 'pending' || a.status == 'pending_admin');
        final bPending = b.isClaim &&
            (b.status == 'pending' || b.status == 'pending_admin');
        if (aPending != bPending) return aPending ? -1 : 1;
        final byDate = b.expenseDate.compareTo(a.expenseDate);
        if (byDate != 0) return byDate;
        return b.id.compareTo(a.id);
      });
    }
    if (catsResult.isSuccess) {
      categories = catsResult.getOrThrow();
    }
    final makerChecker = mcResult.isSuccess ? mcResult.getOrThrow() : false;

    state = state.copyWith(
      items: items,
      categories: categories,
      makerCheckerEnabled: makerChecker,
      loading: false,
      error: error,
    );
  }

  Future<String?> save({
    required Expense draft,
    int? existingId,
    String? proposalReason,
    List<int>? imageBytes,
    String imageFileName = 'expense.jpg',
    String imageContentType = 'image/jpeg',
  }) async {
    if (draft.description.trim().isEmpty) {
      return 'Enter a description, e.g. Shop rent for September';
    }
    if (draft.categoryId == null || draft.categoryId == 0) {
      return 'Choose a category';
    }
    if (draft.amount <= 0) return 'Enter a valid amount';
    if (draft.expenseDate.trim().isEmpty) return 'Choose the expense date';
    if (state.makerCheckerEnabled &&
        (proposalReason == null || proposalReason.trim().isEmpty)) {
      return 'A reason is required when maker-checker is enabled.';
    }

    state = state.copyWith(saving: true, clearError: true);
    final body = draft.toWriteBody(proposalReason: proposalReason);
    final result = existingId == null
        ? await _api.create(
            body,
            imageBytes: imageBytes,
            imageFileName: imageFileName,
            imageContentType: imageContentType,
          )
        : await _api.update(
            existingId,
            body,
            imageBytes: imageBytes,
            imageFileName: imageFileName,
            imageContentType: imageContentType,
          );
    state = state.copyWith(saving: false);
    if (result.isFailure) {
      return result.when(
        success: (_) => null,
        failure: (e, _) => e.toString(),
      );
    }
    await load();
    return null;
  }

  Future<String?> createCategory(String name, {String description = ''}) async {
    if (name.trim().isEmpty) return 'Enter a category name';
    final result = await _api.createCategory(
      name: name,
      description: description,
    );
    if (result.isFailure) {
      return result.when(
        success: (_) => null,
        failure: (e, _) => e.toString(),
      );
    }
    final created = result.getOrThrow();
    final next = [...state.categories];
    final idx = next.indexWhere((c) => c.id == created.id);
    if (idx >= 0) {
      next[idx] = created;
    } else {
      next.add(created);
    }
    next.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    state = state.copyWith(categories: next);
    return null;
  }

  Future<String?> deleteOrVoid(Expense expense, {String reason = ''}) async {
    state = state.copyWith(saving: true, clearError: true);
    final Result result;
    if (expense.isPosted) {
      if (reason.trim().isEmpty) {
        state = state.copyWith(saving: false);
        return 'Say why you are voiding this expense';
      }
      result = await _api.voidExpense(expense.id, reason);
    } else {
      result = await _api.delete(expense.id);
    }
    state = state.copyWith(saving: false);
    if (result.isFailure) {
      return result.when(
        success: (_) => null,
        failure: (e, _) => e.toString(),
      );
    }
    await load();
    return null;
  }

  /// Send one claim for the signed-in employee.
  ///
  /// [amount] is the text the person typed, such as `250.00`. [description]
  /// is 1–500 characters. [expenseDate] is `YYYY-MM-DD` or blank for today.
  /// Returns null when the claim is saved, or a short error. Does not approve it.
  Future<String?> claim({
    required String amount,
    required String description,
    String expenseDate = '',
  }) async {
    state = state.copyWith(saving: true, clearError: true);
    final result = await _api.claim({
      'amount': amount.trim(),
      'description': description.trim(),
      if (expenseDate.trim().isNotEmpty) 'expense_date': expenseDate.trim(),
      'payment_method': 'cash',
    });
    state = state.copyWith(saving: false);
    if (result.isFailure) {
      return result.when(
        success: (_) => null,
        failure: (e, _) => e.toString(),
      );
    }
    await load();
    return null;
  }

  /// Approve or return a claim this person is allowed to decide.
  ///
  /// [id] is the claim id, 1 or greater. [decision] is `approved` or
  /// `rejected`. [reason] is required when returning, at most 300 characters.
  /// Returns null on success, or a short error.
  Future<String?> decideClaim(int id, String decision, {String reason = ''}) async {
    state = state.copyWith(saving: true, clearError: true);
    final result = await _api.decideClaim(id, decision, reason: reason);
    state = state.copyWith(saving: false);
    if (result.isFailure) {
      return result.when(
        success: (_) => null,
        failure: (e, _) => e.toString(),
      );
    }
    await load();
    return null;
  }

  Future<String?> approve(int id) async {
    state = state.copyWith(saving: true, clearError: true);
    final result = await _api.approve(id);
    state = state.copyWith(saving: false);
    if (result.isFailure) {
      return result.when(
        success: (_) => null,
        failure: (e, _) => e.toString(),
      );
    }
    await load();
    return null;
  }

  Future<String?> reject(int id, String reason) async {
    if (reason.trim().isEmpty) {
      return 'Please say why you are returning this expense';
    }
    state = state.copyWith(saving: true, clearError: true);
    final result = await _api.reject(id, reason);
    state = state.copyWith(saving: false);
    if (result.isFailure) {
      return result.when(
        success: (_) => null,
        failure: (e, _) => e.toString(),
      );
    }
    await load();
    return null;
  }

  /// Marks or clears whether [id] must be entered again.
  ///
  /// Returns an error message, or null when the mark was saved.
  Future<String?> setRedo(int id, bool needsRedo) async {
    state = state.copyWith(saving: true, clearError: true);
    final result = await _api.setRedo(id, needsRedo);
    state = state.copyWith(saving: false);
    if (result.isFailure) {
      return result.when(
        success: (_) => null,
        failure: (e, _) => e.toString(),
      );
    }
    await load();
    return null;
  }

  Future<String?> resubmit(int id) async {
    state = state.copyWith(saving: true, clearError: true);
    final result = await _api.resubmit(id);
    state = state.copyWith(saving: false);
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

final expensesProvider =
    StateNotifierProvider<ExpensesController, ExpensesState>((ref) {
      return ExpensesController(ref);
    });
