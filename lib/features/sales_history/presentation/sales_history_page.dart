import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/ui/client_channel_icon.dart';
import '../../../design_system/design_system.dart';
import '../../auth/application/auth_controller.dart';
import '../../home/application/home_daily_controller.dart';
import '../application/sales_history_controllers.dart';
import '../domain/payment_status.dart';
import '../domain/sale.dart';
import 'sale_decisions_page.dart';
import '../../../core/format/money.dart';

class SalesHistoryPage extends ConsumerStatefulWidget {
  const SalesHistoryPage({super.key});

  @override
  ConsumerState<SalesHistoryPage> createState() => _SalesHistoryPageState();
}

class _SalesHistoryPageState extends ConsumerState<SalesHistoryPage> {
  final _search = TextEditingController();
  bool _chromeCollapsed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(salesHistoryProvider.notifier).load();
    });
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

  Future<void> _pickDate({required bool from}) async {
    final filters = ref.read(salesHistoryProvider).filters;
    final initial =
        parseApiDate(from ? filters.dateFrom : filters.dateTo) ??
        DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      initialEntryMode: DatePickerEntryMode.calendar,
    );
    if (picked == null) return;
    final ymd = formatApiDate(picked);
    final next = from
        ? filters.copyWith(dateFrom: ymd)
        : filters.copyWith(dateTo: ymd);
    await ref.read(salesHistoryProvider.notifier).load(filters: next);
  }

  Future<void> _setRange(int daysBack) async {
    final today = DateTime.now();
    final from = today.subtract(Duration(days: daysBack));
    final filters = ref
        .read(salesHistoryProvider)
        .filters
        .copyWith(dateFrom: formatApiDate(from), dateTo: formatApiDate(today));
    await ref.read(salesHistoryProvider.notifier).load(filters: filters);
  }

  /// Calendar week starting Monday (not a rolling 7 days).
  Future<void> _setThisWeek() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final monday = today.subtract(Duration(days: today.weekday - DateTime.monday));
    final filters = ref
        .read(salesHistoryProvider)
        .filters
        .copyWith(
          dateFrom: formatApiDate(monday),
          dateTo: formatApiDate(today),
        );
    await ref.read(salesHistoryProvider.notifier).load(filters: filters);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(salesHistoryProvider);
    final filters = state.filters;
    final summarySource =
        state.summaryItems.isNotEmpty ? state.summaryItems : state.items;

    final gross = summarySource.fold<double>(0, (sum, sale) => sum + sale.total);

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
            collapsedLabel: 'Sales filters & summary',
            collapsedSummary: summarySource.isEmpty
                ? null
                : '${summarySource.length} sales · ${formatKes(gross)}',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(12, 6, 12, 0),
                  child: _HistoryHeader(),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: _RangeSelector(
                    filters: filters,
                    onToday: () => _setRange(0),
                    onYesterday: () => _setRange(1),
                    onWeek: _setThisWeek,
                    onFrom: () => _pickDate(from: true),
                    onTo: () => _pickDate(from: false),
                  ),
                ),
                if (summarySource.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: _ShiftSummary(
                      items: summarySource,
                      selectedMethod: filters.paymentMethod,
                      onSelectMethod: (method) => ref
                          .read(salesHistoryProvider.notifier)
                          .load(
                            filters: filters.copyWith(paymentMethod: method),
                          ),
                    ),
                  ),
              ],
            ),
          ),
          stickyBelow: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('sales_search'),
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    decoration: const InputDecoration(
                      hintText: 'Search receipt #, customer, till…',
                      isDense: true,
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.search),
                    ),
                    onSubmitted: (q) => ref
                        .read(salesHistoryProvider.notifier)
                        .load(filters: filters.copyWith(search: q)),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  key: const Key('sales_decisions'),
                  tooltip: 'Sale decisions',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const SaleDecisionsPage(),
                    ),
                  ),
                  icon: const Icon(Icons.history),
                ),
                const SizedBox(width: 4),
                IconButton.filledTonal(
                  key: const Key('sales_refresh'),
                  tooltip: 'Refresh',
                  onPressed: () =>
                      ref.read(salesHistoryProvider.notifier).load(),
                  icon: const Icon(Icons.refresh),
                ),
                const SizedBox(width: 4),
                IconButton.filledTonal(
                  key: const Key('sales_scan'),
                  tooltip: 'Scan receipt',
                  onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Receipt scanner is not available yet.'),
                    ),
                  ),
                  icon: const Icon(Icons.qr_code_scanner),
                ),
              ],
            ),
          ),
          filters: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 6, 0, 0),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
                  child: Row(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: CbFilterChip(
                          key: const Key('sales_filter_awaiting'),
                          label: 'Awaiting approval',
                          selected: filters.status == 'pending_approval',
                          compact: true,
                          onTap: () {
                            final selected =
                                filters.status == 'pending_approval';
                            ref.read(salesHistoryProvider.notifier).load(
                              filters: selected
                                  ? filters.copyWith(clearStatus: true)
                                  : filters.copyWith(
                                      status: 'pending_approval',
                                    ),
                            );
                          },
                        ),
                      ),
                      for (final method in const ['', 'mpesa', 'cash'])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: CbFilterChip(
                            key: Key(
                              'sales_method_${method.isEmpty ? 'all' : method}',
                            ),
                            label: method.isEmpty
                                ? 'All (${summarySource.length})'
                                : method == 'mpesa'
                                ? 'M-Pesa (${summarySource.where((s) => s.paymentMethod?.toLowerCase() == 'mpesa').length})'
                                : 'Cash (${summarySource.where((s) => s.paymentMethod?.toLowerCase() == 'cash').length})',
                            selected: filters.paymentMethod == method,
                            compact: true,
                            onTap: () => ref
                                .read(salesHistoryProvider.notifier)
                                .load(
                                  filters: filters.copyWith(
                                    paymentMethod: method,
                                  ),
                                ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (state.loading) const LinearProgressIndicator(minHeight: 2),
            ],
          ),
          body: NotificationListener<ScrollNotification>(
            onNotification: _onListScroll,
            child: _body(state),
          ),
        ),
      ),
    );
  }

  Widget _body(SalesHistoryState state) {
    Future<void> refresh() => ref.read(salesHistoryProvider.notifier).load();
    if (state.loading && state.items.isEmpty) {
      return const LoadingState(label: 'Loading sales…');
    }
    if (state.error != null && state.items.isEmpty) {
      return ErrorState(
        message: state.error!,
        onRetry: refresh,
      );
    }
    if (state.items.isEmpty) {
      return RefreshIndicator(
        onRefresh: refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: MediaQuery.of(context).size.height * 0.45,
              child: EmptyState(
                key: const Key('sales_empty'),
                title: 'No sales',
                message: 'Try a different day or search.',
                primaryLabel: 'Refresh',
                onPrimary: refresh,
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        itemCount: state.items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, i) {
          final sale = state.items[i];
          return _SaleHistoryCard(
            key: Key('sale_row_${sale.id}'),
            sale: sale,
            onTap: () => context.push(AppRoutes.saleDetail(sale.id)),
          );
        },
      ),
    );
  }
}

