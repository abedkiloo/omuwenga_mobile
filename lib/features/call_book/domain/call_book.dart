/// One page of the weekly call book.
///
/// The phone asks for customers who still need a call. A recorded result
/// leaves this list until next Monday, or until a call-later time is due.
const int kCallBookPageSize = 10;

const List<String> kCallWeekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
];

/// Monday–Friday label for a weekday index.
///
/// [index] is 0–4. Any other index returns an empty string.
String callWeekdayLabel(int index) {
  if (index < 0 || index > 4) return '';
  return kCallWeekdays[index];
}

/// Calendar-day volume for [day] (same as day-log ``count``).
///
/// Prefers [CallDayCount.calledOnDay]. Falls back to plan [CallDayCount.called]
/// when older payloads omit the field. Never negative.
int callDayRecordedCount(CallDayCount? day) {
  if (day == null) return 0;
  if (day.hasCalledOnDay) {
    return day.calledOnDay < 0 ? 0 : day.calledOnDay;
  }
  return day.called < 0 ? 0 : day.called;
}

/// Day-plan ticker for one weekday: calendar-day called vs still to call.
///
/// [day] is a planner row. When null, returns an empty string.
/// [includeCallable] adds "· N on plan" when the day has people scheduled.
/// Never includes a phone number.
String callDayPlanTicker(CallDayCount? day, {bool includeCallable = false}) {
  if (day == null) return '';
  final called = callDayRecordedCount(day);
  final notCalled = day.notCalled < 0 ? 0 : day.notCalled;
  final base = '$called called · $notCalled not called';
  if (!includeCallable || day.callable <= 0) return base;
  return '$base · ${day.callable} on plan';
}

/// Planner row for [weekday] 0–4 from [summary], or null when missing.
CallDayCount? callDayPlanCounts(CallBookSummary? summary, int weekday) {
  if (summary == null || weekday < 0 || weekday > 4) return null;
  for (final day in summary.days) {
    if (day.weekday == weekday) return day;
  }
  return CallDayCount(
    weekday: weekday,
    callable: 0,
    called: 0,
    calledOnDay: 0,
    hasCalledOnDay: false,
    notCalled: 0,
  );
}

/// Counts for one weekday on the planner.
class CallDayCount {
  const CallDayCount({
    required this.weekday,
    required this.callable,
    required this.called,
    required this.notCalled,
    this.calledOnDay = 0,
    this.hasCalledOnDay = false,
    this.subCounties = const [],
  });

  final int weekday;
  final int callable;

  /// Plan coverage: shops scheduled that weekday already marked this week.
  final int called;

  /// Calendar-day volume for that weekday's date (matches day-log ``count``).
  final int calledOnDay;

  /// True when the API included ``called_on_day`` (even when 0).
  final bool hasCalledOnDay;

  final int notCalled;

  /// Sub-counties on this day, 0–40 names, each 1–100 characters.
  final List<String> subCounties;

  factory CallDayCount.fromJson(Map<String, dynamic> json) {
    int asInt(Object? value) {
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '') ?? 0;
    }

    final rawPlaces = json['sub_counties'];
    final places = rawPlaces is List
        ? [
            for (final item in rawPlaces.take(40))
              if (item != null && item.toString().trim().isNotEmpty)
                item.toString().trim().length > 100
                    ? item.toString().trim().substring(0, 100)
                    : item.toString().trim(),
          ]
        : const <String>[];
    final hasOnDay = json.containsKey('called_on_day');
    return CallDayCount(
      weekday: asInt(json['weekday']).clamp(0, 4),
      callable: asInt(json['callable']),
      called: asInt(json['called']),
      calledOnDay: asInt(json['called_on_day']),
      hasCalledOnDay: hasOnDay,
      notCalled: asInt(json['not_called']),
      subCounties: places,
    );
  }
}

/// Week totals. Counts are 0 or more and do not include a phone number.
class CallBookSummary {
  const CallBookSummary({
    required this.isCallDay,
    required this.weekday,
    required this.callable,
    required this.called,
    required this.notCalled,
    required this.days,
    this.missedLastWeek = 0,
    this.calledToday = 0,
  });

