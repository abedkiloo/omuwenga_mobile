import 'approval_return.dart';

const kPriorityHigh = 'high';
const kPriorityMedium = 'medium';
const kPriorityLow = 'low';

String normalizePriority(dynamic value) {
  final raw = (value ?? '').toString().trim().toLowerCase();
  if (raw == kPriorityHigh || raw == kPriorityMedium || raw == kPriorityLow) {
    return raw;
  }
  return kPriorityMedium;
}

String priorityLabel(String priority) {
  switch (normalizePriority(priority)) {
    case kPriorityHigh:
      return 'Highest';
    case kPriorityLow:
      return 'Less';
    default:
      return 'Medium';
  }
}

class DailyNote {
  const DailyNote({
    required this.id,
    required this.noteDate,
    this.title = '',
    required this.content,
    this.priority = kPriorityMedium,
    this.isSticky = false,
    this.isDone = false,
    this.inProgress = false,
    this.boardColumn = 'todo',
    this.completedAt,
    this.authorId,
    this.authorName = '',
    this.assignedToId,
    this.assignedToName = '',
    this.assignedRoleId,
    this.assignedRoleName = '',
    this.daysCarriedOver = 0,
    this.imageUrl,
    this.reviews = const [],
  });

  final int id;
  final String noteDate;
  final String title;
  final String content;
  final String priority;
  final bool isSticky;
  final bool isDone;
  final bool inProgress;
  final String boardColumn;
  final String? completedAt;
  final int? authorId;
  final String authorName;
  final int? assignedToId;
  final String assignedToName;
  final int? assignedRoleId;
  final String assignedRoleName;
  final int daysCarriedOver;
  final String? imageUrl;
  final List<NoteReview> reviews;

  bool get needsReview => reviews.any((row) => row.isPending);

  bool get hasImage => (imageUrl ?? '').trim().isNotEmpty;

  bool get isGeneral => !isSticky;
  bool get requiresSaleFix =>
      noticeRequiresSaleFix(content: content, title: title);
  bool get requiresDebtCollectionFix =>
      noticeRequiresDebtCollectionFix(content: content, title: title);
  bool get requiresEditFix =>
      noticeRequiresEditFix(content: content, title: title);
  bool get requiresExpenseResubmit =>
      noticeRequiresExpenseResubmit(content: content, title: title);
  String get kindLabel {
    if (requiresSaleFix) return 'Fix sale';
    if (requiresDebtCollectionFix) return 'Fix collection';
    if (requiresExpenseResubmit) return 'Resubmit expense';
    return isSticky ? 'Must tick' : 'Note';
  }

  factory DailyNote.fromJson(Map<String, dynamic> json) {
    return DailyNote(
      id: (json['id'] as num).toInt(),
      noteDate: (json['note_date'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      content: (json['content'] ?? '').toString(),
      priority: normalizePriority(json['priority']),
      isSticky: json['is_sticky'] == true,
      isDone: json['is_done'] == true,
      inProgress: json['in_progress'] == true,
      boardColumn: parseNoteBoardColumn(json),
      completedAt: json['completed_at']?.toString(),
      authorId: (json['author'] as num?)?.toInt(),
      authorName: (json['author_name'] ?? json['author_username'] ?? '')
          .toString(),
      assignedToId: (json['assigned_to'] as num?)?.toInt(),
      assignedToName:
          (json['assigned_to_name'] ?? json['assigned_to_username'] ?? '')
              .toString(),
      assignedRoleId: (json['assigned_role'] as num?)?.toInt(),
      assignedRoleName: (json['assigned_role_name'] ?? '').toString(),
      daysCarriedOver: parseDaysCarriedOver(json['days_carried_over']),
      imageUrl: json['image_url']?.toString(),
      reviews: parseNoteReviews(json['reviews']),
    );
  }
}

/// One person asked to look at a finished note.
class NoteReview {
  const NoteReview({
    required this.id,
    required this.reviewerId,
    required this.reviewerName,
    this.status = 'pending',
    this.comment = '',
  });

  final int id;
  final int reviewerId;
  final String reviewerName;
  final String status;
  final String comment;

  bool get isPending => status != 'reviewed';

  factory NoteReview.fromJson(Map<String, dynamic> json) {
    return NoteReview(
      id: (json['id'] as num?)?.toInt() ?? 0,
      reviewerId: (json['reviewer_id'] as num?)?.toInt() ?? 0,
      reviewerName: (json['reviewer_name'] ?? '').toString(),
      status: (json['status'] ?? 'pending').toString(),
      comment: (json['comment'] ?? '').toString(),
    );
  }
}

/// At most five review rows. A missing or odd payload is an empty list.
List<NoteReview> parseNoteReviews(Object? raw) {
  if (raw is! List) return const [];
  final rows = <NoteReview>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final row = NoteReview.fromJson(Map<String, dynamic>.from(item));
    if (row.id < 1 || row.reviewerId < 1) continue;
    rows.add(row);
    if (rows.length >= 5) break;
  }
  return rows;
}

class DailyTaskItem {
  const DailyTaskItem({
    required this.id,
    required this.taskDate,
    required this.title,
    this.description = '',
    this.priority = kPriorityMedium,
    this.isDone = false,
    this.authorId,
    this.assignedToId,
    this.assignedToName = '',
    this.daysCarriedOver = 0,
  });

