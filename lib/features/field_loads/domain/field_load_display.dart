import 'field_load.dart';

/// Filter chips for the field-loads list (mirrors web tabs).
///
/// Each entry is `(id, label, empty)`. Ids are `all`, `awaiting`, `open`,
/// `shortage`, or `accepted`. At most 5 filters.
const List<(String, String, String)> fieldLoadFilters = [
  ('all', 'All', 'No field loads yet.'),
  ('awaiting', 'Needs approval', 'Nothing needs approval.'),
  ('open', 'In the field', 'No loads are out for sale.'),
  ('shortage', 'Shortage', 'No shortages to review.'),
  ('accepted', 'Closed', 'No closed loads.'),
];

/// Lifecycle stepper labels (Written → Closed). Exactly 5 steps.
///
/// Short labels so five steps fit a phone without horizontal overflow.
const List<String> fieldLoadLifecycleLabels = [
  'Written',
  'Count',
  'In field',
  'Return',
  'Closed',
];

/// Screen status. Shortage is a pending count that does not balance.
///
/// [load] may be null (returns `open`). Prefers [FieldLoad.displayStatus]
/// when set; otherwise derives shortage from line missing units.
///
/// Returns one of: `open`, `pending_review`, `shortage`, `accepted`,
/// `awaiting_issue`, `issue_rejected`.
String fieldLoadDisplayStatus(FieldLoad? load) {
  if (load == null) return 'open';
  if (load.displayStatus.isNotEmpty) return load.displayStatus;
  if (load.status == 'accepted' || load.status == 'open') return load.status;
  final short = fieldLoadShortageUnits(load.lines);
  if (load.status == 'pending_review' && short > 0) return 'shortage';
  return load.status.isEmpty ? 'open' : load.status;
}

/// Positive missing units across a load (0 or more).
///
/// [lines] is at most 100. Null or non-positive missing values add nothing.
int fieldLoadShortageUnits(List<FieldLoadLine> lines) {
  var sum = 0;
  for (final line in lines.take(100)) {
    final missing = line.missing ?? 0;
    if (missing > 0) sum += missing;
  }
  return sum;
}

/// Whether one load belongs on the selected filter tab.
///
/// [filter] is `all`, `open`, `awaiting`, `shortage`, or `accepted`.
/// Null [load] matches nothing. `awaiting` covers written, return check,
/// and sent-back loads.
bool fieldLoadMatchesFilter(FieldLoad? load, String filter) {
  if (load == null) return false;
  if (filter.isEmpty || filter == 'all') return true;
  final status = fieldLoadDisplayStatus(load);
  if (filter == 'awaiting') {
    return status == 'awaiting_issue' ||
        status == 'pending_review' ||
        status == 'issue_rejected';
  }
  return status == filter;
}

/// Staff label for a display status.
///
/// [shortageUnits] is used for `shortage` when &gt; 0 (`Short by N`).
/// Unknown statuses return the raw key (0–40 chars typical).
String fieldLoadStatusLabel(String status, {int shortageUnits = 0}) {
  switch (status) {
    case 'open':
      return 'In the field';
    case 'shortage':
      return shortageUnits > 0 ? 'Short by $shortageUnits' : 'Shortage';
    case 'accepted':
      return 'Closed, all counted';
    case 'pending_review':
      return 'Return to check';
    case 'awaiting_issue':
      return 'Waiting for count';
    case 'issue_rejected':
      return 'Sent back';
    default:
      return status;
  }
}

/// List-row next-step cue for [status].
///
/// Returns a short verb (1–20 chars). Unknown statuses return `Open`.
String fieldLoadNextStepLabel(String status) {
  switch (status) {
    case 'awaiting_issue':
      return 'Count stock';
    case 'pending_review':
    case 'shortage':
      return 'Check return';
    case 'open':
      return 'Open load';
    case 'issue_rejected':
      return 'Correct load';
    case 'accepted':
      return 'None';
    default:
      return 'Open';
  }
}

/// 0-based lifecycle step for the stepper (0–4).
///
/// [returning] is true when the agent is on the physical return count screen
/// for an open load. Closed and shortage land on step 4.
int fieldLoadLifecycleIndex(FieldLoad load, {bool returning = false}) {
  final status = fieldLoadDisplayStatus(load);
  if (status == 'accepted' || status == 'shortage') return 4;
  if (status == 'pending_review') return 3;
  if (status == 'open') return returning ? 3 : 2;
  if (status == 'awaiting_issue') return 1;
  if (status == 'issue_rejected') return 0;
  return 0;
}

/// Check column for a return line: Adds up / Doesn't add up / Enter count.
///
/// [returned] null means no count yet. [taken] and [sold] are 0–100000.
String fieldLoadReturnCheckLabel({
  required int taken,
  required int sold,
  int? returned,
}) {
  if (returned == null) return 'Enter count';
  final missing = fieldLoadMissing(taken: taken, sold: sold, returned: returned);
  if (missing == 0) return 'Adds up';
  return "Doesn't add up";
}

/// How many product lines are on a draft or issued load (0 or more).
int fieldLoadItemCount(List<FieldLoadLine>? lines) {
  return lines?.length ?? 0;
}

/// True when any return count differs from taken − sold.
///
/// [returnsMap] maps line id → returned qty. Blank entries are skipped
/// (treated as not yet counted).
bool fieldLoadReturnHasMismatch(
  List<FieldLoadLine> lines,
  Map<int, int?> returnsMap,
) {
  for (final line in lines.take(100)) {
    final returned = returnsMap[line.id];
    if (returned == null) continue;
    final missing = fieldLoadMissing(
      taken: line.taken,
      sold: line.sold,
      returned: returned,
    );
    if (missing != null && missing != 0) return true;
  }
  return false;
}

/// Carrying summary for a list row, e.g. `3 products`.
///
/// [lines] is 0–100. Returns `1 product` or `N products`.
String fieldLoadCarryingLabel(List<FieldLoadLine> lines) {
  final n = lines.length;
  return n == 1 ? '1 product' : '$n products';
}
