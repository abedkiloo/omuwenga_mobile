import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/result/result.dart';
import '../../../core/theme/app_colors.dart';
import '../../../design_system/design_system.dart';
import '../../approvals/application/approvals_controller.dart';
import '../../approvals/data/approvals_api.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/persona.dart';
import '../application/customers_controllers.dart';
import '../application/debt_management_controller.dart';
import '../domain/customer.dart';
import '../domain/debt_management.dart';
import 'debt_collection_list.dart';
import '../../../core/format/money.dart';


const _agingBuckets = <(String key, String label)>[
  ('0_7', '0–7 days'),
  ('8_30', '8–30 days'),
  ('31_60', '31–60 days'),
  ('60_plus', '60+ days'),
];

class DebtManagementPage extends ConsumerStatefulWidget {
  const DebtManagementPage({super.key, this.resubmitPendingId});

  final int? resubmitPendingId;

  @override
  ConsumerState<DebtManagementPage> createState() => _DebtManagementPageState();
}

class _DebtManagementPageState extends ConsumerState<DebtManagementPage> {
  final _search = TextEditingController();
  bool _chromeCollapsed = false;
  List<PendingDebtCollection> _rejected = const [];
  bool _loadingRejected = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(debtManagementControllerProvider.notifier).load();
      _loadRejected();
      _openResubmitIfNeeded();
    });
  }

  Future<void> _loadRejected() async {
    setState(() => _loadingRejected = true);
    final result = await ref.read(approvalsApiProvider).listRejectedCollections();
    if (!mounted) return;
    setState(() {
      _loadingRejected = false;
      _rejected = result.isSuccess ? result.getOrThrow() : const [];
    });
  }

  Future<void> _openResubmitIfNeeded() async {
    final id = widget.resubmitPendingId;
    if (id == null) return;
    final result = await ref.read(approvalsApiProvider).getPendingChange(id);
    if (!mounted) return;
    if (result.isFailure) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not load returned collection.')),
      );
      return;
    }
    final row = result.getOrThrow();
    final customerId = row.customerId;
    if (customerId == null || customerId < 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This collection has no customer.')),
      );
      return;
    }
    context.go(AppRoutes.customerSettle(customerId, resubmit: row.id));
  }

  Future<void> _openRejected(PendingDebtCollection row) async {
    final customerId = row.customerId;
    if (customerId == null || customerId < 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This collection has no customer.')),
      );
      return;
    }
    context.go(AppRoutes.customerSettle(customerId, resubmit: row.id));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _onListScroll(ScrollNotification notification) {
    return handleChromeScrollCollapse(
      notification: notification,
      collapsed: _chromeCollapsed,
      setCollapsed: (value) {
        if (_chromeCollapsed == value) return;
        setState(() => _chromeCollapsed = value);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(debtManagementControllerProvider);
    final auth = ref.watch(authControllerProvider);
    final settings = ref
        .watch(customersSettingsProvider)
        .maybeWhen(
          data: (s) => s,
          orElse: () => const CustomersModuleSettings(),
        );
    final canCollect =
        (auth.session?.permissions.canUpdateDebtManagement ?? false) &&
        settings.canSettleDebt(hasUpdatePermission: true);

    return Scaffold(
      backgroundColor: AppColors.background,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        top: false,
        bottom: false,
        child: CbChromeListColumn(
          chrome: CbCollapsibleChrome(
            collapsed: _chromeCollapsed,
            onToggle: () =>
                setState(() => _chromeCollapsed = !_chromeCollapsed),
            collapsedLabel: 'Debtors',
            collapsedSummary: state.summary == null
                ? null
                : '${state.summary!.customersWithDebt} · ${formatKes(state.summary!.totalDebt)}',
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Debtors',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Collect payments from customers who owe money.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.mutedForeground,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (state.summary != null)
                    _SummaryStrip(
                      summary: state.summary!,
                      collectedSelected: state.showCollections,
                      onCollectedTap: () {
                        if (state.showCollections) {
                          ref
                              .read(debtManagementControllerProvider.notifier)
                              .closeCollections();
                        } else {
                          ref
                              .read(debtManagementControllerProvider.notifier)
                              .openCollections(date: localDateString());
                        }
                      },
                    ),
                  if (state.summary != null) ...[
                    const SizedBox(height: 8),
                    _AgingChips(
                      summary: state.summary!,
                      selected: state.agingBucket,
                      onSelect: (key) {
                        final next = state.agingBucket == key ? '' : key;
                        ref
                            .read(debtManagementControllerProvider.notifier)
                            .setAgingBucket(next);
                      },
                    ),
                  ],
                  const SizedBox(height: 6),
                ],
              ),
            ),
          ),
          stickyBelow: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: CbSearchField(
              controller: _search,
              hintText: 'Name, phone, or code…',
              fieldKey: const Key('debt_search'),
              searchButtonKey: const Key('debt_search_go'),
              onSubmitted: (q) => ref
                  .read(debtManagementControllerProvider.notifier)
                  .setSearch(q),
              onSearchTap: () => ref
                  .read(debtManagementControllerProvider.notifier)
                  .setSearch(_search.text),
            ),
          ),
          body: NotificationListener<ScrollNotification>(
            onNotification: _onListScroll,
            child: RefreshIndicator(
              onRefresh: () async {
                await ref.read(debtManagementControllerProvider.notifier).load();
                await _loadRejected();
              },
              child: _body(state: state, canCollect: canCollect),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body({
    required DebtManagementState state,
    required bool canCollect,
  }) {
    if (state.loading && state.debtors.isEmpty && state.summary == null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(height: 80),
          LoadingState(label: 'Loading debtors…'),
        ],
      );
    }
    if (state.error != null && state.debtors.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: 280,
            child: ErrorState(
              message: state.error!,
              onRetry: () =>
                  ref.read(debtManagementControllerProvider.notifier).load(),
            ),
          ),
        ],
      );
    }
    if (state.debtors.isEmpty && !state.showCollections) {
      final profile = ref.read(authControllerProvider).session?.profile;
      final fieldSalesOnly =
          profile != null && isFieldSalesProfile(profile);
      final showRejected =
          canCollect && (_rejected.isNotEmpty || _loadingRejected);
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
        children: [
          if (showRejected)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ReturnedCollectionsPanel(
                loading: _loadingRejected,
                rows: _rejected,
                onFix: _openRejected,
              ),
            ),
          SizedBox(
            height: 280,
            child: EmptyState(
              title: 'No customers with debt',
              message: state.search.isNotEmpty || state.agingBucket.isNotEmpty
                  ? 'Try clearing search or age filters.'
                  : (fieldSalesOnly
                      ? 'Only debt for dukas you registered appears here.'
                      : 'When sales are recorded as debt, debtors will appear here.'),
              primaryLabel: 'Refresh',
              onPrimary: () =>
                  ref.read(debtManagementControllerProvider.notifier).load(),
            ),
          ),
        ],
      );
    }

    final showRejected = canCollect && (_rejected.isNotEmpty || _loadingRejected);
    final rejectedExtra = showRejected ? 1 : 0;
    final collectionsExtra = state.showCollections ? 1 : 0;
    final extra = rejectedExtra + collectionsExtra;
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      itemCount: extra + state.debtors.length,
      itemBuilder: (context, i) {
        if (showRejected && i == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _ReturnedCollectionsPanel(
              loading: _loadingRejected,
              rows: _rejected,
              onFix: _openRejected,
            ),
          );
        }
        if (state.showCollections && i == rejectedExtra) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: DebtCollectionsPanel(
              date: state.collectionDate.isEmpty
                  ? localDateString()
                  : state.collectionDate,
              collections: state.collections,
              loading: state.collectionsLoading,
              error: state.collectionsError,
              onClose: () => ref
                  .read(debtManagementControllerProvider.notifier)
                  .closeCollections(),
              onPreviousDay: () => ref
                  .read(debtManagementControllerProvider.notifier)
                  .shiftCollectionDate(-1),
              onNextDay: () => ref
                  .read(debtManagementControllerProvider.notifier)
                  .shiftCollectionDate(1),
              onJumpToday: () => ref
                  .read(debtManagementControllerProvider.notifier)
                  .jumpCollectionDateToToday(),
              onRetry: () => ref
                  .read(debtManagementControllerProvider.notifier)
                  .loadCollections(),
              onOpenCustomer: (row) => context.push(
                AppRoutes.customerDetail(row.customerId, tab: 'ledger'),
              ),
            ),
          );
        }
        final row = state.debtors[i - extra];
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _DebtorCard(
            key: Key('debtor_row_${row.id}'),
            row: row,
            canCollect: canCollect,
            onCollect: () => context.push(AppRoutes.customerSettle(row.id)),
            onOpen: () =>
                context.push(AppRoutes.customerDetail(row.id, tab: 'ledger')),
          ),
        );
      },
    );
  }
}

