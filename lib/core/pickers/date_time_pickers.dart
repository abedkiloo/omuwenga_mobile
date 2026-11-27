import 'package:flutter/material.dart';

/// Opens the calendar so a person can choose a day.
///
/// [initial] is the day the calendar opens on. [first] and [last] are the
/// earliest and latest days, inclusive. A day outside that range is pulled
/// back inside it. Cancel returns null. Does not save anything.
Future<DateTime?> pickCalendarDate(
  BuildContext context, {
  required DateTime initial,
  required DateTime first,
  required DateTime last,
}) {
  var start = DateTime(initial.year, initial.month, initial.day);
  final earliest = DateTime(first.year, first.month, first.day);
  final latest = DateTime(last.year, last.month, last.day);
  if (start.isBefore(earliest)) start = earliest;
  if (start.isAfter(latest)) start = latest;
  return showDatePicker(
    context: context,
    initialDate: start,
    firstDate: earliest,
    lastDate: latest,
    initialEntryMode: DatePickerEntryMode.calendar,
  );
}

/// Opens the clock so a person can choose an hour and minute.
///
/// [initial] is the time on the dial, 00:00–23:59. The clock uses 24-hour
/// time. Cancel returns null. Does not save anything.
Future<TimeOfDay?> pickClockTime(
  BuildContext context, {
  required TimeOfDay initial,
}) {
  return showTimePicker(
    context: context,
    initialTime: initial,
    initialEntryMode: TimePickerEntryMode.dial,
    builder: (context, child) {
      return MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child ?? const SizedBox.shrink(),
      );
    },
  );
}

/// Calendar day as `YYYY-MM-DD`.
///
/// [day] is any date. The year is four digits. Month and day are two digits.
///
/// Returns a string of 10 characters.
String formatIsoDate(DateTime day) {
  final year = day.year.toString().padLeft(4, '0');
  final month = day.month.toString().padLeft(2, '0');
  final date = day.day.toString().padLeft(2, '0');
  return '$year-$month-$date';
}

/// Clock time as `HH:MM`.
///
/// [time] is an hour 0–23 and a minute 0–59.
///
/// Returns a string of 5 characters.
String formatClock(TimeOfDay time) {
  final hour = time.hour.clamp(0, 23).toString().padLeft(2, '0');
  final minute = time.minute.clamp(0, 59).toString().padLeft(2, '0');
  return '$hour:$minute';
}
