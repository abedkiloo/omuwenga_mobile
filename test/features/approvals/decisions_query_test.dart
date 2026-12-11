import 'package:completebyte_pos_mobile/features/approvals/data/approvals_api.dart';
import 'package:completebyte_pos_mobile/features/approvals/domain/decision_row.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ApprovalsApi.decisionsQuery', () {
    test('sends only the page size when no filters are set', () {
      expect(ApprovalsApi.decisionsQuery(), {'page_size': '100'});
    });

    test('status all means no status filter', () {
      final q = ApprovalsApi.decisionsQuery(status: 'all');
      expect(q.containsKey('status'), isFalse);
    });

    test('keeps a specific status', () {
      final q = ApprovalsApi.decisionsQuery(status: 'rejected');
      expect(q['status'], 'rejected');
    });

    test('sends both decision dates when set', () {
      final q = ApprovalsApi.decisionsQuery(
        dateFrom: '2026-12-10',
        dateTo: '2026-12-10',
      );
      expect(q['date_from'], '2026-12-10');
      expect(q['date_to'], '2026-12-10');
    });

    test('leaves out blank dates', () {
      final q = ApprovalsApi.decisionsQuery(dateFrom: '  ', dateTo: '');
      expect(q.containsKey('date_from'), isFalse);
      expect(q.containsKey('date_to'), isFalse);
    });

    test('joins the include list with commas', () {
      final q = ApprovalsApi.decisionsQuery(
        actionTypes: const ['sale_complete', 'sale_refund'],
      );
      expect(q['action_type'], 'sale_complete,sale_refund');
      expect(q.containsKey('exclude_action_type'), isFalse);
    });

    test('joins the exclude list with commas for the Approvals tab', () {
      final q = ApprovalsApi.decisionsQuery(
        excludeActionTypes: kSaleDecisionActionTypes,
      );
      expect(q['exclude_action_type'], kSaleDecisionActionTypes.join(','));
      expect(q.containsKey('action_type'), isFalse);
    });
  });
}
