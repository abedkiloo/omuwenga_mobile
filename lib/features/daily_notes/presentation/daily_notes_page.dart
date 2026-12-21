import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/media/image_upload_guard.dart';
import '../../../core/theme/app_colors.dart';
import '../../../design_system/buttons/cb_primary_button.dart';
import '../../../design_system/chrome/cb_bounded_sheet.dart';
import '../../../design_system/chrome/cb_surface_card.dart';
import '../../../design_system/chrome/notes_field.dart';
import '../../../design_system/states/async_states.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/auth_session.dart';
import '../../expenses/application/expenses_controller.dart';
import '../application/daily_notes_controllers.dart';
import '../domain/approval_return.dart';
import '../domain/daily_note.dart';

bool _reviewEnabled(WidgetRef ref) {
  final features = ref.watch(authControllerProvider).session?.features;
  if (features == null) return true;
  return features.isEnabled('daily_notes', 'note_review');
}

bool _canAssign(AuthSession? session) {
  if (session == null) return false;
  return sessionCanAssignDailyNotes(
    viewAll: session.permissions.canViewAllDailyNotes,
    isAdmin: session.profile.isAdmin,
    isSuperAdmin: session.profile.isSuperAdmin,
    isSuperuser: session.user.isSuperuser,
  );
}

Future<bool?> _showBoundedSheet(BuildContext context, Widget child) {
  return showCbBoundedSheet<bool>(context: context, builder: (_) => child);
}

class DailyNotesPage extends ConsumerStatefulWidget {
  const DailyNotesPage({super.key});

  @override
  ConsumerState<DailyNotesPage> createState() => _DailyNotesPageState();
}

class _DailyNotesPageState extends ConsumerState<DailyNotesPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final session = ref.read(authControllerProvider).session;
      ref
          .read(dailyNotesProvider.notifier)
          .load(loadStaff: _canAssign(session));
    });
  }

  Future<void> _addNote({bool everyone = false}) async {
    final created = await _showBoundedSheet(
      context,
      _NoteEditorSheet(assignEveryone: everyone),
    );
    if (created == true && mounted) {
      await ref.read(dailyNotesProvider.notifier).load();
    }
  }

  Future<void> _openNote(DailyNote note) async {
    final changed = await _showBoundedSheet(
      context,
      _NoteDetailSheet(note: note),
    );
    if (changed == true && mounted) {
      await ref.read(dailyNotesProvider.notifier).load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dailyNotesProvider);
    final session = ref.watch(authControllerProvider).session;
    final userId = session?.user.id;
    final viewAll = session?.permissions.canViewAllDailyNotes ?? false;
    final canAssign = _canAssign(session);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Daily notes'),
        actions: [
          IconButton(
            key: const Key('daily_notes_refresh'),
            onPressed: () => ref
                .read(dailyNotesProvider.notifier)
                .load(loadStaff: canAssign),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: (session?.permissions.canCreateDailyNotes ?? true)
          ? FloatingActionButton(
              key: const Key('daily_notes_add'),
              onPressed: () => _addNote(),
              child: const Icon(Icons.add),
            )
          : null,
      body: state.loading && state.notes.isEmpty && state.tasks.isEmpty
          ? const LoadingState(label: 'Loading notes…')
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFFFCFDFE),
                        Color(0xFFF4F8FC),
                        Color(0xFFEEF3F8),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(AppColors.radiusSm),
                    border: Border.all(
                      color: AppColors.border.withValues(alpha: 0.9),
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x1A0D2C54),
                        blurRadius: 28,
                        offset: Offset(0, 14),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                Text(
                  state.date,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
                if (canAssign)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: OutlinedButton.icon(
                        key: const Key('daily_notes_everyone'),
                        onPressed: () => _addNote(everyone: true),
                        icon: const Icon(Icons.groups_outlined),
                        label: const Text('Note for everyone'),
                      ),
                    ),
                  ),
                if (state.error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      state.error!,
                      key: const Key('daily_notes_error'),
                      style: const TextStyle(color: AppColors.destructive),
                    ),
                  ),
                const SizedBox(height: 14),
                Text(
                  'TASKS',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.mutedForeground,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
                if (state.tasks.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('No tasks for this day.'),
                  ),
                for (final task in state.tasks)
                  if (task.requiresEditFix)
                    ListTile(
                      key: Key('daily_task_${task.id}'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        task.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: _taskSubtitle(task).isEmpty
                          ? null
                          : Text(
                              _taskSubtitle(task),
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                            ),
                      trailing: FilledButton(
                        key: Key('daily_task_open_sale_${task.id}'),
                        onPressed: () {
                          final path = rejectionFixPath(
                            content: task.description,
                            title: task.title,
                          );
                          if (path != null) context.go(path);
                        },
                        child: Text(
                          task.requiresDebtCollectionFix
                              ? 'Fix collection'
                              : 'Open sale',
                        ),
                      ),
                    )
                  else if (task.requiresExpenseResubmit)
                    ListTile(
                      key: Key('daily_task_${task.id}'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        task.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: _taskSubtitle(task).isEmpty
                          ? null
                          : Text(
                              _taskSubtitle(task),
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                            ),
                      trailing: FilledButton(
                        key: Key('daily_task_resubmit_expense_${task.id}'),
                        onPressed: () async {
                          final expenseId = rejectedExpenseId(
                            content: task.description,
                            title: task.title,
                          );
                          if (expenseId == null) return;
                          final err = await ref
                              .read(expensesProvider.notifier)
                              .resubmit(expenseId);
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                err ?? 'Expense sent back for approval',
                              ),
                            ),
                          );
                          if (err == null) {
                            await ref.read(dailyNotesProvider.notifier).load();
                          }
                        },
                        child: const Text('Resubmit'),
                      ),
                    )
                  else
                    CheckboxListTile(
                      key: Key('daily_task_${task.id}'),
                      contentPadding: EdgeInsets.zero,
                      value: task.isDone,
                      title: Text(
                        task.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: _taskSubtitle(task).isEmpty
                          ? null
                          : Text(
                              _taskSubtitle(task),
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                            ),
                      onChanged: (_) => ref
                          .read(dailyNotesProvider.notifier)
                          .toggleTask(task.id),
                    ),
                const SizedBox(height: 18),
                Text(
                  'NOTES',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.mutedForeground,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 440,
                  child: ListView(
                    key: const Key('daily_notes_board'),
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final column in kNoteBoardColumns)
                        _NoteBoardColumn(
                          columnId: column.id,
                          title: column.title,
                          notes: notesForBoardColumn(state.notes, column.id),
                          userId: userId,
                          viewAll: viewAll,
                          onOpen: _openNote,
                        ),
                    ],
                  ),
                ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

