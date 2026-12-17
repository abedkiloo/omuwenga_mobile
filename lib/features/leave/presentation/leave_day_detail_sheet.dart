import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../design_system/buttons/cb_primary_button.dart';
import '../domain/leave.dart';

/// Shows staff note, status, manager note, and optional approve/decline.
///
/// Decline requires a non-blank note to staff. Both notes stay visible after
/// a decision.
Future<void> showLeaveDayDetail(
  BuildContext context, {
  required LeaveRequest row,
  Future<String?> Function(String decision, String note)? onDecide,
  bool deciding = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.background,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) {
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: _LeaveDayDetailBody(
          row: row,
          onDecide: onDecide,
          deciding: deciding,
        ),
      );
    },
  );
}

class _LeaveDayDetailBody extends StatefulWidget {
  const _LeaveDayDetailBody({
    required this.row,
    this.onDecide,
    this.deciding = false,
  });

  final LeaveRequest row;
  final Future<String?> Function(String decision, String note)? onDecide;
  final bool deciding;

  @override
  State<_LeaveDayDetailBody> createState() => _LeaveDayDetailBodyState();
}

class _LeaveDayDetailBodyState extends State<_LeaveDayDetailBody> {
  final _noteCtrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _decide(String decision) async {
    final onDecide = widget.onDecide;
    if (onDecide == null || _busy) return;
    final note = _noteCtrl.text.trim();
    if (decision == 'rejected' && note.isEmpty) {
      setState(() => _error = 'Add a note to staff when you decline.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await onDecide(decision, note);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final theme = Theme.of(context);
    final canDecide = row.canDecide && widget.onDecide != null;
    final managerNote = row.decisionNote.trim();

    return SafeArea(
      child: SingleChildScrollView(
        key: const Key('leave_day_detail'),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.mutedForeground.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '${row.kindLabel} · ${row.day}',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Chip(
                label: Text(row.statusLabel),
                visualDensity: VisualDensity.compact,
              ),
            ),
            const SizedBox(height: 12),
            _kv('Requested by', row.requesterName.isEmpty ? '—' : row.requesterName),
            _kv(
              'Decided by',
              row.decidedByName.isEmpty
                  ? '—'
                  : row.decidedAt.isEmpty
                      ? row.decidedByName
                      : '${row.decidedByName} · ${row.decidedAt.length >= 10 ? row.decidedAt.substring(0, 10) : row.decidedAt}',
            ),
            const SizedBox(height: 12),
            Text(
              'Note from staff',
              style: theme.textTheme.labelSmall?.copyWith(
                color: AppColors.mutedForeground,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              row.note.trim().isEmpty ? 'No note' : '“${row.note.trim()}”',
              key: const Key('leave_staff_note'),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            Text(
              'Note from manager',
              style: theme.textTheme.labelSmall?.copyWith(
                color: AppColors.mutedForeground,
              ),
            ),
            const SizedBox(height: 4),
            if (row.isPending)
              Text(
                'Waiting for decision.',
                key: const Key('leave_manager_note'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppColors.mutedForeground,
                ),
              )
            else if (managerNote.isEmpty)
              Text(
                'No manager note',
                key: const Key('leave_manager_note'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppColors.mutedForeground,
                ),
              )
            else
              Container(
                key: const Key('leave_manager_note'),
                padding: const EdgeInsets.all(8),
                decoration: row.isRejected
                    ? BoxDecoration(
                        color: theme.colorScheme.error.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: theme.colorScheme.error.withValues(alpha: 0.3),
                        ),
                      )
                    : null,
                child: Text(
                  '“$managerNote”',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            if (canDecide) ...[
              const SizedBox(height: 16),
              TextField(
                key: const Key('leave_decision_note'),
                controller: _noteCtrl,
                maxLength: 300,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Note to staff',
                  hintText: 'Required when you decline',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_error != null) ...[
                Text(
                  _error!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  Expanded(
                    child: CbPrimaryButton(
                      key: const Key('leave_approve'),
                      label: 'Approve',
                      onPressed: (_busy || widget.deciding)
                          ? null
                          : () => _decide('approved'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('leave_decline'),
                      onPressed: (_busy || widget.deciding)
                          ? null
                          : () => _decide('rejected'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.colorScheme.error,
                      ),
                      child: const Text('Decline'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _kv(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 108,
            child: Text(
              label,
              style: const TextStyle(color: AppColors.mutedForeground),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}
