import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../design_system/design_system.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/persona.dart';
import '../application/leave_controller.dart';
import '../domain/leave.dart';
import 'leave_day_detail_sheet.dart';
import 'leave_request_sheet.dart';

/// Leave hub: My leave, Approvals, and Team coverage.
class LeavePage extends ConsumerStatefulWidget {
  const LeavePage({super.key});

  @override
  ConsumerState<LeavePage> createState() => _LeavePageState();
}

class _LeavePageState extends ConsumerState<LeavePage> {
  bool _bootstrapped = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  Future<void> _bootstrap() async {
    if (_bootstrapped) return;
    _bootstrapped = true;
    final session = ref.read(authControllerProvider).session;
    final canApprove = session?.permissions.canApproveLeave ?? false;
    final features = session?.features;
    final enabled = features?.isLeaveRequestsEnabled ?? true;
    if (!enabled) return;
    if (canApprove) {
      ref.read(leaveProvider.notifier).setView(LeaveHubView.requests);
    }
    await ref.read(leaveProvider.notifier).load();
  }

  Future<void> _openRequest() async {
    final state = ref.read(leaveProvider);
    await showLeaveRequestSheet(
      context,
      allowance: state.allowance,
      onSubmit: ({required kind, required day, required note}) {
        return ref.read(leaveProvider.notifier).create(
              kind: kind,
              day: day,
              note: note,
            );
      },
    );
  }

  Future<void> _openDetail(LeaveRequest row) async {
    final canApprove =
        ref.read(authControllerProvider).session?.permissions.canApproveLeave ??
            false;
    await showLeaveDayDetail(
      context,
      row: row,
      onDecide: row.canDecide && canApprove
          ? (decision, note) => ref.read(leaveProvider.notifier).decide(
                row.id,
                decision,
                note: note,
              )
          : null,
      deciding: ref.read(leaveProvider).actingId == row.id,
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(authControllerProvider).session;
    final canApprove = session?.permissions.canApproveLeave ?? false;
    final canConfigure = session != null &&
        sessionIsAdminOrSuperAdmin(
          profile: session.profile,
          isSuperuser: session.user.isSuperuser,
        );
    final enabled = session?.features.isLeaveRequestsEnabled ?? true;
    final state = ref.watch(leaveProvider);
    final theme = Theme.of(context);

    if (!enabled) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(title: const Text('Leave')),
        body: EmptyState(
          title: 'Leave requests are switched off',
          message: 'Leave requests are switched off for this shop.',
          primaryLabel: 'OK',
          onPrimary: () {},
        ),
      );
    }

    final title = switch (state.view) {
      LeaveHubView.coverage => 'Team coverage',
      LeaveHubView.requests => 'Leave approvals',
      LeaveHubView.mine => 'My leave',
    };

    return Scaffold(
      key: const Key('leave_page'),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (canConfigure)
            IconButton(
              key: const Key('leave_open_settings'),
              tooltip: 'Leave settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => context.push(AppRoutes.leaveSettings),
            ),
          IconButton(
            key: const Key('leave_open_request'),
            tooltip: 'Request leave',
            icon: const Icon(Icons.add),
            onPressed: _openRequest,
          ),
        ],
      ),
      body: Column(
        children: [
          if (canApprove)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: SegmentedButton<LeaveHubView>(
                segments: const [
                  ButtonSegment(
                    value: LeaveHubView.requests,
                    label: Text('Requests'),
                    icon: Icon(Icons.inbox_outlined, size: 16),
                  ),
                  ButtonSegment(
                    value: LeaveHubView.coverage,
                    label: Text('Coverage'),
                    icon: Icon(Icons.calendar_view_week_outlined, size: 16),
                  ),
                  ButtonSegment(
                    value: LeaveHubView.mine,
                    label: Text('Mine'),
                    icon: Icon(Icons.person_outline, size: 16),
                  ),
                ],
                selected: {state.view},
                onSelectionChanged: (next) async {
                  final view = next.first;
                  ref.read(leaveProvider.notifier).setView(view);
                  await ref.read(leaveProvider.notifier).load();
                },
              ),
            ),
          if (state.error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                state.error!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => ref.read(leaveProvider.notifier).load(),
              child: state.loading && state.rows.isEmpty && state.coverage == null
                  ? ListView(
                      children: const [
                        SizedBox(height: 120),
                        Center(child: CircularProgressIndicator()),
                      ],
                    )
                  : switch (state.view) {
                      LeaveHubView.mine => _MyLeaveBody(
                          state: state,
                          myUserId: session?.user.id,
                          onOpen: _openDetail,
                          onRequest: _openRequest,
                        ),
                      LeaveHubView.requests => _ApprovalsBody(
                          state: state,
                          onOpen: _openDetail,
                          onFilterChanged: () =>
                              ref.read(leaveProvider.notifier).load(),
                        ),
                      LeaveHubView.coverage => _CoverageBody(
                          state: state,
                          onOpenLeaveId: (id) async {
                            final hit = state.rows
                                .where((r) => r.id == id)
                                .firstOrNull;
                            if (hit != null) {
                              await _openDetail(hit);
                              return;
                            }
                            final api = ref.read(leaveApiProvider);
                            final result = await api.list();
                            if (!mounted || result.isFailure) return;
                            final found = result
                                .getOrThrow()
                                .results
                                .where((r) => r.id == id)
                                .firstOrNull;
                            if (found != null) await _openDetail(found);
                          },
                          onWeekChange: (weekStart) => ref
                              .read(leaveProvider.notifier)
                              .loadCoverage(weekStart),
                        ),
                    },
            ),
          ),
        ],
      ),
    );
  }
}