String _noteMeta(DailyNote note) {
  final audience = noteAudienceLabel(note);
  final carry = carriedOverLabel(note.daysCarriedOver);
  final parts = <String>[
    priorityLabel(note.priority),
    if (audience.isEmpty) note.kindLabel else '${note.kindLabel} · $audience',
    if (carry.isNotEmpty) carry,
  ];
  return parts.join(' · ');
}

String _taskSubtitle(DailyTaskItem task) {
  final carry = carriedOverLabel(task.daysCarriedOver);
  if (task.description.isEmpty) return carry;
  if (carry.isEmpty) return task.description;
  return '${task.description}\n$carry';
}

class _NoteBoardColumn extends ConsumerWidget {
  const _NoteBoardColumn({
    required this.columnId,
    required this.title,
    required this.notes,
    required this.userId,
    required this.viewAll,
    required this.onOpen,
  });

  final String columnId;
  final String title;
  final List<DailyNote> notes;
  final int? userId;
  final bool viewAll;
  final ValueChanged<DailyNote> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      key: Key('daily_notes_column_$columnId'),
      width: 288,
      margin: const EdgeInsets.only(right: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.surface.withValues(alpha: 0.72),
            AppColors.soft.withValues(alpha: 0.85),
          ],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border.withValues(alpha: 0.85)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x140D2C54),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Text(
                    '${notes.length}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.mutedForeground,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: notes.isEmpty
                ? Center(
                    child: Text(
                      'No notes here',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.mutedForeground,
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: notes.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final note = notes[index];
                      final preview = notePreviewText(note.content, maxLen: 96);
                      return _NoteBoardCard(
                        note: note,
                        preview: preview,
                        columnId: columnId,
                        userId: userId,
                        viewAll: viewAll,
                        onOpen: onOpen,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _NoteBoardCard extends ConsumerWidget {
  const _NoteBoardCard({
    required this.note,
    required this.preview,
    required this.columnId,
    required this.userId,
    required this.viewAll,
    required this.onOpen,
  });

  final DailyNote note;
  final String preview;
  final String columnId;
  final int? userId;
  final bool viewAll;
  final ValueChanged<DailyNote> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sticky = note.isSticky;
    final canToggle = canToggleDailyNote(note, userId, viewAll: viewAll);
    return CbSurfaceCard(
      key: Key('daily_note_${note.id}'),
      padding: EdgeInsets.zero,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              width: 3.5,
              color: sticky
                  ? AppColors.secondary
                  : AppColors.primary.withValues(alpha: 0.35),
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!note.requiresEditFix)
                    Checkbox(
                      key: Key('daily_note_tick_${note.id}'),
                      value: note.isDone,
                      onChanged: canToggle
                          ? (_) => ref
                              .read(dailyNotesProvider.notifier)
                              .toggleNote(note.id)
                          : null,
                    ),
                  Expanded(
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: Key('daily_note_open_${note.id}'),
                        onTap: () => onOpen(note),
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.only(top: 2, bottom: 2),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                note.title.isEmpty
                                    ? note.kindLabel
                                    : note.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                  height: 1.25,
                                  decoration: note.isDone
                                      ? TextDecoration.lineThrough
                                      : null,
                                  color: note.isDone
                                      ? AppColors.mutedForeground
                                      : AppColors.foreground,
                                ),
                              ),
                              if (preview.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  preview,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: AppColors.mutedForeground,
                                        height: 1.45,
                                      ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  Text(
                    note.kindLabel,
                    style: const TextStyle(
                      color: AppColors.mutedForeground,
                      fontWeight: FontWeight.w600,
                      fontSize: 11,
                    ),
                  ),
                  if (note.needsReview)
                    Text(
                      'Needs review',
                      key: Key('note_review_waiting_${note.id}'),
                      style: const TextStyle(
                        color: AppColors.mutedForeground,
                        fontWeight: FontWeight.w600,
                        fontSize: 11,
                      ),
                    ),
                  if (carriedOverLabel(note.daysCarriedOver).isNotEmpty)
                    Chip(
                      label: Text(carriedOverLabel(note.daysCarriedOver)),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  if (canToggle)
                    for (final column in kNoteBoardColumns)
                      if (column.id != columnId)
                        ActionChip(
                          key: Key(
                            'daily_note_move_${note.id}_${column.id}',
                          ),
                          label: Text(column.title),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => ref
                              .read(dailyNotesProvider.notifier)
                              .moveNote(note.id, column.id),
                        ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoteDetailSheet extends ConsumerWidget {
  const _NoteDetailSheet({required this.note});

  final DailyNote note;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authControllerProvider).session;
    final userId = session?.user.id;
    final viewAll = session?.permissions.canViewAllDailyNotes ?? false;
    final canToggle = canToggleDailyNote(note, userId, viewAll: viewAll);
    final canEdit = canEditDailyNote(note, userId);
    final acting = ref.watch(dailyNotesProvider).acting;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        Text(
          note.title.isEmpty ? note.kindLabel : note.title,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(note.content),
        if (note.hasImage) ...[
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.network(
              note.imageUrl!,
              height: 180,
              width: double.infinity,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const Padding(
                padding: EdgeInsets.all(12),
                child: Text('Could not load note image'),
              ),
            ),
          ),
        ],
        const SizedBox(height: 8),
        Text(
          _noteMeta(note),
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: AppColors.mutedForeground),
        ),
        const SizedBox(height: 16),
        if (_reviewEnabled(ref) && note.isDone)
          _NoteReviewBox(
            note: note,
            userId: userId,
            canAsk: viewAll ||
                userId == note.authorId ||
                userId == note.assignedToId,
          ),
        if (note.requiresEditFix)
          CbPrimaryButton(
            key: const Key('daily_note_open_sale'),
            label: note.requiresDebtCollectionFix
                ? 'Fix collection'
                : 'Open sale',
            onPressed: () {
              final path = rejectionFixPath(
                content: note.content,
                title: note.title,
              );
              if (path != null) {
                Navigator.pop(context);
                context.go(path);
              }
            },
          )
        else if (canToggle)
          CbPrimaryButton(
            key: const Key('daily_note_complete'),
            label: note.isDone ? 'Mark as open' : 'Complete note',
            onPressed: acting
                ? null
                : () async {
                    final ok = await ref
                        .read(dailyNotesProvider.notifier)
                        .toggleNote(note.id);
                    if (ok && context.mounted) {
                      Navigator.pop(context, true);
                    }
                  },
          ),
        if (canEdit)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton(
              key: const Key('daily_note_edit'),
              onPressed: () async {
                final updated = await showCbBoundedSheet<bool>(
                  context: context,
                  builder: (_) => _NoteEditorSheet(existing: note),
                );
                if (updated == true && context.mounted) {
                  Navigator.pop(context, true);
                }
              },
              child: const Text('Edit note'),
            ),
          ),
      ],
    );
  }
}

class _NoteReviewBox extends ConsumerStatefulWidget {
  const _NoteReviewBox({
    required this.note,
    required this.userId,
    required this.canAsk,
  });

  final DailyNote note;
  final int? userId;
  final bool canAsk;

  @override
  ConsumerState<_NoteReviewBox> createState() => _NoteReviewBoxState();
}

class _NoteReviewBoxState extends ConsumerState<_NoteReviewBox> {
  final _comment = TextEditingController();
  int? _personId;

  @override
  void initState() {
    super.initState();
    if (widget.canAsk) {
      Future.microtask(
        () => ref.read(dailyNotesProvider.notifier).loadReviewers(),
      );
    }
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final note = widget.note;
    final reviewers = ref.watch(dailyNotesProvider).reviewers;
    final acting = ref.watch(dailyNotesProvider).acting;
    NoteReview? mine;
    for (final row in note.reviews) {
      if (row.reviewerId == widget.userId && row.isPending) {
        mine = row;
        break;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final row in note.reviews)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              row.isPending
                  ? '${row.reviewerName} · Needs review'
                  : '${row.reviewerName} · Reviewed${row.comment.isEmpty ? '' : ' · ${row.comment}'}',
            ),
          ),
        if (mine != null) ...[
          TextField(
            key: Key('note_review_comment_${note.id}'),
            controller: _comment,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: 'What you saw',
              isDense: true,
            ),
          ),
          OutlinedButton(
            key: Key('note_review_finish_${note.id}'),
            onPressed: acting
                ? null
                : () async {
                    final ok = await ref
                        .read(dailyNotesProvider.notifier)
                        .completeReview(note.id, mine!.id, _comment.text);
                    if (ok && context.mounted) Navigator.pop(context, true);
                  },
            child: const Text('Mark reviewed'),
          ),
        ],
        if (widget.canAsk && reviewers.isNotEmpty) ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            key: Key('note_review_person_${note.id}'),
            initialValue: _personId,
            decoration: const InputDecoration(
              labelText: 'Ask someone to review',
              isDense: true,
            ),
            items: [
              for (final person in reviewers)
                DropdownMenuItem(value: person.id, child: Text(person.displayName)),
            ],
            onChanged: (value) => setState(() => _personId = value),
          ),
          OutlinedButton(
            key: Key('note_review_ask_${note.id}'),
            onPressed: acting || _personId == null
                ? null
                : () async {
                    final ok = await ref
                        .read(dailyNotesProvider.notifier)
                        .requestReview(note.id, _personId!);
                    if (ok && context.mounted) Navigator.pop(context, true);
                  },
            child: const Text('Ask them to review'),
          ),
        ],
        const SizedBox(height: 12),
      ],
    );
  }
}

