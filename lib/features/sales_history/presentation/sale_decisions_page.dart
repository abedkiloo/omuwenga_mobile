import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../approvals/application/approvals_controller.dart';
import '../../approvals/domain/decision_row.dart';
import '../../approvals/presentation/decisions_list_body.dart';

/// Sale decisions: approved and returned sales, refunds, and rollbacks.
///
/// Opened from Sales. Dates default to today. Salespeople only see decisions
/// that concern them or items they actioned (the server enforces this).
class SaleDecisionsPage extends ConsumerStatefulWidget {
  const SaleDecisionsPage({super.key});

  @override
  ConsumerState<SaleDecisionsPage> createState() => _SaleDecisionsPageState();
}

class _SaleDecisionsPageState extends ConsumerState<SaleDecisionsPage> {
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

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await ref.read(approvalsApiProvider).listDecisions(
          dateFrom: _dateFrom,
          dateTo: _dateTo,
          status: _status,
          actionTypes: kSaleDecisionActionTypes,
        );
    if (!mounted) return;
    setState(() {
      _loading = false;
      result.when(
        success: (items) {
          _rows = items.map(DecisionRow.fromPendingChange).toList();
        },
        failure: (e, _) {
          _error = e.toString();
        },
      );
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
      appBar: AppBar(title: const Text('Sale decisions')),
      body: DecisionsListBody(
        rows: _rows,
        loading: _loading,
        error: _error,
        dateFrom: _dateFrom,
        dateTo: _dateTo,
        status: _status,
        intro: 'Approved and returned sales, refunds, and rollbacks.',
        emptyText: 'No sale decisions for this filter.',
        onPickFrom: () => _pickDate(isFrom: true),
        onPickTo: () => _pickDate(isFrom: false),
        onToggleToday: _toggleToday,
        onStatus: _setStatus,
        onRefresh: _load,
      ),
    );
  }
}
