import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../design_system/buttons/cb_primary_button.dart';
import '../domain/leave.dart';

/// Request one day of leave or sick leave.
Future<void> showLeaveRequestSheet(
  BuildContext context, {
  LeaveAllowance? allowance,
  required Future<String?> Function({
    required String kind,
    required String day,
    required String note,
  }) onSubmit,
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
        child: _LeaveRequestBody(allowance: allowance, onSubmit: onSubmit),
      );
    },
  );
}

class _LeaveRequestBody extends StatefulWidget {
  const _LeaveRequestBody({
    this.allowance,
    required this.onSubmit,
  });

  final LeaveAllowance? allowance;
  final Future<String?> Function({
    required String kind,
    required String day,
    required String note,
  }) onSubmit;

  @override
  State<_LeaveRequestBody> createState() => _LeaveRequestBodyState();
}

class _LeaveRequestBodyState extends State<_LeaveRequestBody> {
  String _kind = 'leave';
  late String _day;
  final _noteCtrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _day =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final parts = _day.split('-').map(int.parse).toList();
    final initial = DateTime(parts[0], parts[1], parts[2]);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime.now().subtract(const Duration(days: 2)),
      lastDate: DateTime.now().add(const Duration(days: 90)),
    );
    if (picked == null) return;
    setState(() {
      _day =
          '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    });
  }

  Future<void> _send() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await widget.onSubmit(
      kind: _kind,
      day: _day,
      note: _noteCtrl.text.trim(),
    );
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
    final theme = Theme.of(context);
    final allowance = widget.allowance;
    final balanceAfter = _kind == 'leave' && allowance != null
        ? (allowance.remaining - 1).clamp(0, 31)
        : allowance?.remaining;

    return SafeArea(
      child: SingleChildScrollView(
        key: const Key('leave_request_sheet'),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Request leave',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            Text('1. Type', style: theme.textTheme.labelMedium),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  key: const Key('leave_kind_annual'),
                  label: const Text('Annual'),
                  selected: _kind == 'leave',
                  onSelected: (_) => setState(() => _kind = 'leave'),
                ),
                ChoiceChip(
                  key: const Key('leave_kind_sick'),
                  label: const Text('Sick'),
                  selected: _kind == 'sick',
                  onSelected: (_) => setState(() => _kind = 'sick'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text('2. Day', style: theme.textTheme.labelMedium),
            const SizedBox(height: 6),
            OutlinedButton(
              key: const Key('leave_pick_day'),
              onPressed: _pickDay,
              child: Text(_day),
            ),
            const SizedBox(height: 12),
            Text('3. Note to manager', style: theme.textTheme.labelMedium),
            const SizedBox(height: 6),
            TextField(
              key: const Key('leave_request_note'),
              controller: _noteCtrl,
              maxLength: 300,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'Optional reason or handover…',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.mutedForeground.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Before you send',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  const Text('Working days in this request: 1'),
                  if (_kind == 'leave' && allowance != null)
                    Text(
                      'Balance after request: $balanceAfter of ${allowance.limit}',
                    )
                  else
                    const Text('Sick days do not use the day-off balance.'),
                ],
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 12),
            CbPrimaryButton(
              key: const Key('leave_send_request'),
              label: _busy ? 'Sending…' : 'Send request',
              onPressed: _busy ? null : _send,
            ),
          ],
        ),
      ),
    );
  }
}