class _NoteEditorSheet extends ConsumerStatefulWidget {
  const _NoteEditorSheet({this.existing, this.assignEveryone = false});

  final DailyNote? existing;
  final bool assignEveryone;

  @override
  ConsumerState<_NoteEditorSheet> createState() => _NoteEditorSheetState();
}

class _NoteEditorSheetState extends ConsumerState<_NoteEditorSheet> {
  late final TextEditingController _content;
  late final TextEditingController _title;
  late String _priority;
  late bool _sticky;
  late bool _assignToRole;
  late bool _assignToAll;
  int? _assignedTo;
  int? _assignedRole;
  Uint8List? _imageBytes;
  String? _imageName;
  String _imageContentType = 'image/jpeg';

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _content = TextEditingController(text: existing?.content ?? '');
    _title = TextEditingController(text: existing?.title ?? '');
    _priority = normalizePriority(existing?.priority);
    _sticky = existing?.isSticky ?? false;
    _assignToAll = widget.assignEveryone && existing == null;
    _assignToRole = !_assignToAll && (existing?.assignedRoleId != null);
    _assignedTo = existing?.assignedToId;
    _assignedRole = existing?.assignedRoleId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_canAssign(ref.read(authControllerProvider).session)) {
        ref.read(dailyNotesProvider.notifier).loadAssignees();
      }
    });
  }

  @override
  void dispose() {
    _content.dispose();
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 70,
      maxWidth: 1280,
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    try {
      final prepared = await ImageUploadGuard.prepareForUpload(
        bytes,
        preferredName: file.name,
      );
      setState(() {
        _imageBytes = prepared.bytes;
        _imageName = prepared.fileName;
        _imageContentType = prepared.contentType;
      });
    } on ImageUploadException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dailyNotesProvider);
    final canAssign = _canAssign(ref.watch(authControllerProvider).session);
    final editing = widget.existing != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
              Text(
                editing ? 'Edit note' : 'Add note',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              TextField(
                key: const Key('daily_note_title'),
                controller: _title,
                decoration: const InputDecoration(
                  labelText: 'Title (optional)',
                ),
              ),
              notesField(
                key: const Key('daily_note_content'),
                controller: _content,
                label: 'Note',
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Note image (optional)'),
                subtitle: Text(
                  _imageBytes != null
                      ? (_imageName ?? 'Image selected')
                      : (widget.existing?.hasImage == true
                          ? 'Existing image kept — tap to replace'
                          : 'Add a photo — not required'),
                ),
                trailing: Icon(
                  _imageBytes != null || widget.existing?.hasImage == true
                      ? Icons.image_outlined
                      : Icons.add_photo_alternate_outlined,
                ),
                onTap: () {
                  FocusScope.of(context).unfocus();
                  _pickImage();
                },
              ),
              if (_imageBytes != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(
                    _imageBytes!,
                    height: 140,
                    fit: BoxFit.cover,
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() {
                      _imageBytes = null;
                      _imageName = null;
                      _imageContentType = 'image/jpeg';
                      _imageName = null;
                    }),
                    child: const Text('Remove selected image'),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                'Priority',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in const [
                    (kPriorityHigh, 'Highest', Icons.priority_high),
                    (kPriorityMedium, 'Medium', Icons.radio_button_checked),
                    (kPriorityLow, 'Less', Icons.arrow_downward),
                  ])
                    ChoiceChip(
                      key: Key('daily_note_priority_${entry.$1}'),
                      avatar: Icon(entry.$3, size: 16),
                      label: Text(entry.$2),
                      selected: _priority == entry.$1,
                      selectedColor: entry.$1 == kPriorityHigh
                          ? const Color(0xFFFFCDD2)
                          : entry.$1 == kPriorityLow
                              ? const Color(0xFFCFD8DC)
                              : const Color(0xFFFFE0B2),
                      onSelected: (_) => setState(() => _priority = entry.$1),
                    ),
                ],
              ),
              SwitchListTile(
                key: const Key('daily_note_sticky'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Must tick'),
                subtitle: const Text(kMustTickLabel),
                value: _sticky,
                onChanged: (v) => setState(() => _sticky = v),
              ),
              if (canAssign) ...[
                const SizedBox(height: 8),
                Container(
                  key: const Key('daily_note_assign_section'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                    borderRadius: BorderRadius.circular(8),
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withValues(alpha: 0.35),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _sticky ? '$kAssignSectionLabel *' : kAssignSectionLabel,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        kAssignHelper,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ChoiceChip(
                            key: const Key('daily_note_assign_person'),
                            label: const Text(kAssignModeSomeone),
                            selected: !_assignToRole && !_assignToAll,
                            onSelected: (_) => setState(() {
                              _assignToRole = false;
                              _assignToAll = false;
                              _assignedRole = null;
                            }),
                          ),
                          ChoiceChip(
                            key: const Key('daily_note_assign_role'),
                            label: const Text(kAssignModeRole),
                            selected: _assignToRole,
                            onSelected: (_) => setState(() {
                              _assignToRole = true;
                              _assignToAll = false;
                              _assignedTo = null;
                            }),
                          ),
                          if (!editing)
                            ChoiceChip(
                              key: const Key('daily_note_assign_everyone'),
                              label: const Text(kAssignModeEveryone),
                              selected: _assignToAll,
                              onSelected: (_) => setState(() {
                                _assignToAll = true;
                                _assignToRole = false;
                                _assignedTo = null;
                                _assignedRole = null;
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (_assignToAll)
                        const Text(kAssignEveryoneHint)
                      else if (!_assignToRole) ...[
                        Builder(
                          builder: (context) {
                            final staffIds = {
                              for (final s in state.staff) s.id,
                            };
                            final currentOk =
                                _assignedTo != null && staffIds.contains(_assignedTo);
                            final existingName =
                                widget.existing?.assignedToName.trim() ?? '';
                            return DropdownButtonFormField<int?>(
                              key: ValueKey(
                                'daily_note_assignee_${state.staff.length}_$_assignedTo',
                              ),
                              initialValue: _assignedTo,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: kAssignModeSomeone,
                              ),
                              items: [
                                const DropdownMenuItem<int?>(
                                  value: null,
                                  child: Text(
                                    kAssignPersonPlaceholder,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (_assignedTo != null && !currentOk)
                                  DropdownMenuItem<int?>(
                                    value: _assignedTo,
                                    child: Text(
                                      existingName.isNotEmpty
                                          ? existingName
                                          : 'Staff #$_assignedTo',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                for (final s in state.staff)
                                  DropdownMenuItem<int?>(
                                    value: s.id,
                                    child: Text(
                                      s.displayName,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: (v) => setState(() => _assignedTo = v),
                            );
                          },
                        ),
                      ] else
                        Builder(
                          builder: (context) {
                            final roleIds = {
                              for (final r in state.roles) r.id,
                            };
                            final currentOk = _assignedRole != null &&
                                roleIds.contains(_assignedRole);
                            final existingRole =
                                widget.existing?.assignedRoleName.trim() ?? '';
                            return DropdownButtonFormField<int?>(
                              key: ValueKey(
                                'daily_note_role_${state.roles.length}_$_assignedRole',
                              ),
                              initialValue: _assignedRole,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: kAssignModeRole,
                              ),
                              items: [
                                const DropdownMenuItem<int?>(
                                  value: null,
                                  child: Text(
                                    kAssignRolePlaceholder,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (_assignedRole != null && !currentOk)
                                  DropdownMenuItem<int?>(
                                    value: _assignedRole,
                                    child: Text(
                                      existingRole.isNotEmpty
                                          ? existingRole
                                          : 'Role #$_assignedRole',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                for (final r in state.roles)
                                  DropdownMenuItem<int?>(
                                    value: r.id,
                                    child: Text(
                                      r.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: (v) =>
                                  setState(() => _assignedRole = v),
                            );
                          },
                        ),
                      if (_sticky)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text(kAssignStickyRequired),
                        ),
                    ],
                  ),
                ),
              ] else if (_sticky)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(kMustTickSelf),
                ),
              if (state.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    state.error!,
                    style: const TextStyle(color: AppColors.destructive),
                  ),
                ),
              const SizedBox(height: 16),
            ],
            ),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: CbPrimaryButton(
              key: const Key('daily_note_save'),
              label: editing ? 'Update note' : 'Save note',
              onPressed: state.acting
                  ? null
                  : () async {
                      final messenger = ScaffoldMessenger.of(context);
                      if (!stickyAssignAudienceSelected(
                        isSticky: _sticky,
                        canAssign: canAssign,
                        assignToRole: _assignToRole,
                        assignToAll: _assignToAll,
                        allowEveryone: !editing,
                        assignedTo: _assignedTo,
                        assignedRole: _assignedRole,
                      )) {
                        messenger.showSnackBar(
                          const SnackBar(content: Text(kAssignStickyValidation)),
                        );
                        return;
                      }
                      final notifier = ref.read(dailyNotesProvider.notifier);
                      final ok = editing
                          ? await notifier.updateNote(
                              id: widget.existing!.id,
                              content: _content.text,
                              title: _title.text,
                              priority: _priority,
                              isSticky: _sticky,
                              assignedTo: _assignToRole ? null : _assignedTo,
                              assignedRole: _assignToRole
                                  ? _assignedRole
                                  : null,
                              imageBytes: _imageBytes,
                              imageFileName: _imageName ?? 'note.jpg',
                              imageContentType: _imageContentType,
                            )
                          : await notifier.createNote(
                              content: _content.text,
                              title: _title.text,
                              priority: _priority,
                              isSticky: _sticky,
                              assignedTo: _assignToRole || _assignToAll
                                  ? null
                                  : _assignedTo,
                              assignedRole: _assignToRole
                                  ? _assignedRole
                                  : null,
                              assignToAll: _assignToAll,
                              imageBytes: _imageBytes,
                              imageFileName: _imageName ?? 'note.jpg',
                              imageContentType: _imageContentType,
                            );
                      if (ok && context.mounted) {
                        Navigator.pop(context, true);
                      }
                    },
            ),
          ),
        ),
      ],
    );
  }
}
