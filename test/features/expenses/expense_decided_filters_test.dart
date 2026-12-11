import 'package:completebyte_pos_mobile/features/expenses/domain/expense.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ExpenseListFilters decided dates', () {
    test('sends decided_from and decided_to in the query', () {
      const filters = ExpenseListFilters(
        status: 'approved',
        decidedFrom: '2026-12-10',
        decidedTo: '2026-12-10',
      );

      final q = filters.toQuery();

      expect(q['status'], 'approved');
      expect(q['decided_from'], '2026-12-10');
      expect(q['decided_to'], '2026-12-10');
    });

    test('leaves decided bounds out when they are blank', () {
      const filters = ExpenseListFilters(status: 'rejected');

      final q = filters.toQuery();

      expect(q.containsKey('decided_from'), isFalse);
      expect(q.containsKey('decided_to'), isFalse);
    });

    test('copyWith keeps the decided bounds unless changed', () {
      const base = ExpenseListFilters(
        decidedFrom: '2026-12-01',
        decidedTo: '2026-12-10',
      );

      final changed = base.copyWith(status: 'approved');

      expect(changed.decidedFrom, '2026-12-01');
      expect(changed.decidedTo, '2026-12-10');
      expect(changed.status, 'approved');
    });
  });
}