  final int id;
  final String taskDate;
  final String title;
  final String description;
  final String priority;
  final bool isDone;
  final int? authorId;
  final int? assignedToId;
  final String assignedToName;
  final int daysCarriedOver;

  bool get requiresSaleFix =>
      noticeRequiresSaleFix(content: description, title: title);

  bool get requiresDebtCollectionFix =>
      noticeRequiresDebtCollectionFix(content: description, title: title);

  bool get requiresEditFix =>
      noticeRequiresEditFix(content: description, title: title);

  bool get requiresExpenseResubmit =>
      noticeRequiresExpenseResubmit(content: description, title: title);

  factory DailyTaskItem.fromJson(Map<String, dynamic> json) {
    return DailyTaskItem(
      id: (json['id'] as num).toInt(),
      taskDate: (json['task_date'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      priority: normalizePriority(json['priority']),
      isDone: json['is_done'] == true,
      authorId: (json['author'] as num?)?.toInt(),
      assignedToId: (json['assigned_to'] as num?)?.toInt(),
      assignedToName:
          (json['assigned_to_name'] ?? json['assigned_to_username'] ?? '')
              .toString(),
      daysCarriedOver: parseDaysCarriedOver(json['days_carried_over']),
    );
  }
}

class DailyStaffOption {
  const DailyStaffOption({
    required this.id,
    required this.displayName,
  });

  final int id;
  final String displayName;

  factory DailyStaffOption.fromJson(Map<String, dynamic> json) {
    return DailyStaffOption(
      id: (json['id'] as num).toInt(),
      displayName: (json['display_name'] ?? json['username'] ?? '').toString(),
    );
  }
}

class DailyRoleOption {
  const DailyRoleOption({
    required this.id,
    required this.name,
  });

  final int id;
  final String name;

  factory DailyRoleOption.fromJson(Map<String, dynamic> json) {
    return DailyRoleOption(
      id: (json['id'] as num).toInt(),
      name: (json['name'] ?? '').toString(),
    );
  }
}

const kNoteBoardColumns = [
  (id: 'todo', title: 'To do'),
  (id: 'doing', title: 'Doing'),
  (id: 'past', title: 'Past'),
];

String parseNoteBoardColumn(Map<String, dynamic> json) {
  // Done always wins — Mark done must land in Past even with a stale
  // board_column / in_progress flag on the payload.
  if (json['is_done'] == true) return 'past';
  final raw = (json['board_column'] ?? '').toString().trim().toLowerCase();
  if (raw == 'todo' || raw == 'doing' || raw == 'past') return raw;
  if (json['in_progress'] == true) return 'doing';
  return 'todo';
}

List<DailyNote> notesForBoardColumn(Iterable<DailyNote> notes, String column) {
  return [for (final n in notes) if (n.boardColumn == column) n];
}

/// Open tasks first, then done — mirrors web ``sortDailyTasks``.
///
/// [tasks] may be empty. Returns a new list; does not mutate [tasks].
List<DailyTaskItem> sortDailyTasks(Iterable<DailyTaskItem> tasks) {
  final rows = List<DailyTaskItem>.from(tasks);
  rows.sort((a, b) {
    if (a.isDone != b.isDone) return a.isDone ? 1 : -1;
    return b.id.compareTo(a.id);
  });
  return rows;
}

/// Same gate as web `userMayViewAllDailyNotes` / `canAssignToOthers`.
bool sessionCanAssignDailyNotes({
  required bool viewAll,
  bool isAdmin = false,
  bool isSuperAdmin = false,
  bool isSuperuser = false,
}) {
  return viewAll || isAdmin || isSuperAdmin || isSuperuser;
}

/// Shared assign / must-tick copy (keep in sync with web `dailyNotesAssignCopy.js`).
const kAssignSectionLabel = 'Assign to';
const kAssignModeSomeone = 'Someone';
const kAssignModeRole = 'Everyone in a role';
const kAssignModeEveryone = 'Everyone';
const kAssignPersonPlaceholder = 'Select staff member…';
const kAssignRolePlaceholder = 'Select role…';
const kAssignEveryoneHint =
    'Sends a copy to every active staff member in the system.';
const kAssignHelper =
    'Pick who should see and action this note. Optional for a personal journal; required when Must tick is on.';
const kAssignStickyRequired =
    'Must-tick notes need a person, a role, or everyone so someone can tick them.';
const kAssignStickyValidation =
    'Assign this note to a person, a role, or everyone.';
const kMustTickLabel =
    'Must tick — the person assigned cannot use the system until they tick this';
const kMustTickSelf = 'This note will block you until you tick it.';

String noteAudienceLabel(DailyNote note) {
  final role = note.assignedRoleName.trim();
  final person = note.assignedToName.trim();
  if (role.isNotEmpty && person.isNotEmpty) {
    return 'Assigned to $role · $person';
  }
  if (role.isNotEmpty) return 'Assigned to $role';
  if (person.isNotEmpty) return 'Assigned to $person';
  return '';
}

/// True when sticky notes for assigners have a concrete audience selected.
bool stickyAssignAudienceSelected({
  required bool isSticky,
  required bool canAssign,
  required bool assignToRole,
  required bool assignToAll,
  required bool allowEveryone,
  int? assignedTo,
  int? assignedRole,
}) {
  if (!isSticky || !canAssign) return true;
  if (!assignToRole && !assignToAll && assignedTo != null) return true;
  if (assignToRole && assignedRole != null) return true;
  if (allowEveryone && assignToAll) return true;
  return false;
}

int parseDaysCarriedOver(dynamic value) {
  if (value is num) {
    final days = value.toInt();
    return days > 0 ? days : 0;
  }
  final parsed = int.tryParse(value?.toString() ?? '');
  if (parsed == null || parsed <= 0) return 0;
  return parsed;
}

String carriedOverLabel(int days) {
  if (days <= 0) return '';
  if (days == 1) return 'Carried over 1 day';
  return 'Carried over $days days';
}

/// One-line preview for note list rows (Apple Notes–style secondary line).
String notePreviewText(String? content, {int maxLen = 110}) {
  final raw = (content ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (raw.isEmpty) return '';
  final limit = maxLen > 24 ? maxLen : 110;
  if (raw.length <= limit) return raw;
  return '${raw.substring(0, limit - 1).trimRight()}…';
}

List<DailyNote> unresolvedStickyNotes(Iterable<DailyNote> notes) {
  return [for (final n in notes) if (n.isSticky && !n.isDone) n];
}

bool hasBlockingStickyNotes(Iterable<DailyNote> notes) {
  return unresolvedStickyNotes(notes).isNotEmpty;
}

bool canToggleDailyNote(DailyNote note, int? userId, {bool viewAll = false}) {
  if (note.requiresEditFix) return false;
  if (viewAll) return true;
  if (userId == null) return false;
  return note.authorId == userId || note.assignedToId == userId;
}

bool canEditDailyNote(DailyNote note, int? userId) {
  if (userId == null) return false;
  return note.authorId == userId;
}

List<DailyNote> unresolvedInboxNotes(Iterable<DailyNote> notes) {
  return [for (final n in notes) if (!n.isDone) n];
}

bool hasInboxNotes(Iterable<DailyNote> notes) {
  return unresolvedInboxNotes(notes).isNotEmpty;
}

String todayIsoDate([DateTime? now]) {
  final d = now ?? DateTime.now();
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}

Map<String, dynamic> createNotePayload({
  required String noteDate,
  required String content,
  String title = '',
  String priority = kPriorityMedium,
  bool isSticky = false,
  int? assignedTo,
  int? assignedRole,
  bool assignToAll = false,
  String? boardColumn,
}) {
  return {
    'note_date': noteDate,
    'title': title.trim(),
    'content': content.trim(),
    'priority': normalizePriority(priority),
    'is_sticky': isSticky,
    if (assignedTo != null) 'assigned_to': assignedTo,
    if (assignedRole != null) 'assigned_role': assignedRole,
    if (assignToAll) 'assign_to_all': true,
    if (boardColumn != null && boardColumn.isNotEmpty)
      'board_column': boardColumn,
  };
}
