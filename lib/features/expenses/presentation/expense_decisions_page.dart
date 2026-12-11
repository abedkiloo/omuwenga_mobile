import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../approvals/domain/decision_row.dart';
import '../../approvals/presentation/decisions_list_body.dart';
import '../application/expenses_controller.dart';
import '../domain/expense.dart';

/// Expense decisions: expenses that were approved or sent back.
///
/// Opened from Expenses. Dates default to today (decided today). Salespeople
/// only see expenses they raised (the server enforces this).
class ExpenseDecisionsPage extends ConsumerStatefulWidget {
  const ExpenseDecisionsPage({super.key});

  @override
  ConsumerState<ExpenseDecisionsPage> createState() =>
      _ExpenseDecisionsPageState();
}

class _ExpenseDecisionsPageState extends ConsumerState<ExpenseDecisionsPage> {
  String _dateFrom = isoDay(DateTime.now());
  String _dateTo = isoDay(DateTime.now());
  String _status = 'all';
  bool _loading = false;
  String? _error;
  List<DecisionRow> _rows = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  ExpenseListFilters _filters(String status) {
    return ExpenseListFilters(
      status: status,
      decidedFrom: _dateFrom,
      decidedTo: _dateTo,
    );
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final api = ref.read(expensesApiProvider);
    final statuses =
        _status == 'all' ? const ['approved', 'rejected'] : [_status];
    final results = await Future.wait([
      for (final status in statuses)
        api.list(filters: _filters(status), pageSize: 100),
    ]);
    if (!mounted) return;

    final rows = <DecisionRow>[];
    String? error;
    for (final result in results) {
      result.when(
        success: (items) {
          rows.addAll(items.map(DecisionRow.fromExpense));
        },
        failure: (e, _) {
          error = e.toString();
        },
      );
    }
    rows.sort((a, b) => b.decidedAt.compareTo(a.decidedAt));
    setState(() {
      _loading = false;
      _rows = rows;
      _error = error;
    });
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final current = isFrom ? _dateFrom : _dateTo;
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(current) ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isFrom) {
        _dateFrom = isoDay(picked);
      } else {
        _dateTo = isoDay(picked);
      }
    });
    await _load();
  }

  Future<void> _toggleToday() async {
    final today = isoDay(DateTime.now());
    final isToday = _dateFrom == today && _dateTo == today;
    setState(() {
      _dateFrom = isToday ? '' : today;
      _dateTo = isToday ? '' : today;
    });
    await _load();
  }

  Future<void> _setStatus(String status) async {
    setState(() => _status = status);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Expense decisions')),
      body: DecisionsListBody(
        rows: _rows,
        loading: _loading,
        error: _error,
        dateFrom: _dateFrom,
        dateTo: _dateTo,
        status: _status,
        intro: 'Expenses that were approved or sent back, with the checker and any reason.',
        emptyText: 'No expense decisions for this filter.',
        onPickFrom: () => _pickDate(isFrom: true),
        onPickTo: () => _pickDate(isFrom: false),
        onToggleToday: _toggleToday,
        onStatus: _setStatus,
        onRefresh: _load,
      ),
    );
  }
}
