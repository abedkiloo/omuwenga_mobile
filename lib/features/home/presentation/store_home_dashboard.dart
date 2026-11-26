import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/persona.dart';
import '../../../core/format/money.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/ui/client_channel_icon.dart';
import '../../../design_system/design_system.dart';
import '../../daily_sales/domain/daily_report.dart';
import '../../appraisals/application/appraisals_controller.dart';
import '../../appraisals/presentation/appraisal_progress_card.dart';
import '../../payroll/application/agent_commission_controller.dart';
import '../../payroll/presentation/agent_commission_card.dart';
import '../application/home_daily_controller.dart';

/// Shared store home: daily summary + Start New Sale / web-like Quick actions.
class StoreHomeDashboard extends ConsumerWidget {
  const StoreHomeDashboard({
    super.key,
    required this.title,
    required this.canAccessPos,
    required this.canViewCustomers,
    this.canViewDailySales = false,
    this.canViewSales = false,
    this.canViewDebtors = false,
    this.canDispatch = false,
    this.canPlaceVisitOrders = false,
    this.canViewFieldLoads = false,
    this.canUseCallBook = false,
    this.canAccessDelivery = false,
    this.canViewDeliveryHistory = false,
    this.canApprove = false,
  });

  final String title;
  final bool canAccessPos;
  final bool canViewCustomers;
  final bool canViewDailySales;
  final bool canViewSales;
  final bool canViewDebtors;
  final bool canDispatch;
  final bool canPlaceVisitOrders;
  final bool canViewFieldLoads;
  final bool canUseCallBook;
  final bool canAccessDelivery;
  final bool canViewDeliveryHistory;
  final bool canApprove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeDailyProvider);
    final theme = Theme.of(context);
    final tools = _buildTools(context);
    final session = ref.watch(authControllerProvider).session;
    final canAppraisals =
        session?.permissions.canViewAppraisals ?? false;
    final appraisal = ref.watch(appraisalsProvider).snapshot;
    final showAgentCommission =
        session != null && isFieldSalesProfile(session.profile);

    return ColoredBox(
      color: AppColors.background,
      child: RefreshIndicator(
        onRefresh: () async {
          await Future.wait([
            ref.read(homeDailyProvider.notifier).load(),
            if (canAppraisals) ref.read(appraisalsProvider.notifier).load(),
            if (showAgentCommission)
              ref.read(agentCommissionProvider.notifier).load(),
          ]);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        home.summary?.scopeAll == true
                            ? 'Today’s sales — all cashiers'
                            : 'Today’s sales — yours only',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: AppColors.mutedForeground,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const CbStatusPill(
                  label: 'Online',
                  variant: CbStatusPillVariant.online,
                  showOnlineDot: true,
                ),
              ],
            ),
            const SizedBox(height: 12),
            _SummarySection(state: home),
            if (canAppraisals && appraisal != null && appraisal.showOnHome) ...[
              const SizedBox(height: 12),
              AppraisalProgressCard(snapshot: appraisal, compact: true),
            ],
            if (showAgentCommission) ...[
              const SizedBox(height: 12),
              const AgentCommissionCard(),
            ],
            const SizedBox(height: 12),
            if (canAccessPos)
              CbPrimaryButton(
                key: const Key('home_primary_cta'),
                label: 'Start New Sale',
                onPressed: () => context.go(AppRoutes.pos),
              )
            else if (canViewCustomers)
              CbPrimaryButton(
                key: const Key('home_primary_cta'),
                label: 'Customers',
                onPressed: () => context.go(AppRoutes.customers),
              ),
            if (tools.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text(
                'QUICK ACTIONS',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: AppColors.mutedForeground,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(height: 10),
              _QuickActionsGrid(actions: tools),
            ],
            if (home.summary != null && home.summary!.orders.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Row(
                children: [
                  Expanded(
                    child: CbSectionLabel(
                      label: 'Recent Completed Receipts',
                      icon: Icons.receipt_long_outlined,
                    ),
                  ),
                  SizedBox(width: 8),
                  CbStatusPill(
                    label: 'Live',
                    variant: CbStatusPillVariant.online,
                    showOnlineDot: true,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              for (final order in home.summary!.orders)
                _OrderTile(order: order),
            ],
          ],
        ),
      ),
    );
  }

  List<_HomeTool> _buildTools(BuildContext context) {
    final tools = <_HomeTool>[];

    // Mirror web Quick actions — only tools that exist on mobile.
    if (canAccessPos) {
      tools.add(
        _HomeTool(
          key: const Key('home_tool_pos'),
          icon: Icons.point_of_sale_outlined,
          label: 'Retail POS',
          description: 'Fast checkout',
          onTap: () => context.go(AppRoutes.pos),
        ),
      );
    }
    if (canViewCustomers) {
      tools.add(
        _HomeTool(
          key: const Key('home_customers'),
          icon: Icons.people_outline,
          label: 'Customers',
          description: 'Accounts & credit',
          onTap: () => context.go(AppRoutes.customers),
        ),
      );
    }
    if (canViewDebtors) {
      tools.add(
        _HomeTool(
          key: const Key('home_debtors'),
          icon: Icons.account_balance_wallet_outlined,
          label: 'Debtors',
          description: 'Collect outstanding',
          onTap: () => context.go(AppRoutes.debtors),
        ),
      );
    }
    if (canApprove) {
      tools.add(
        _HomeTool(
          key: const Key('home_approvals'),
          icon: Icons.fact_check_outlined,
          label: 'Approvals',
          description: 'Sales & collections',
          onTap: () => context.go(AppRoutes.approvals),
        ),
      );
    }
    if (canViewSales) {
      tools.add(
        _HomeTool(
          key: const Key('home_sales_history'),
          icon: Icons.receipt_long_outlined,
          label: 'Sales history',
          description: 'Receipts & audit',
          onTap: () => context.go(AppRoutes.salesHistory),
        ),
      );
    }
    if (canViewDailySales) {
      tools.add(
        _HomeTool(
          key: const Key('home_daily_sales'),
          icon: Icons.calendar_today_outlined,
          label: 'Daily sales',
          description: 'Today’s report',
          onTap: () => context.go(AppRoutes.dailySales),
        ),
      );
    }
    if (canPlaceVisitOrders) {
      tools.add(
        _HomeTool(
          key: const Key('home_visit_order'),
          icon: Icons.location_on_outlined,
          label: 'Field order',
          description: 'Order from the road',
          onTap: () => context.go(AppRoutes.siteVisit),
        ),
      );
    }
    if (canDispatch) {
      tools.add(
        _HomeTool(
          key: const Key('home_dispatch'),
          icon: Icons.inventory_2_outlined,
          label: 'Field orders',
          description: 'Pack & assign',
          onTap: () => context.go(AppRoutes.dispatchQueue),
        ),
      );
    }
    if (canViewFieldLoads) {
      tools.add(
        _HomeTool(
          key: const Key('home_field_load'),
          icon: Icons.inventory_outlined,
          label: 'Field loads',
          description: 'Stock you carry',
          onTap: () => context.go(AppRoutes.fieldLoads),
        ),
      );
    }
    if (canUseCallBook) {
      tools.add(
        _HomeTool(
          key: const Key('home_call_book'),
          icon: Icons.phone_outlined,
          label: 'Call centre',
          description: 'Ten shops at a time',
          onTap: () => context.go(AppRoutes.callBook),
        ),
      );
    }
    if (canAccessDelivery || canViewDeliveryHistory) {
      tools.add(
        _HomeTool(
          key: const Key('home_delivery'),
          icon: Icons.map_outlined,
          label: canViewDeliveryHistory ? 'Routes' : 'Today’s route',
          description: canViewDeliveryHistory
              ? 'Today and past deliveries'
              : 'Deliver & collect',
          onTap: () => context.go(AppRoutes.deliveryRoute),
        ),
      );
    }

    return tools;
  }
}

