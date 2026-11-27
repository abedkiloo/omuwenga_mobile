import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:completebyte_pos_mobile/core/pickers/date_time_pickers.dart';

void main() {
  test('a calendar day and a clock time keep a fixed shape', () {
    expect(formatIsoDate(DateTime(2026, 11, 24)), '2026-11-24');
    expect(formatClock(const TimeOfDay(hour: 9, minute: 5)), '09:05');
    expect(formatClock(const TimeOfDay(hour: 23, minute: 59)), '23:59');
    expect(formatClock(const TimeOfDay(hour: 0, minute: 0)), '00:00');
  });
}