  final bool isCallDay;
  final int weekday;
  final int callable;
  final int called;
  final int notCalled;

  /// Shops not called last week and still pending this week. 0–100000.
  final int missedLastWeek;

  /// People marked on the Nairobi calendar day (in or out of plan). 0–100000.
  final int calledToday;
  final List<CallDayCount> days;

  factory CallBookSummary.fromJson(Map<String, dynamic> json) {
    int asInt(Object? value) {
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '') ?? 0;
    }

    final rawDays = json['days'];
    return CallBookSummary(
      isCallDay: json['is_call_day'] == true,
      weekday: asInt(json['weekday']).clamp(0, 6),
      callable: asInt(json['callable']),
      called: asInt(json['called']),
      notCalled: asInt(json['not_called']),
      missedLastWeek: asInt(json['missed_last_week']),
      calledToday: asInt(json['called_today']),
      days: rawDays is List
          ? [
              for (final item in rawDays)
                if (item is Map)
                  CallDayCount.fromJson(Map<String, dynamic>.from(item)),
            ]
          : const [],
    );
  }
}

/// One customer still on the working list, or a due callback.
class CallBookRow {
  const CallBookRow({
    required this.customerId,
    required this.name,
    required this.phone,
    required this.county,
    required this.subCounty,
    required this.ward,
    required this.weekday,
    required this.calledThisWeek,
    required this.callLaterDue,
    required this.previousSummary,
    this.requestSummary = '',
    this.outcome = '',
    this.followUpOn = '',
    this.followUpAt = '',
    this.heldBy = '',
    this.heldByMe = false,
    this.dayClaim = false,
    this.missedLastWeek = false,
    this.callerChanged = false,
    this.callersThisWeek = const [],
    this.callersLastWeek = const [],
    this.ownerName = '',
    this.contactPerson = '',
    this.customerCode = '',
    this.email = '',
    this.address = '',
    this.city = '',
    this.engagementTier = '',
    this.typicalGoods = const [],
    this.lastPurchasedAt = '',
  });

  final int customerId;
  final String name;
  final String phone;
  final String county;
  final String subCounty;
  final String ward;
  final int weekday;
  final bool calledThisWeek;
  final bool callLaterDue;
  final String previousSummary;

  /// This week's call notes, 0–500 characters. Empty when not yet recorded.
  final String requestSummary;

  /// Latest outcome this week, or empty when still pending.
  final String outcome;

  /// Optional follow-up day `YYYY-MM-DD`, or empty.
  final String followUpOn;

  /// Optional follow-up instant ISO string, or empty.
  final String followUpAt;
  final String heldBy;
  final bool heldByMe;

  /// True when the hold lasts the rest of the Nairobi calendar day.
  final bool dayClaim;

  /// True when nobody called this shop last week.
  final bool missedLastWeek;

  /// True when this week's callers differ from last week's.
  final bool callerChanged;

  /// Caller display names this week, 0–40, each 1–100 characters.
  final List<String> callersThisWeek;

  /// Caller display names last week, 0–40, each 1–100 characters.
  final List<String> callersLastWeek;
  final String ownerName;
  final String contactPerson;
  final String customerCode;
  final String email;
  final String address;
  final String city;
  final String engagementTier;
  final List<String> typicalGoods;
  final String lastPurchasedAt;

  /// Whether another person already selected this customer.
  ///
  /// Returns true when [heldBy] is set and the hold is not this person's.
  bool get blockedForMe => heldBy.isNotEmpty && !heldByMe;

  String get place {
    return [ward, subCounty, county].where((part) => part.isNotEmpty).join(', ');
  }

  factory CallBookRow.fromJson(Map<String, dynamic> json) {
    int asInt(Object? value) {
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '') ?? 0;
    }