class _SummaryStrip extends StatelessWidget {
  const _SummaryStrip({
    required this.summary,
    required this.onCollectedTap,
    this.collectedSelected = false,
  });

  final DebtSummary summary;
  final VoidCallback onCollectedTap;
  final bool collectedSelected;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _StatTile(
            key: const Key('debt_stat_count'),
            label: 'Debtors',
            value: '${summary.customersWithDebt}',
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatTile(
            key: const Key('debt_stat_total'),
            label: 'Outstanding',
            value: formatKes(summary.totalDebt),
            valueColor: summary.totalDebt > 0 ? AppColors.destructive : null,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatTile(
            key: const Key('debt_stat_collected'),
            label: 'Collected today',
            value: formatKes(summary.collectedToday),
            valueColor: summary.collectedToday > 0 ? AppColors.success : null,
            selected: collectedSelected,
            onTap: onCollectedTap,
          ),
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.onTap,
    this.selected = false,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return CbSurfaceCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: selected ? AppColors.primary : AppColors.mutedForeground,
              fontWeight: selected ? FontWeight.w700 : null,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _AgingChips extends StatelessWidget {
  const _AgingChips({
    required this.summary,
    required this.selected,
    required this.onSelect,
  });

  final DebtSummary summary;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Debt age',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: AppColors.mutedForeground,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.3,
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (key, label) in _agingBuckets) ...[
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: CbFilterChip(
                    key: Key('debt_aging_$key'),
                    label: '$label · ${summary.aging[key]?.count ?? 0}',
                    selected: selected == key,
                    compact: true,
                    onTap: () => onSelect(key),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _DebtorCard extends StatelessWidget {
  const _DebtorCard({
    super.key,
    required this.row,
    required this.canCollect,
    required this.onCollect,
    required this.onOpen,
  });

  final DebtorRow row;
  final bool canCollect;
  final VoidCallback onCollect;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final subtitle = [
      if (row.phone.isNotEmpty) row.phone,
      if (row.customerCode.isNotEmpty) row.customerCode,
    ].join(' · ');

    return CbSurfaceCard(
      onTap: onOpen,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.mutedForeground,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 120),
                child: Text(
                  key: Key('debtor_amount_${row.id}'),
                  formatKes(row.debtAmount),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.destructive,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Flexible(
                child: CbStatusPill(
                  label: '${row.debtAgeDays}d · ${row.agingLabel}',
                  variant: CbStatusPillVariant.warning,
                ),
              ),
              TextButton(
                key: Key('debtor_history_${row.id}'),
                onPressed: onOpen,
                child: const Text('History'),
              ),
              if (canCollect) ...[
                const SizedBox(width: 4),
                SizedBox(
                  height: 36,
                  child: FilledButton(
                    key: Key('debtor_collect_${row.id}'),
                    onPressed: onCollect,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.brandGreen,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text(
                      'Collect',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _ReturnedCollectionsPanel extends StatelessWidget {
  const _ReturnedCollectionsPanel({
    required this.loading,
    required this.rows,
    required this.onFix,
  });

  final bool loading;
  final List<PendingDebtCollection> rows;
  final Future<void> Function(PendingDebtCollection row) onFix;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('returned_debt_collections'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.destructive.withValues(alpha: 0.06),
        border: Border.all(
          color: AppColors.destructive.withValues(alpha: 0.3),
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Collections sent back for correction',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          Text(
            'Select a collection to review the previous entry, edit it, and send it back.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppColors.mutedForeground,
            ),
          ),
          const SizedBox(height: 8),
          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            row.customerName,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            [
                              if (row.amount > 0) formatKes(row.amount),
                              if ((row.paymentMethod ?? '').isNotEmpty)
                                row.paymentMethod!.toUpperCase(),
                            ].join(' · '),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (row.rejectionReason.trim().isNotEmpty)
                            Text(
                              row.rejectionReason,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: AppColors.destructive),
                            ),
                        ],
                      ),
                    ),
                    FilledButton(
                      key: Key('returned_collection_fix_${row.id}'),
                      onPressed: () => onFix(row),
                      child: const Text('Fix'),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
