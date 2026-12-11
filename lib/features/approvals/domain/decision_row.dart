import '../../expenses/domain/expense.dart';

/// Sale-side actions. Their Decisions live under Sales, not Approvals.
const List<String> kSaleDecisionActionTypes = [
  'sale_complete',
  'sale_refund',
  'sale_rollback',
  'sale_completed_edit',
  'sale_backfill',
];

/// Local calendar day as `YYYY-MM-DD`.
String isoDay(DateTime day) {
  return '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}

/// One decided request. Same shape for sales, expenses, and other items.
class DecisionRow {
  const DecisionRow({
    required this.approved,
    required this.kind,
    required this.title,
    required this.requestedBy,
    required this.decidedBy,
    this.comment = '',
    this.decidedAt = '',
  });

  /// True when approved; false when returned or rejected.
  final bool approved;

  /// Short label such as Sale, Refund, or Expense.
  final String kind;
  final String title;
  final String requestedBy;
  final String decidedBy;

  /// Requester reason when approved; checker's reason when rejected.
  final String comment;

  /// Decision time from the server (ISO-8601), or empty.
  final String decidedAt;

  /// Maps one `approvals/pending-changes/my-decisions/` row.
  ///
  /// Uses the serializer's real keys: `made_by_username`,
  /// `checked_by_username`, `entity_repr`, `action_type`, `reason`,
  /// `rejection_reason`, `checked_at`.
  factory DecisionRow.fromPendingChange(Map<String, dynamic> json) {
    final rejected = (json['status'] ?? '').toString() == 'rejected';
    final reason = rejected
        ? (json['rejection_reason'] ?? '').toString()
        : (json['reason'] ?? '').toString();
    return DecisionRow(
      approved: !rejected,
      kind: _kindLabel((json['action_type'] ?? '').toString()),
      title: _firstNonEmpty([json['entity_repr'], json['action_type']]),
      requestedBy: (json['made_by_username'] ?? '').toString(),
      decidedBy: (json['checked_by_username'] ?? '').toString(),
      comment: reason.trim(),
      decidedAt: (json['checked_at'] ?? '').toString(),
    );
  }

  /// Maps an expense that was approved or sent back.
  ///
  /// A rejected expense stores the checker and reason in its notes as
  /// `[Rejected by name] reason`. Approved expenses use `approved_by_name`.
  factory DecisionRow.fromExpense(Expense expense) {
    final rejected = expense.isRejected;
    final note = _parseRejection(expense.notes);
    return DecisionRow(
      approved: !rejected,
      kind: 'Expense',
      title: expense.description.trim().isNotEmpty
          ? expense.description.trim()
          : expense.expenseNumber,
      requestedBy: expense.createdByName ?? '',
      decidedBy: rejected ? note.checker : (expense.approvedByName ?? ''),
      comment: rejected ? note.reason : expense.notes.trim(),
      decidedAt: expense.updatedAt ?? '',
    );
  }
}

class _Rejection {
  const _Rejection(this.checker, this.reason);
  final String checker;
  final String reason;
}

_Rejection _parseRejection(String notes) {
  final match = RegExp(r'\[Rejected by ([^\]]+)\]\s*([^\n]*)').firstMatch(notes);
  if (match == null) return const _Rejection('', '');
  return _Rejection(match.group(1)!.trim(), match.group(2)!.trim());
}

String _kindLabel(String actionType) {
  switch (actionType) {
    case 'sale_complete':
      return 'Sale';
    case 'sale_refund':
      return 'Refund';
    case 'sale_rollback':
      return 'Rollback';
    case 'sale_completed_edit':
      return 'Sale edit';
    case 'sale_backfill':
      return 'Past sale';
    case 'debt_collection':
      return 'Debt collection';
    case '':
      return 'Request';
    default:
      return actionType.replaceAll('_', ' ');
  }
}

String _firstNonEmpty(List<Object?> values) {
  for (final value in values) {
    final text = (value ?? '').toString().trim();
    if (text.isNotEmpty) return text;
  }
  return 'Request';
}