class _MyLeaveBody extends StatelessWidget {
  const _MyLeaveBody({
    required this.state,
    required this.myUserId,
    required this.onOpen,
    required this.onRequest,
  });

  final LeaveState state;
  final int? myUserId;
  final ValueChanged<LeaveRequest> onOpen;
  final VoidCallback onRequest;

  @override
  Widget build(BuildContext context) {
    final mine = state.rows
        .where((r) => myUserId == null || r.userId == 0 || r.userId == myUserId)
        .toList();
    final allowance = state.allowance;
    final taken =
        mine.where((r) => r.isApproved && !r.isSick).length;
    final waiting =
        mine.where((r) => r.isPending && !r.isSick).length;
    final sickTaken = mine.where((r) => r.isApproved && r.isSick).length;

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            Expanded(
              child: _KpiCard(
                key: const Key('leave_kpi_annual'),
                title: 'Annual leave',
                value: allowance == null
                    ? '—'
                    : '${allowance.remaining} of ${allowance.limit}',
                subtitle: allowance == null
                    ? 'Balance'
                    : '$taken taken · $waiting waiting · ${allowance.month}',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _KpiCard(
                key: const Key('leave_kpi_sick'),
                title: 'Sick leave',
                value: '$sickTaken',
                subtitle: 'Not counted against day-off limit',
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'My requests',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
        const SizedBox(height: 8),
        if (mine.isEmpty)
          EmptyState(
            title: 'No leave yet',
            message: 'Request a day off or sick day when you need it.',
            primaryLabel: 'Request leave',
            onPrimary: onRequest,
          )
        else
          ...mine.map(
            (row) => Card(
              key: Key('leave_row_${row.id}'),
              child: ListTile(
                title: Text(row.kindLabel),
                subtitle: Text('${row.day} · 1 day'),
                trailing: Text(row.statusLabel),
                onTap: () => onOpen(row),
              ),
            ),
          ),
      ],
    );
  }
}

class _ApprovalsBody extends ConsumerWidget {
  const _ApprovalsBody({
    required this.state,
    required this.onOpen,
    required this.onFilterChanged,
  });

  final LeaveState state;
  final ValueChanged<LeaveRequest> onOpen;
  final VoidCallback onFilterChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = state.rows.where((r) => r.canDecide).length;
    final people = <int, String>{};
    for (final row in state.rows) {
      if (row.userId > 0 && row.requesterName.isNotEmpty) {
        people[row.userId] = row.requesterName;
      }
    }

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            Expanded(
              child: _KpiCard(
                title: 'Waiting for you',
                value: '$pending',
                subtitle: 'Pending decisions',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _KpiCard(
                title: 'In view',
                value: '${state.rows.length}',
                subtitle: 'Filtered requests',
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            DropdownButton<String>(
              key: const Key('leave_status_filter'),
              value: state.statusFilter.isEmpty ? '' : state.statusFilter,
              hint: const Text('Status'),
              items: const [
                DropdownMenuItem(value: '', child: Text('All statuses')),
                DropdownMenuItem(value: 'pending', child: Text('Waiting')),
                DropdownMenuItem(value: 'approved', child: Text('Approved')),
                DropdownMenuItem(value: 'rejected', child: Text('Declined')),
              ],
              onChanged: (v) {
                ref.read(leaveProvider.notifier).setStatusFilter(v ?? '');
                onFilterChanged();
              },
            ),
            DropdownButton<int?>(
              key: const Key('leave_person_filter'),
              value: state.personFilter,
              hint: const Text('Person'),
              items: [
                const DropdownMenuItem<int?>(
                  value: null,
                  child: Text('All people'),
                ),
                ...people.entries.map(
                  (e) => DropdownMenuItem<int?>(
                    value: e.key,
                    child: Text(e.value),
                  ),
                ),
              ],
              onChanged: (v) {
                ref.read(leaveProvider.notifier).setPersonFilter(v);
                onFilterChanged();
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (state.rows.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 48),
            child: Center(child: Text('No requests in this view.')),
          )
        else
          ...state.rows.map(
            (row) => Card(
              key: Key('leave_row_${row.id}'),
              child: ListTile(
                title: Text(row.requesterName),
                subtitle: Text(
                  '${row.kindLabel} · ${row.day}'
                  '${row.note.trim().isEmpty ? ' · Missing note' : ''}',
                ),
                trailing: Text(row.statusLabel),
                onTap: () => onOpen(row),
              ),
            ),
          ),
      ],
    );
  }
}

class _CoverageBody extends StatelessWidget {
  const _CoverageBody({
    required this.state,
    required this.onOpenLeaveId,
    required this.onWeekChange,
  });