    final hold = json['hold'];
    final holdMap = hold is Map ? Map<String, dynamic>.from(hold) : const <String, dynamic>{};
    return CallBookRow(
      customerId: asInt(json['customer_id']),
      name: (json['name'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
      county: (json['county'] ?? '').toString(),
      subCounty: (json['sub_county'] ?? '').toString(),
      ward: (json['ward'] ?? '').toString(),
      weekday: asInt(json['weekday']).clamp(0, 6),
      calledThisWeek: json['called_this_week'] == true,
      callLaterDue: json['call_later_due'] == true,
      previousSummary: (json['previous_summary'] ?? '').toString(),
      requestSummary: (json['request_summary'] ?? '').toString(),
      outcome: (json['outcome'] ?? '').toString(),
      followUpOn: (json['follow_up_on'] ?? '').toString(),
      followUpAt: (json['follow_up_at'] ?? '').toString(),
      heldBy: (holdMap['held_by'] ?? '').toString(),
      heldByMe: holdMap['held_by_me'] == true,
      dayClaim: holdMap['day_claim'] == true,
      missedLastWeek: json['missed_last_week'] == true,
      callerChanged: json['caller_changed'] == true,
      callersThisWeek: _callerNamesFromJson(json['callers_this_week']),
      callersLastWeek: _callerNamesFromJson(json['callers_last_week']),
      ownerName: (json['owner_name'] ?? '').toString(),
      contactPerson: (json['contact_person'] ?? '').toString(),
      customerCode: (json['customer_code'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      address: (json['address'] ?? '').toString(),
      city: (json['city'] ?? '').toString(),
      engagementTier: (json['engagement_tier'] ?? '').toString(),
      typicalGoods: json['typical_goods'] is List
          ? [
              for (final item in (json['typical_goods'] as List).take(12))
                item.toString(),
            ].where((item) => item.isNotEmpty).toList()
          : const [],
      lastPurchasedAt: (json['last_purchased_at'] ?? '').toString(),
    );
  }
}

/// Unique caller display names from an API caller list.
///
/// [raw] is a list of maps with `called_by`, or plain strings. Takes at most
/// 40 names, each trimmed to 100 characters. Empty or null becomes [].
/// Never includes a phone number.
List<String> _callerNamesFromJson(Object? raw) {
  if (raw is! List) return const [];
  final names = <String>[];
  final seen = <String>{};
  for (final item in raw.take(40)) {
    final name = item is Map
        ? (item['called_by'] ?? '').toString().trim()
        : item.toString().trim();
    if (name.isEmpty) continue;
    final clipped = name.length > 100 ? name.substring(0, 100) : name;
    final key = clipped.toLowerCase();
    if (seen.contains(key)) continue;
    seen.add(key);
    names.add(clipped);
  }
  return names;
}

/// Comma-separated caller names, at most five then "+N more".
///
/// [callers] may be 0–40 names. Empty returns ''. Never a phone number.
String callerNamesLine(List<String> callers) {
  if (callers.isEmpty) return '';
  if (callers.length <= 5) return callers.join(', ');
  return '${callers.take(5).join(', ')} +${callers.length - 5} more';
}

/// Short note when last week's callers differ from this week's.
///
/// [row] is a call-book row. Returns one sentence, or empty when unchanged.
String callerChangedLine(CallBookRow row) {
  if (!row.callerChanged) return '';
  final thisWeek = callerNamesLine(row.callersThisWeek);
  final lastWeek = callerNamesLine(row.callersLastWeek);
  if (thisWeek.isEmpty || lastWeek.isEmpty) {
    return 'Different people called this week.';
  }
  return 'This week: $thisWeek. Last week: $lastWeek.';
}

/// Claim message when another person owns the customer for the day.
///
/// [heldBy] is the other person's display name, 0–100 characters.
/// [heldByMe] true means this person owns it. Returns empty when free or
/// held by me. Never includes a phone number.
String dayClaimBlockedLine({
  required String heldBy,
  required bool heldByMe,
}) {
  if (heldByMe || heldBy.trim().isEmpty) return '';
  final name = heldBy.trim().length > 100
      ? heldBy.trim().substring(0, 100)
      : heldBy.trim();
  return '$name claimed this customer for today. Only one person can call them today.';
}

/// One recorded call on a chosen Nairobi calendar day.
class CallDayLogEntry {
  const CallDayLogEntry({
    required this.customerId,
    required this.name,
    required this.calledBy,
    required this.outcome,
    this.requestSummary = '',
    this.calledAt = '',
  });

  final int customerId;
  final String name;
  final String calledBy;
  final String outcome;
  final String requestSummary;
  final String calledAt;

  factory CallDayLogEntry.fromJson(Map<String, dynamic> json) {
    int asInt(Object? value) {
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '') ?? 0;
    }

    return CallDayLogEntry(
      customerId: asInt(json['customer_id']),
      name: (json['name'] ?? '').toString(),
      calledBy: (json['called_by'] ?? '').toString(),
      outcome: (json['outcome'] ?? '').toString(),
      requestSummary: (json['request_summary'] ?? '').toString(),
      calledAt: (json['called_at'] ?? '').toString(),
    );
  }
}

/// Who called on one Nairobi calendar day. Phones are omitted.
class CallDayLog {
  const CallDayLog({
    required this.day,
    required this.count,
    required this.page,
    required this.pageSize,
    required this.callers,
    required this.results,
  });

  final String day;
  final int count;
  final int page;
  final int pageSize;

  /// Unique staff names that day, 0–200.
  final List<String> callers;
  final List<CallDayLogEntry> results;

  factory CallDayLog.fromJson(Map<String, dynamic> json) {
    int asInt(Object? value) {
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '') ?? 0;
    }

    final rawCallers = json['callers'];
    final rawResults = json['results'];
    return CallDayLog(
      day: (json['day'] ?? '').toString(),
      count: asInt(json['count']),
      page: asInt(json['page']) < 1 ? 1 : asInt(json['page']),
      pageSize: asInt(json['page_size']) < 1 ? kCallBookPageSize : asInt(json['page_size']),
      callers: rawCallers is List
          ? [
              for (final item in rawCallers.take(200))
                if (item != null && item.toString().trim().isNotEmpty)
                  item.toString().trim().length > 100
                      ? item.toString().trim().substring(0, 100)
                      : item.toString().trim(),
            ]
          : const [],
      results: rawResults is List
          ? [
              for (final item in rawResults)
                if (item is Map)
                  CallDayLogEntry.fromJson(Map<String, dynamic>.from(item)),
            ]
          : const [],
    );
  }
}

/// Short label for a call outcome code.
///
/// [outcome] is `called`, `ask_later`, `no_answer`, or `unreachable`.
/// Unknown codes return the raw value trimmed to 40 characters.
String callOutcomeLabel(String outcome) {
  switch (outcome.trim().toLowerCase()) {
    case 'called':
      return 'Called';
    case 'ask_later':
      return 'Call later';
    case 'no_answer':
      return 'No answer';
    case 'unreachable':
      return 'Unreachable';
    default:
      final raw = outcome.trim();
      return raw.length > 40 ? raw.substring(0, 40) : raw;
  }
}

/// One county, its sub-counties, and their wards, for the place filter.
///
/// Holds names only. [county] is 1–100 characters. [subCounties] has at most
/// 100 names, each 1–100 characters. [wardsBySubCounty] maps each sub-county
/// name to at most 100 ward names. Never a phone number.
class CallBookLocation {
  const CallBookLocation({
    required this.county,
    this.subCounties = const [],
    this.wardsBySubCounty = const {},
  });

