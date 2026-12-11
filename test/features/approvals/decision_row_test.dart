import 'package:completebyte_pos_mobile/features/approvals/domain/decision_row.dart';
import 'package:completebyte_pos_mobile/features/expenses/domain/expense.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('isoDay', () {
    test('pads month and day to two digits', () {
      expect(isoDay(DateTime(2026, 3, 4)), '2026-03-04');
    });

    test('keeps two-digit month and day', () {
      expect(isoDay(DateTime(2026, 12, 10)), '2026-12-10');
    });
  });

  group('kSaleDecisionActionTypes', () {
    test('holds sale actions and leaves debt collection out', () {
      expect(kSaleDecisionActionTypes, contains('sale_complete'));
      expect(kSaleDecisionActionTypes, contains('sale_refund'));
      expect(kSaleDecisionActionTypes, contains('sale_rollback'));
      expect(kSaleDecisionActionTypes, isNot(contains('debt_collection')));
    });
  });

  group('DecisionRow.fromPendingChange', () {
    test('maps an approved sale with the requester and checker names', () {
      final row = DecisionRow.fromPendingChange({
        'status': 'approved',
        'action_type': 'sale_complete',
        'entity_repr': 'Sale S-9',
        'made_by_username': 'ann',
        'checked_by_username': 'mo',
        'reason': ' Customer paid ',
        'checked_at': '2026-12-10T09:15:00Z',
      });

      expect(row.approved, isTrue);
      expect(row.kind, 'Sale');
      expect(row.title, 'Sale S-9');
      expect(row.requestedBy, 'ann');
      expect(row.decidedBy, 'mo');
      expect(row.comment, 'Customer paid');
      expect(row.decidedAt, '2026-12-10T09:15:00Z');
    });

    test('uses rejection_reason as the comment for a returned item', () {
      final row = DecisionRow.fromPendingChange({
        'status': 'rejected',
        'action_type': 'sale_refund',
        'entity_repr': '',
        'made_by_username': 'ann',
        'checked_by_username': 'mo',
        'reason': 'Customer asked',
        'rejection_reason': 'Wrong amount',
        'checked_at': '2026-12-10T10:00:00Z',
      });

      expect(row.approved, isFalse);
      expect(row.kind, 'Refund');
      expect(row.comment, 'Wrong amount');
    });

    test('falls back to the action type when there is no entity text', () {
      final row = DecisionRow.fromPendingChange({
        'status': 'approved',
        'action_type': 'sale_rollback',
        'entity_repr': '   ',
      });

      expect(row.title, 'sale_rollback');
      expect(row.kind, 'Rollback');
    });

    test('labels a debt collection decision', () {
      final row = DecisionRow.fromPendingChange({
        'status': 'approved',
        'action_type': 'debt_collection',
        'entity_repr': 'Jane owes 500',
      });

      expect(row.kind, 'Debt collection');
      expect(row.title, 'Jane owes 500');
    });

    test('uses Request as the kind when the action type is blank', () {
      final row = DecisionRow.fromPendingChange({
        'status': 'approved',
        'action_type': '',
      });

      expect(row.kind, 'Request');
    });
  });

  group('DecisionRow.fromExpense', () {
    test('reads the checker and reason from a rejection note', () {
      final expense = Expense.fromJson({
        'id': 4,
        'expense_number': 'EXP-4',
        'description': 'Fuel for van',
        'status': 'rejected',
        'notes': '[Rejected by Mo Admin] Too high\nOriginal note',
        'created_by_name': 'Ann',
        'updated_at': '2026-12-10T11:30:00Z',
      });

      final row = DecisionRow.fromExpense(expense);

      expect(row.approved, isFalse);
      expect(row.kind, 'Expense');
      expect(row.title, 'Fuel for van');
      expect(row.requestedBy, 'Ann');
      expect(row.decidedBy, 'Mo Admin');
      expect(row.comment, 'Too high');
      expect(row.decidedAt, '2026-12-10T11:30:00Z');
    });

    test('uses the approver name and notes for an approved expense', () {
      final expense = Expense.fromJson({
        'id': 5,
        'expense_number': 'EXP-5',
        'description': 'Office supplies',
        'status': 'approved',
        'notes': 'Paper and toner',
        'created_by_name': 'Ann',
        'approved_by_name': 'Mo',
        'updated_at': '2026-12-10T12:00:00Z',
      });

      final row = DecisionRow.fromExpense(expense);

      expect(row.approved, isTrue);
      expect(row.decidedBy, 'Mo');
      expect(row.comment, 'Paper and toner');
    });

    test('falls back to the expense number when the description is blank', () {
      final expense = Expense.fromJson({
        'id': 6,
        'expense_number': 'EXP-6',
        'description': '  ',
        'status': 'approved',
      });

      expect(DecisionRow.fromExpense(expense).title, 'EXP-6');
    });
  });
}