  final LeaveState state;
  final Future<void> Function(int id) onOpenLeaveId;
  final ValueChanged<String> onWeekChange;

  @override
  Widget build(BuildContext context) {
    final week = state.coverage;
    final days = week?.days ?? const <String>[];
    final staff = week?.staff ?? const <LeaveCoverageStaff>[];
    final labels = const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

    return ListView(
      key: const Key('leave_coverage'),
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            IconButton(
              key: const Key('leave_coverage_prev'),
              onPressed: week == null
                  ? null
                  : () => onWeekChange(_shiftIso(week.weekStart, -7)),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                week == null
                    ? 'This week'
                    : 'Week of ${week.weekStart}',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            IconButton(
              key: const Key('leave_coverage_next'),
              onPressed: week == null
                  ? null
                  : () => onWeekChange(_shiftIso(week.weekStart, 7)),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        const Text(
          'Pending counts as off for staffing.',
          style: TextStyle(color: AppColors.mutedForeground, fontSize: 12),
        ),
        const SizedBox(height: 8),
        if (staff.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 48),
            child: Center(child: Text('No team to show.')),
          )
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columnSpacing: 12,
              columns: [
                const DataColumn(label: Text('Staff')),
                for (var i = 0; i < days.length; i++)
                  DataColumn(
                    label: Text(
                      '${i < labels.length ? labels[i] : ''}\n${days[i].length >= 10 ? days[i].substring(8) : ''}',
                      textAlign: TextAlign.center,
                    ),
                  ),
              ],
              rows: [
                for (final person in staff)
                  DataRow(
                    cells: [
                      DataCell(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(person.name),
                            if (person.role.isNotEmpty)
                              Text(
                                person.role,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.mutedForeground,
                                ),
                              ),
                          ],
                        ),
                      ),
                      for (final day in days)
                        DataCell(
                          _CoverageCellChip(
                            cell: person.cells[day],
                            onTap: () {
                              final id = person.cells[day]?.leaveId;
                              if (id != null) onOpenLeaveId(id);
                            },
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _CoverageCellChip extends StatelessWidget {
  const _CoverageCellChip({this.cell, required this.onTap});

  final LeaveCoverageCell? cell;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final status = cell?.status ?? 'working';
    final label = switch (status) {
      'leave' => 'Leave',
      'asked' => 'Asked',
      'rest' => 'Rest',
      _ => 'Work',
    };
    final clickable =
        cell?.leaveId != null && (status == 'leave' || status == 'asked');
    return InkWell(
      onTap: clickable ? onTap : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: status == 'asked'
                ? Colors.amber.shade700
                : AppColors.mutedForeground.withValues(alpha: 0.3),
            style: status == 'asked' ? BorderStyle.solid : BorderStyle.solid,
          ),
          color: switch (status) {
            'leave' => Colors.green.shade50,
            'asked' => Colors.amber.shade50,
            'rest' => AppColors.mutedForeground.withValues(alpha: 0.08),
            _ => Colors.transparent,
          },
        ),
        child: Text(label, style: const TextStyle(fontSize: 11)),
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    super.key,
    required this.title,
    required this.value,
    required this.subtitle,
  });

  final String title;
  final String value;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.mutedForeground,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.mutedForeground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _shiftIso(String iso, int days) {
  final parts = iso.split('-').map(int.parse).toList();
  final date = DateTime(parts[0], parts[1], parts[2]).add(Duration(days: days));
  return '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}
