/// One leave or sick-day request from the employees leave API.
class LeaveRequest {
  const LeaveRequest({
    required this.id,
    required this.userId,
    required this.kind,
    required this.day,
    required this.note,
    required this.status,
    required this.requesterName,
    required this.decisionNote,
    required this.decidedByName,
    required this.decidedAt,
    required this.canDecide,
  });

  /// Positive leave request id.
  final int id;

  /// Employee user id (1+), or 0 when the API omitted it.
  final int userId;

  /// `leave` (annual / day off) or `sick`.
  final String kind;

  /// Day as `YYYY-MM-DD`.
  final String day;

  /// Staff note, 0–300 characters.
  final String note;

  /// `pending`, `approved`, or `rejected`.
  final String status;

  final String requesterName;
  final String decisionNote;
  final String decidedByName;

  /// ISO datetime or empty.
  final String decidedAt;
  final bool canDecide;

  bool get isPending => status == 'pending';
  bool get isApproved => status == 'approved';
  bool get isRejected => status == 'rejected';
  bool get isSick => kind == 'sick';

  /// Human kind label for lists and detail.
  String get kindLabel => isSick ? 'Sick leave' : 'Annual leave';

  /// Status pill copy matching the web leave UI.
  String get statusLabel {
    if (isApproved) return 'Approved';
    if (isRejected) return 'Declined';
    return 'Waiting';
  }

  factory LeaveRequest.fromJson(Map<String, dynamic> json) {
    return LeaveRequest(
      id: _asInt(json['id']),
      userId: _asInt(json['user_id']),
      kind: (json['kind'] ?? 'leave').toString(),
      day: (json['day'] ?? '').toString(),
      note: (json['note'] ?? '').toString(),
      status: (json['status'] ?? 'pending').toString(),
      requesterName: (json['requester_name'] ?? '').toString(),
      decisionNote: (json['decision_note'] ?? '').toString(),
      decidedByName: (json['decided_by_name'] ?? '').toString(),
      decidedAt: (json['decided_at'] ?? '').toString(),
      canDecide: json['can_decide'] == true,
    );
  }
}

/// Monthly day-off allowance for the signed-in person.
class LeaveAllowance {
  const LeaveAllowance({
    required this.limit,
    required this.used,
    required this.remaining,
    required this.custom,
    required this.month,
  });

  /// Shop or personal limit, 0–31.
  final int limit;
  final int used;
  final int remaining;
  final bool custom;

  /// `YYYY-MM`.
  final String month;

  factory LeaveAllowance.fromJson(Map<String, dynamic> json) {
    return LeaveAllowance(
      limit: _asInt(json['limit']),
      used: _asInt(json['used']),
      remaining: _asInt(json['remaining']),
      custom: json['custom'] == true,
      month: (json['month'] ?? '').toString(),
    );
  }
}

/// List payload: rows + own allowance + whether settings are allowed.
class LeaveListPayload {
  const LeaveListPayload({
    required this.results,
    this.allowance,
    this.canConfigure = false,
  });

  final List<LeaveRequest> results;
  final LeaveAllowance? allowance;
  final bool canConfigure;

  factory LeaveListPayload.fromJson(Map<String, dynamic> json) {
    final raw = json['results'];
    final rows = <LeaveRequest>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          rows.add(LeaveRequest.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    LeaveAllowance? allowance;
    final allowRaw = json['allowance'];
    if (allowRaw is Map) {
      allowance = LeaveAllowance.fromJson(Map<String, dynamic>.from(allowRaw));
    }
    return LeaveListPayload(
      results: rows,
      allowance: allowance,
      canConfigure: json['can_configure'] == true,
    );
  }
}

/// One person in the leave allowance settings list.
class LeavePersonAllowance {
  const LeavePersonAllowance({
    required this.id,
    required this.name,
    this.monthlyLeaveDays,
    required this.effective,
  });

  final int id;
  final String name;

  /// Personal override, or null when using the shop default.
  final int? monthlyLeaveDays;

  /// Effective days (0–31) after override/shop default.
  final int effective;

  factory LeavePersonAllowance.fromJson(Map<String, dynamic> json) {
    final custom = json['monthly_leave_days'];
    return LeavePersonAllowance(
      id: _asInt(json['id']),
      name: (json['name'] ?? '').toString(),
      monthlyLeaveDays: custom == null ? null : _asInt(custom),
      effective: _asInt(json['effective']),
    );
  }
}

/// Shop allowance + people for the settings screen.
class LeaveAllowanceConfig {
  const LeaveAllowanceConfig({
    required this.shopDays,
    required this.people,
  });

  /// Shop default, 0–31.
  final int shopDays;
  final List<LeavePersonAllowance> people;

  factory LeaveAllowanceConfig.fromJson(Map<String, dynamic> json) {
    final raw = json['people'];
    final people = <LeavePersonAllowance>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          people.add(
            LeavePersonAllowance.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    return LeaveAllowanceConfig(
      shopDays: _asInt(json['shop_days']),
      people: people,
    );
  }
}

/// One cell in the team coverage week grid.
class LeaveCoverageCell {
  const LeaveCoverageCell({
    required this.status,
    this.leaveId,
    this.kind = '',
  });

  /// `working`, `asked`, `leave`, or `rest`.
  final String status;
  final int? leaveId;
  final String kind;

  factory LeaveCoverageCell.fromJson(Map<String, dynamic> json) {
    final id = json['leave_id'];
    return LeaveCoverageCell(
      status: (json['status'] ?? 'working').toString(),
      leaveId: id == null ? null : _asInt(id),
      kind: (json['kind'] ?? '').toString(),
    );
  }
}

/// One staff row in the coverage grid.
class LeaveCoverageStaff {
  const LeaveCoverageStaff({
    required this.userId,
    required this.name,
    required this.role,
    required this.cells,
  });

  final int userId;
  final String name;
  final String role;

  /// Keyed by ISO date (`YYYY-MM-DD`).
  final Map<String, LeaveCoverageCell> cells;

  factory LeaveCoverageStaff.fromJson(Map<String, dynamic> json) {
    final cells = <String, LeaveCoverageCell>{};
    final raw = json['cells'];
    if (raw is Map) {
      raw.forEach((key, value) {
        if (value is Map) {
          cells[key.toString()] = LeaveCoverageCell.fromJson(
            Map<String, dynamic>.from(value),
          );
        }
      });
    }
    return LeaveCoverageStaff(
      userId: _asInt(json['user_id']),
      name: (json['name'] ?? '').toString(),
      role: (json['role'] ?? '').toString(),
      cells: cells,
    );
  }
}

/// Monday–Sunday coverage payload.
class LeaveCoverageWeek {
  const LeaveCoverageWeek({
    required this.weekStart,
    required this.weekEnd,
    required this.days,
    required this.staff,
  });

  final String weekStart;
  final String weekEnd;
  final List<String> days;
  final List<LeaveCoverageStaff> staff;

  factory LeaveCoverageWeek.fromJson(Map<String, dynamic> json) {
    final days = <String>[];
    final rawDays = json['days'];
    if (rawDays is List) {
      for (final d in rawDays) {
        days.add(d.toString());
      }
    }
    final staff = <LeaveCoverageStaff>[];
    final rawStaff = json['staff'];
    if (rawStaff is List) {
      for (final item in rawStaff) {
        if (item is Map) {
          staff.add(
            LeaveCoverageStaff.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    return LeaveCoverageWeek(
      weekStart: (json['week_start'] ?? '').toString(),
      weekEnd: (json['week_end'] ?? '').toString(),
      days: days,
      staff: staff,
    );
  }
}

int _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('$value') ?? 0;
}
