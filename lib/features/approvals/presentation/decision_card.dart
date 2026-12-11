import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../design_system/chrome/cb_surface_card.dart';
import '../domain/decision_row.dart';

/// One decided request: outcome, who asked and who decided, any comment, and when.
class DecisionCard extends StatelessWidget {
  const DecisionCard({super.key, required this.row});

  final DecisionRow row;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final outcomeColor = row.approved ? AppColors.success : AppColors.destructive;
    final people = [
      if (row.requestedBy.isNotEmpty) 'Requested by ${row.requestedBy}',
      if (row.decidedBy.isNotEmpty) 'Decided by ${row.decidedBy}',
    ].join(' · ');
    final when = _shortTime(row.decidedAt);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: CbSurfaceCard(
        key: const Key('decision_card'),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                row.approved ? Icons.check_circle_outline : Icons.cancel_outlined,
                color: outcomeColor,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${row.kind} · ${row.title}',
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      row.approved ? 'Approved' : 'Rejected',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: outcomeColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (people.isNotEmpty)
                      Text(
                        people,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.mutedForeground,
                        ),
                      ),
                    if (row.comment.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(row.comment, style: theme.textTheme.bodySmall),
                    ],
                    if (when.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        when,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: AppColors.mutedForeground,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _shortTime(String iso) {
  if (iso.length >= 16) return iso.substring(0, 16).replaceFirst('T', ' ');
  return iso;
}