class _HistoryHeader extends ConsumerWidget {
  const _HistoryHeader();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authControllerProvider).session;
    final storeWide =
        session != null && homeShowsAllSales(session);
    return Row(
      children: [
        const Icon(Icons.receipt_long_outlined, color: AppColors.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Sales History & Search',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
              Text(
                storeWide
                    ? 'Store-wide receipts, payments and audit trail'
                    : 'Your sales only — receipts and payments you recorded',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.mutedForeground,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RangeSelector extends StatelessWidget {
  const _RangeSelector({
    required this.filters,
    required this.onToday,
    required this.onYesterday,
    required this.onWeek,
    required this.onFrom,
    required this.onTo,
  });

  final SalesHistoryFilters filters;
  final VoidCallback onToday;
  final VoidCallback onYesterday;
  final VoidCallback onWeek;
  final VoidCallback onFrom;
  final VoidCallback onTo;

  _DatePreset get _preset {
    final today = formatApiDate(DateTime.now());
    final yesterday = formatApiDate(
      DateTime.now().subtract(const Duration(days: 1)),
    );
    final now = DateTime.now();
    final todayDate = DateTime(now.year, now.month, now.day);
    final monday = todayDate.subtract(
      Duration(days: todayDate.weekday - DateTime.monday),
    );
    final weekFrom = formatApiDate(monday);
    final from = filters.dateFrom;
    final to = filters.dateTo;
    if (from == today && to == today) return _DatePreset.today;
    if (from == yesterday && to == today) return _DatePreset.yesterday;
    if (from == weekFrom && to == today) return _DatePreset.week;
    return _DatePreset.custom;
  }

  String _friendlyDate(String? raw, String empty) {
    final d = parseApiDate(raw);
    if (d == null) return empty;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${d.day} ${months[d.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final preset = _preset;
    final theme = Theme.of(context);

    return CbSurfaceCard(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Period',
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppColors.mutedForeground,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: CbFilterChip(
                  key: const Key('sales_range_today'),
                  label: 'Today',
                  selected: preset == _DatePreset.today,
                  expand: true,
                  onTap: onToday,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: CbFilterChip(
                  key: const Key('sales_range_yesterday'),
                  label: 'Yesterday',
                  selected: preset == _DatePreset.yesterday,
                  expand: true,
                  onTap: onYesterday,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: CbFilterChip(
                  key: const Key('sales_range_week'),
                  label: '7 days',
                  selected: preset == _DatePreset.week,
                  expand: true,
                  onTap: onWeek,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Custom range',
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppColors.mutedForeground,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: CbFilterChip(
                  key: const Key('sales_filter_from'),
                  label: _friendlyDate(filters.dateFrom, 'From'),
                  selected:
                      preset == _DatePreset.custom &&
                      (filters.dateFrom?.isNotEmpty ?? false),
                  leading: const Icon(Icons.calendar_today_outlined),
                  expand: true,
                  onTap: onFrom,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  '→',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: AppColors.mutedForeground,
                  ),
                ),
              ),
              Expanded(
                child: CbFilterChip(
                  key: const Key('sales_filter_to'),
                  label: _friendlyDate(filters.dateTo, 'To'),
                  selected:
                      preset == _DatePreset.custom &&
                      (filters.dateTo?.isNotEmpty ?? false),
                  leading: const Icon(Icons.event_outlined),
                  expand: true,
                  onTap: onTo,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

enum _DatePreset { today, yesterday, week, custom }

class _ShiftSummary extends StatelessWidget {
  const _ShiftSummary({
    required this.items,
    required this.selectedMethod,
    required this.onSelectMethod,
  });

  final List<SaleSummary> items;
  final String selectedMethod;
  final ValueChanged<String> onSelectMethod;

  @override
  Widget build(BuildContext context) {
    final gross = items.fold<double>(0, (sum, sale) => sum + sale.total);
    double tender(String method) => items
        .where((sale) => sale.paymentMethod?.toLowerCase() == method)
        .fold<double>(
          0,
          (sum, sale) =>
              sum +
              (sale.amountPaid > sale.total ? sale.total : sale.amountPaid),
        );

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppColors.radiusSm),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Total Shift Sales (Gross)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.mutedForeground),
                ),
              ),
              const SizedBox(width: 8),
              CbStatusPill(
                label: '${items.length} TXNS',
                variant: CbStatusPillVariant.info,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            formatKes(gross),
            key: const Key('sales_shift_total'),
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _TenderTotal(
                  key: const Key('sales_tender_mpesa'),
                  label: 'M-PESA',
                  value: tender('mpesa'),
                  selected: selectedMethod == 'mpesa',
                  onTap: () => onSelectMethod(
                    selectedMethod == 'mpesa' ? '' : 'mpesa',
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _TenderTotal(
                  key: const Key('sales_tender_cash'),
                  label: 'Cash',
                  value: tender('cash'),
                  selected: selectedMethod == 'cash',
                  onTap: () => onSelectMethod(
                    selectedMethod == 'cash' ? '' : 'cash',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TenderTotal extends StatelessWidget {
  const _TenderTotal({
    super.key,
    required this.label,
    required this.value,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final double value;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AppColors.primary.withValues(alpha: 0.08)
          : AppColors.background,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.border,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.labelSmall),
              Text(
                formatKes(value),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SaleHistoryCard extends StatelessWidget {
  const _SaleHistoryCard({super.key, required this.sale, required this.onTap});

  final SaleSummary sale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final voided = sale.lifecycle.inactive;
    final statusLabel = sale.lifecycle.label;

    return CbSurfaceCard(
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    sale.customerName?.trim().isNotEmpty == true
                        ? sale.customerName!
                        : 'Walk-in Retail',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: voided ? AppColors.destructive : null,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 110),
                  child: Text(
                    formatKes(sale.total),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: voided ? AppColors.destructive : AppColors.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    children: [
                      SaleNumberLabel(
                        saleNumber: '#${sale.saleNumber}',
                        channel: sale.clientChannel,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.mutedForeground,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: switch (sale.saleOrigin) {
                            'field' => AppColors.warning.withValues(alpha: 0.15),
                            'field_load' => AppColors.primary.withValues(alpha: 0.12),
                            _ => AppColors.mutedForeground.withValues(alpha: 0.12),
                          },
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          saleOriginLabel(sale.saleOrigin),
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: switch (sale.saleOrigin) {
                              'field' => AppColors.warning,
                              'field_load' => AppColors.primary,
                              _ => AppColors.mutedForeground,
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  _time(sale.occurredAt),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.mutedForeground,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CbStatusPill(
                        label: statusLabel,
                        variant: sale.lifecycle.pillVariant,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        sale.tenderLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.mutedForeground,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (sale.cashierName != null &&
                          sale.cashierName!.trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          sale.cashierName!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right, size: 18),
              ],
            ),
            if (sale.needsSalespersonAction &&
                (sale.rejectionReason ?? '').trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                sale.rejectionReason!.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.destructive,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}


String _time(String? raw) {
  final parsed = DateTime.tryParse(raw ?? '')?.toLocal();
  if (parsed == null) return raw ?? '';
  final hour = parsed.hour % 12 == 0 ? 12 : parsed.hour % 12;
  final minute = parsed.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${parsed.hour >= 12 ? 'PM' : 'AM'}';
}
