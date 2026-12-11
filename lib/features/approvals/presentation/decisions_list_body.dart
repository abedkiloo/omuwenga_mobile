import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../domain/decision_row.dart';
import 'decision_card.dart';

/// Shared Decisions body: date and status filters, then the decided rows.
///
/// Used by Sale decisions and Expense decisions. The screen owns the data;
/// this widget only shows it and reports taps. Date defaults are set by the
/// screen (today), and an empty date means "all dates".
class DecisionsListBody extends StatelessWidget {
  const DecisionsListBody({
    super.key,
    required this.rows,
    required this.loading,
    required this.dateFrom,
    required this.dateTo,
    required this.status,
    required this.onPickFrom,
    required this.onPickTo,
    required this.onToggleToday,
    required this.onStatus,
    required this.onRefresh,
    required this.emptyText,
    this.intro = '',
    this.error,
  });

  final List<DecisionRow> rows;
  final bool loading;
  final String dateFrom;
  final String dateTo;
  final String status;
  final VoidCallback onPickFrom;
  final VoidCallback onPickTo;
  final VoidCallback onToggleToday;
  final ValueChanged<String> onStatus;
  final Future<void> Function() onRefresh;
  final String emptyText;
  final String intro;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = isoDay(DateTime.now());
    final isToday = dateFrom == today && dateTo == today;

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (intro.isNotEmpty)
            Text(
              intro,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColors.mutedForeground,
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ActionChip(
                key: const Key('decisions_date_from'),
                avatar: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text(dateFrom.isEmpty ? 'From: Any' : 'From: $dateFrom'),
                onPressed: onPickFrom,
              ),
              ActionChip(
                key: const Key('decisions_date_to'),
                avatar: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text(dateTo.isEmpty ? 'To: Any' : 'To: $dateTo'),
                onPressed: onPickTo,
              ),
              ActionChip(
                key: const Key('decisions_date_toggle'),
                label: Text(isToday ? 'All dates' : 'Today'),
                onPressed: onToggleToday,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final entry in const [
                MapEntry('all', 'All'),
                MapEntry('approved', 'Approved'),
                MapEntry('rejected', 'Rejected'),
              ])
                ChoiceChip(
                  label: Text(entry.value),
                  selected: status == entry.key,
                  onSelected: (_) => onStatus(entry.key),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (loading && rows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (error != null)
            Text(error!, style: const TextStyle(color: AppColors.destructive))
          else if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Text(
                emptyText,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppColors.mutedForeground,
                ),
              ),
            )
          else
            for (final row in rows) DecisionCard(row: row),
        ],
      ),
    );
  }
}