  final String county;
  final List<String> subCounties;
  final Map<String, List<String>> wardsBySubCounty;

  factory CallBookLocation.fromJson(Map<String, dynamic> json) {
    final rawSubs = json['sub_counties'];
    final rawWards = json['wards_by_sub_county'];
    final wardsMap = <String, List<String>>{};
    if (rawWards is Map) {
      for (final entry in rawWards.entries.take(100)) {
        final subName = _clipName(entry.key);
        if (subName.isEmpty || entry.value is! List) continue;
        final list = [
          for (final item in (entry.value as List).take(100))
            if (_clipName(item).isNotEmpty) _clipName(item),
        ];
        if (list.isNotEmpty) wardsMap[subName] = list;
      }
    }
    return CallBookLocation(
      county: _clipName(json['county']),
      subCounties: rawSubs is List
          ? [
              for (final item in rawSubs.take(100))
                if (_clipName(item).isNotEmpty) _clipName(item),
            ]
          : const [],
      wardsBySubCounty: wardsMap,
    );
  }
}

/// Parse the `locations` list, keeping at most 100 counties with a name.
///
/// [raw] is the JSON value. Anything that is not a list returns an empty list.
List<CallBookLocation> _locationsFromJson(Object? raw) {
  if (raw is! List) return const [];
  final out = <CallBookLocation>[];
  for (final item in raw.take(100)) {
    if (item is! Map) continue;
    final location = CallBookLocation.fromJson(Map<String, dynamic>.from(item));
    if (location.county.isNotEmpty) out.add(location);
  }
  return out;
}

/// Trim a name to 100 characters. Null or blank becomes ''.
String _clipName(Object? value) {
  final text = (value ?? '').toString().trim();
  return text.length > 100 ? text.substring(0, 100) : text;
}

/// Sub-county choices for [county] in the place filter.
///
/// [locations] holds at most 100 counties. [county] is 0–100 characters and
/// matches ignoring case. Blank or unknown returns an empty list.
List<String> subCountiesFor(List<CallBookLocation> locations, String county) {
  final key = county.trim().toLowerCase();
  if (key.isEmpty) return const [];
  for (final item in locations) {
    if (item.county.toLowerCase() == key) return item.subCounties;
  }
  return const [];
}

/// Ward choices for [subCounty] inside [county] in the place filter.
///
/// [locations] holds at most 100 counties. [county] and [subCounty] are 0–100
/// characters each and match ignoring case. Blank or unknown returns [].
List<String> wardsFor(
  List<CallBookLocation> locations,
  String county,
  String subCounty,
) {
  final countyKey = county.trim().toLowerCase();
  final subKey = subCounty.trim().toLowerCase();
  if (countyKey.isEmpty || subKey.isEmpty) return const [];
  for (final item in locations) {
    if (item.county.toLowerCase() != countyKey) continue;
    for (final entry in item.wardsBySubCounty.entries) {
      if (entry.key.toLowerCase() == subKey) return entry.value;
    }
  }
  return const [];
}

/// Short label for the chosen place, such as `Nairobi · Westlands · Parklands`.
///
/// [county], [subCounty], and [ward] are 0–100 characters each. Blank parts
/// are skipped. Returns '' when all are blank.
String callPlaceLabel(String county, [String subCounty = '', String ward = '']) {
  return [county, subCounty, ward]
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .join(' · ');
}

/// One server page of the book.
class CallBookPageData {
  const CallBookPageData({
    required this.summary,
    required this.count,
    required this.page,
    required this.pageSize,
    required this.results,
    this.locations = const [],
  });

