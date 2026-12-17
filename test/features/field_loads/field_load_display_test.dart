import 'package:completebyte_pos_mobile/features/field_loads/domain/field_load.dart';
import 'package:completebyte_pos_mobile/features/field_loads/domain/field_load_display.dart';
import 'package:flutter_test/flutter_test.dart';

FieldLoad _load({
  required String status,
  String displayStatus = '',
  int missing = 0,
  int? returned,
}) {
  return FieldLoad(
    id: 1,
    status: status,
    displayStatus: displayStatus,
    agentName: 'Mercy',
    expected: '0.00',
    collected: '0.00',
    lines: [
      FieldLoadLine(
        id: 9,
        productId: 2,
        productName: 'Foam',
        taken: 5,
        sold: 2,
        returned: returned,
        missing: missing == 0 ? null : missing,
        stillOut: 3,
        available: 3,
      ),
    ],
  );
}

void main() {
  test('unit: display status prefers shortage when pending and missing', () {
    expect(fieldLoadDisplayStatus(_load(status: 'open')), 'open');
    expect(
      fieldLoadDisplayStatus(_load(status: 'pending_review', missing: 2)),
      'shortage',
    );
    expect(
      fieldLoadDisplayStatus(
        _load(status: 'pending_review', displayStatus: 'pending_review'),
      ),
      'pending_review',
    );
  });

  test('unit: filter tabs match web awaiting / open / shortage / accepted', () {
    final open = _load(status: 'open');
    final awaiting = _load(status: 'awaiting_issue');
    final short = _load(status: 'pending_review', missing: 1);
    final closed = _load(status: 'accepted');
    expect(fieldLoadMatchesFilter(open, 'all'), isTrue);
    expect(fieldLoadMatchesFilter(open, 'open'), isTrue);
    expect(fieldLoadMatchesFilter(awaiting, 'awaiting'), isTrue);
    expect(fieldLoadMatchesFilter(short, 'shortage'), isTrue);
    expect(fieldLoadMatchesFilter(closed, 'accepted'), isTrue);
    expect(fieldLoadMatchesFilter(open, 'awaiting'), isFalse);
  });

  test('unit: status labels and next-step verbs match mobile design', () {
    expect(fieldLoadStatusLabel('open'), 'In the field');
    expect(fieldLoadStatusLabel('awaiting_issue'), 'Waiting for count');
    expect(fieldLoadStatusLabel('pending_review'), 'Return to check');
    expect(fieldLoadStatusLabel('shortage', shortageUnits: 1), 'Short by 1');
    expect(fieldLoadStatusLabel('accepted'), 'Closed, all counted');
    expect(fieldLoadNextStepLabel('awaiting_issue'), 'Count stock');
    expect(fieldLoadNextStepLabel('pending_review'), 'Check return');
    expect(fieldLoadNextStepLabel('open'), 'Open load');
  });

  test('unit: lifecycle stepper indexes Written through Closed', () {
    expect(fieldLoadLifecycleIndex(_load(status: 'issue_rejected')), 0);
    expect(fieldLoadLifecycleIndex(_load(status: 'awaiting_issue')), 1);
    expect(fieldLoadLifecycleIndex(_load(status: 'open')), 2);
    expect(
      fieldLoadLifecycleIndex(_load(status: 'open'), returning: true),
      3,
    );
    expect(fieldLoadLifecycleIndex(_load(status: 'pending_review')), 3);
    expect(fieldLoadLifecycleIndex(_load(status: 'accepted')), 4);
  });

  test('corrected: return check label Adds up vs mismatch vs enter', () {
    expect(
      fieldLoadReturnCheckLabel(taken: 4, sold: 1, returned: null),
      'Enter count',
    );
    expect(
      fieldLoadReturnCheckLabel(taken: 4, sold: 1, returned: 3),
      'Adds up',
    );
    expect(
      fieldLoadReturnCheckLabel(taken: 4, sold: 1, returned: 2),
      "Doesn't add up",
    );
  });

  test('security: filter helpers never match a null load', () {
    expect(fieldLoadMatchesFilter(null, 'all'), isFalse);
    expect(fieldLoadDisplayStatus(null), 'open');
  });
}
