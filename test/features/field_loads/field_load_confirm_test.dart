import 'package:completebyte_pos_mobile/features/field_loads/domain/field_load_confirm.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('save confirm names the item count', () {
    expect(confirmSaveFieldLoadMessage(3), contains('3 items'));
    expect(confirmSaveFieldLoadMessage(1), contains('1 item'));
  });

  test('approve issue confirm asks about units', () {
    expect(confirmApproveIssueMessage(2), contains('approve these units'));
  });

  test('return and accept use outlier wording when mismatched', () {
    expect(
      confirmSubmitReturnMessage(itemCount: 3, hasMismatch: true),
      contains('not matching'),
    );
    expect(
      confirmAcceptReturnMessage(itemCount: 3, hasMismatchOrShortage: true),
      contains('not matching with unit returned'),
    );
    expect(
      confirmAcceptReturnMessage(itemCount: 1, hasMismatchOrShortage: false),
      contains('1 item'),
    );
  });
}