  final CallBookSummary summary;
  final int count;
  final int page;
  final int pageSize;
  final List<CallBookRow> results;

  /// Counties and sub-counties for the place filter, 0–100 counties. Empty
  /// when the location filter is switched off.
  final List<CallBookLocation> locations;

  factory CallBookPageData.fromJson(Map<String, dynamic> json) {
    int asInt(Object? value) {
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '') ?? 0;
    }

    final raw = json['results'];
    final summaryRaw = json['summary'];
    return CallBookPageData(
      locations: _locationsFromJson(json['locations']),
      summary: summaryRaw is Map
          ? CallBookSummary.fromJson(Map<String, dynamic>.from(summaryRaw))
          : const CallBookSummary(
              isCallDay: false,
              weekday: 0,
              callable: 0,
              called: 0,
              notCalled: 0,
              days: [],
            ),
      count: asInt(json['count']),
      page: asInt(json['page']) < 1 ? 1 : asInt(json['page']),
      pageSize: asInt(json['page_size']) < 1
          ? kCallBookPageSize
          : asInt(json['page_size']),
      results: raw is List
          ? [
              for (final item in raw)
                if (item is Map)
                  CallBookRow.fromJson(Map<String, dynamic>.from(item)),
            ]
          : const [],
    );
  }
}

/// Rows that still belong on the working list.
///
/// A customer who was recorded this week stays off the list. A call-later
/// whose time has been reached stays on it. [rows] may be 0–1000.
List<CallBookRow> visibleCallRows(List<CallBookRow> rows) {
  return [
    for (final row in rows)
      if (row.callLaterDue || !row.calledThisWeek) row,
  ];
}