class _HomeTool {
  const _HomeTool({
    required this.key,
    required this.icon,
    required this.label,
    required this.description,
    required this.onTap,
  });

  final Key key;
  final IconData icon;
  final String label;
  final String description;
  final VoidCallback onTap;
}

class _QuickActionsGrid extends StatelessWidget {
  const _QuickActionsGrid({required this.actions});

  final List<_HomeTool> actions;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final twoCol = constraints.maxWidth >= 420;
        if (!twoCol) {
          return Column(
            children: [
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                _QuickActionTile(action: actions[i]),
              ],
            ],
          );
        }

        final rows = <Widget>[];
        for (var i = 0; i < actions.length; i += 2) {
          if (i > 0) rows.add(const SizedBox(height: 8));
          final left = actions[i];
          final right = i + 1 < actions.length ? actions[i + 1] : null;
          rows.add(
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _QuickActionTile(action: left)),
                const SizedBox(width: 8),
                Expanded(
                  child: right == null
                      ? const SizedBox.shrink()
                      : _QuickActionTile(action: right),
                ),
              ],
            ),
          );
        }
        return Column(children: rows);
      },
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({required this.action});

  final _HomeTool action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CbSurfaceCard(
      key: action.key,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      onTap: action.onTap,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              action.icon,
              color: AppColors.primaryForeground,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  action.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  action.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.chevron_right,
            color: AppColors.mutedForeground,
            size: 20,
          ),
        ],
      ),
    );
  }
}

class _SummarySection extends StatelessWidget {
  const _SummarySection({required this.state});

  final HomeDailyState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (state.loading && state.summary == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (state.error != null && state.summary == null) {
      return Text(
        key: const Key('home_summary_error'),
        state.error!,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: AppColors.destructive,
        ),
      );
    }
    final summary = state.summary?.summary;
    if (summary == null) {
      return Text(
        'No sales yet today.',
        key: const Key('home_summary_empty'),
        style: theme.textTheme.bodyMedium?.copyWith(
          color: AppColors.mutedForeground,
        ),
      );
    }

    final paidAmount = summary.totalPaid > 0
        ? summary.totalPaid
        : (summary.totalSales - summary.totalDebtIncurred).clamp(0, double.infinity);
    final debtAmount = summary.totalDebtIncurred;
    final mixTotal = summary.totalSales > 0 ? summary.totalSales : (paidAmount + debtAmount);
    final paidPct = mixTotal > 0
        ? ((paidAmount / mixTotal) * 100).clamp(0, 100).toDouble()
        : 0.0;
    final debtPct = mixTotal > 0
        ? ((debtAmount / mixTotal) * 100).clamp(0, 100 - paidPct).toDouble()
        : 0.0;

    return Column(
      key: const Key('home_daily_summary'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _MetricCard(
          label: 'Gross sales',
          value: summary.totalSales,
          subtitle: '${summary.ordersCount} orders today',
        ),
        const SizedBox(height: 10),
        if (paidPct > 0 || debtPct > 0) ...[
          CbSurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Paid vs debt',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppColors.mutedForeground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: SizedBox(
                    height: 8,
                    child: Row(
                      children: [
                        if (paidPct > 0)
                          Expanded(
                            flex: (paidPct * 10).round().clamp(1, 1000),
                            child: const ColoredBox(color: AppColors.success),
                          ),
                        if (debtPct > 0)
                          Expanded(
                            flex: (debtPct * 10).round().clamp(1, 1000),
                            child: const ColoredBox(color: AppColors.destructive),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${paidPct.round()}% paid · ${debtPct.round()}% debt',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppColors.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            final paid = _MetricCard(
              label: 'Paid at checkout',
              value: paidAmount.toDouble(),
              subtitle: '${summary.paidOrdersCount} paid',
              valueColor: AppColors.success,
              labelColor: AppColors.success,
            );
            final credit = _MetricCard(
              label: 'Taken as debt',
              value: debtAmount,
              subtitle: summary.debtOrdersCount > 0
                  ? '${summary.debtOrdersCount} pending'
                  : 'None today',
              valueColor: debtAmount > 0 ? AppColors.destructive : AppColors.primary,
              labelColor: debtAmount > 0 ? AppColors.destructive : null,
              trailing: summary.debtOrdersCount > 0
                  ? CbStatusPill(
                      label: '${summary.debtOrdersCount} Pending',
                      variant: CbStatusPillVariant.warning,
                    )
                  : null,
            );
            if (constraints.maxWidth < 360) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  paid,
                  const SizedBox(height: 10),
                  credit,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: paid),
                const SizedBox(width: 10),
                Expanded(child: credit),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    this.subtitle,
    this.trailing,
    this.valueColor,
    this.labelColor,
  });

  final String label;
  final double value;
  final String? subtitle;
  final Widget? trailing;
  final Color? valueColor;
  final Color? labelColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CbSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: labelColor ?? AppColors.mutedForeground,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: trailing!,
              ),
            ),
          ],
          const SizedBox(height: 6),
          CbFitMoney(
            formatKes(value),
            alignment: Alignment.centerLeft,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: valueColor ?? AppColors.primary,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.mutedForeground,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

CbStatusPillVariant _paymentMethodPillVariant(String? method) {
  final m = (method ?? '').toLowerCase();
  if (m.contains('mpesa') || m.contains('m-pesa')) {
    return CbStatusPillVariant.success;
  }
  if (m.contains('cash')) {
    return CbStatusPillVariant.info;
  }
  return CbStatusPillVariant.neutral;
}

String _paymentMethodLabel(String? method) {
  if (method == null || method.isEmpty) return 'Sale';
  return method;
}

class _OrderTile extends StatelessWidget {
  const _OrderTile({required this.order});

  final DailyOrder order;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final saleLabel = order.saleNumber.isEmpty
        ? '#${order.id}'
        : order.saleNumber;

    return CbSurfaceCard(
      margin: const EdgeInsets.only(bottom: 8),
      onTap: () => context.push(AppRoutes.saleDetail(order.id)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SaleNumberLabel(
                  key: Key('home_order_${order.id}'),
                  saleNumber: saleLabel,
                  channel: order.clientChannel,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (order.customerName != null &&
                    order.customerName!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    order.customerName!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.mutedForeground,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    CbStatusPill(
                      label: _paymentMethodLabel(order.paymentMethod),
                      variant: _paymentMethodPillVariant(order.paymentMethod),
                    ),
                    CbStatusPill(
                      label: order.lifecycle.label,
                      variant: order.lifecycle.pillVariant,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 104),
            child: CbFitMoney(
              formatKes(order.total),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
