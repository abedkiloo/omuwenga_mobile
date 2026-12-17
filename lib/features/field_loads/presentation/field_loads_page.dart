import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/money.dart';
import '../../../core/theme/app_colors.dart';
import '../../../design_system/buttons/cb_primary_button.dart';
import '../../../design_system/chrome/cb_commit_confirm.dart';
import '../../../design_system/chrome/cb_filter_chip.dart';
import '../../../design_system/chrome/cb_status_pill.dart';
import '../../../design_system/chrome/cb_step_progress.dart';
import '../../../design_system/chrome/cb_sticky_action_bar.dart';
import '../../../design_system/chrome/cb_surface_card.dart';
import '../../customers/application/customers_controllers.dart';
import '../../customers/domain/customer.dart';
import '../../pos/domain/sale_unit_price.dart';
import '../application/field_loads_controller.dart';
import '../domain/field_load.dart';
import '../domain/field_load_confirm.dart';
import '../domain/field_load_display.dart';
import 'create_field_load_panel.dart';

/// Field load on the phone.
///
/// The open load is one screen of stock the agent is carrying. Recording a
/// sale and counting the return are separate steps. One sale can include
/// several products that are already on the load, with one payment. It does
/// not take those units off the shop shelf again.
class FieldLoadsPage extends ConsumerStatefulWidget {
  const FieldLoadsPage({super.key});

  @override
  ConsumerState<FieldLoadsPage> createState() => _FieldLoadsPageState();
}

class _FieldLoadsPageState extends ConsumerState<FieldLoadsPage> {
  final _paid = TextEditingController();
  final _returns = <int, TextEditingController>{};
  final _saleQty = <int, TextEditingController>{};
  final _salePrice = <int, TextEditingController>{};
  CustomerSummary? _customer;
  String _payment = 'cash';
  /// list | detail | create | revise | sale | return
  String _screen = 'list';
  String _filter = 'all';
  /// Field sale sub-steps: customer → products → payment.
  String _salePhase = 'customer';
  bool _paidEdited = false;
  bool _busy = false;

  @override
  void dispose() {
    for (final controller in _saleQty.values) {
      controller.dispose();
    }
    for (final controller in _salePrice.values) {
      controller.dispose();
    }
    _paid.dispose();
    for (final controller in _returns.values) {
      controller.dispose();
    }
    super.dispose();
  }

  TextEditingController _controllerFor(int lineId) {
    return _returns.putIfAbsent(lineId, TextEditingController.new);
  }

  Future<void> _run(
    Future<String?> Function() work,
    String success, {
    bool leaveToList = false,
  }) async {
    setState(() => _busy = true);
    final error = await work();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (error == null) {
        _screen = leaveToList ? 'list' : 'detail';
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error ?? success)),
    );
  }

  /// Ask for confirmation, then run the major field-load action.
  Future<void> _confirmThenRun({
    required String title,
    required String description,
    required String confirmLabel,
    required Key confirmKey,
    required Future<String?> Function() work,
    required String success,
    bool leaveToList = false,
  }) async {
    final ok = await showCommitConfirm(
      context: context,
      title: title,
      description: description,
      confirmLabel: confirmLabel,
      confirmKey: confirmKey,
    );
    if (!ok || !mounted) return;
    await _run(work, success, leaveToList: leaveToList);
  }

  void _openDetail(FieldLoad load) {
    ref.read(fieldLoadsProvider.notifier).select(load.id);
    setState(() => _screen = 'detail');
  }

  void _backToList() {
    setState(() => _screen = 'list');
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fieldLoadsProvider);
    final load = state.selected;
    final selling = load != null && load.isOpen && _screen == 'sale';
    final returning = load != null && load.isOpen && _screen == 'return';
    final onList = _screen == 'list';
    final onDetail = _screen == 'detail' && load != null;

    return Scaffold(
      backgroundColor: AppColors.background,
      resizeToAvoidBottomInset: true,
      body: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => ref.read(fieldLoadsProvider.notifier).load(),
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                children: [
                  if (_screen == 'create')
                    CreateFieldLoadPanel(
                      onDone: _backToList,
                      onCancel: _backToList,
                    )
                  else if (_screen == 'revise' &&
                      load != null &&
                      load.isIssueRejected)
                    CreateFieldLoadPanel(
                      revise: load,
                      onDone: () => setState(() => _screen = 'detail'),
                      onCancel: () => setState(() => _screen = 'detail'),
                    )
                  else if (selling)
                    _saleStep(load)
                  else if (returning)
                    _returnStep(load)
                  else if (onDetail)
                    ..._detailStep(state, load)
                  else
                    ..._listStep(state),
                ],
              ),
            ),
          ),
          if (onDetail && load.isOpen && !selling && !returning)
            _stockActions(load),
          if (onList && (state.book?.canIssue ?? false))
            CbStickyActionBar(
              primaryKey: const Key('field_load_create'),
              primaryLabel: 'New field load',
              onPrimary:
                  _busy ? null : () => setState(() => _screen = 'create'),
              safeArea: false,
            ),
        ],
      ),
    );
  }


  /// Keeps the 5-step lifecycle bar from overflowing narrow phones.
  Widget _lifecycleBar(FieldLoad load, {bool returning = false, Key? key}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final child = CbStepProgress(
          key: key,
          labels: fieldLoadLifecycleLabels,
          currentIndex: fieldLoadLifecycleIndex(load, returning: returning),
        );
        if (constraints.maxWidth >= 380) return child;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: 420, child: child),
        );
      },
    );
  }

  /// Filterable list of loads (web list view on the phone).
  List<Widget> _listStep(FieldLoadsState state) {
    final theme = Theme.of(context);
    final loads = state.book?.loads ?? const <FieldLoad>[];
    final visible =
        loads.where((row) => fieldLoadMatchesFilter(row, _filter)).toList();
    final empty = fieldLoadFilters
        .firstWhere(
          (item) => item.$1 == _filter,
          orElse: () => fieldLoadFilters.first,
        )
        .$3;

    return [
      Text('Field loads', style: theme.textTheme.titleLarge),
      const SizedBox(height: 4),
      Text(
        'Stock your salespeople carry, from shop shelf to return.',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: AppColors.mutedForeground,
        ),
      ),
      const SizedBox(height: 12),
      SizedBox(
        height: 40,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final item in fieldLoadFilters)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: CbFilterChip(
                  key: Key('field_load_filter_${item.$1}'),
                  label: item.$2,
                  compact: true,
                  selected: _filter == item.$1,
                  onTap: () => setState(() => _filter = item.$1),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Text(
        'Loads that need someone to act come first.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: AppColors.mutedForeground,
        ),
      ),
      if (state.loading && state.book == null)
        const Padding(
          padding: EdgeInsets.only(top: 24),
          child: Center(child: CircularProgressIndicator()),
        ),
      if (state.error != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            state.error!,
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ),
      if (!state.loading && visible.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 32),
          child: Text(
            empty,
            key: const Key('field_load_list_empty'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.mutedForeground,
            ),
          ),
        ),
      for (final row in visible) ...[
        const SizedBox(height: 8),
        _listRow(row),
      ],
    ];
  }

  Widget _listRow(FieldLoad load) {
    final shown = fieldLoadDisplayStatus(load);
    final short = fieldLoadShortageUnits(load.lines);
    final needsAction = shown == 'awaiting_issue' ||
        shown == 'pending_review' ||
        shown == 'shortage';
    final pillVariant = switch (shown) {
      'open' => CbStatusPillVariant.success,
      'accepted' => CbStatusPillVariant.info,
      'shortage' ||
      'awaiting_issue' ||
      'pending_review' ||
      'issue_rejected' =>
        CbStatusPillVariant.warning,
      _ => CbStatusPillVariant.neutral,
    };
    return CbSurfaceCard(
      key: Key('field_load_row_${load.id}'),
      onTap: () => _openDetail(load),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      load.agentName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    Text(
                      load.reference.isEmpty
                          ? 'Load ${load.id}'
                          : load.reference,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.mutedForeground,
                          ),
                    ),
                  ],
                ),
              ),
              CbStatusPill(
                label: fieldLoadStatusLabel(shown, shortageUnits: short),
                variant: pillVariant,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            fieldLoadCarryingLabel(load.lines),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  fieldLoadHasSales(load)
                      ? 'Expected ${formatKes(double.tryParse(load.expected) ?? 0, dropTrailingZeros: true)}'
                      : fieldLoadNoSalesLabel(load),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.mutedForeground,
                      ),
                ),
              ),
              Text(
                fieldLoadNextStepLabel(shown),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: needsAction ? AppColors.warning : AppColors.primary,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// One load: stepper, bag, sales, manager actions.
  List<Widget> _detailStep(FieldLoadsState state, FieldLoad load) {
    final theme = Theme.of(context);
    final shown = fieldLoadDisplayStatus(load);
    final short = fieldLoadShortageUnits(load.lines);

    return [
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('field_load_back_list'),
          onPressed: _backToList,
          icon: const Icon(Icons.arrow_back, size: 18),
          label: const Text('Back to loads'),
        ),
      ),
      Text(
        load.reference.isEmpty
            ? 'My load · Load ${load.id}'
            : 'My load · ${load.reference}',
        style:
            theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
      ),
      Text(
        [
          load.agentName,
          if (_issuedLabel(load.issuedAt).isNotEmpty)
            'released ${_issuedLabel(load.issuedAt)}',
        ].join(' · '),
        style: theme.textTheme.bodyMedium?.copyWith(
          color: AppColors.mutedForeground,
        ),
      ),
      const SizedBox(height: 8),
      CbStatusPill(
        label: fieldLoadStatusLabel(shown, shortageUnits: short),
        variant: shown == 'open'
            ? CbStatusPillVariant.success
            : shown == 'accepted'
                ? CbStatusPillVariant.info
                : CbStatusPillVariant.warning,
      ),
      const SizedBox(height: 12),
      _lifecycleBar(load, key: const Key('field_load_lifecycle')),
      const SizedBox(height: 8),
      if (load.isOpen) ...[
        Text('In my bag', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          'Taken, sold, and what is still with you.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: AppColors.mutedForeground,
          ),
        ),
        for (final line in load.lines) ...[
          const SizedBox(height: 8),
          _bagCard(load, line),
        ],
      ] else ...[
        Text(
          load.isAwaitingIssue || load.isIssueRejected
              ? 'Quantities to approve'
              : 'Stock accountability',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(
          load.isAwaitingIssue
              ? 'Shop stock stays on the shelf until a manager approves it.'
              : 'Taken, sold, returned, and what is still missing.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: AppColors.mutedForeground,
          ),
        ),
        for (final line in load.lines) ...[
          const SizedBox(height: 8),
          _accountabilityCard(load, line),
        ],
      ],
      if (short > 0 && (load.isPending || shown == 'shortage')) ...[
        const SizedBox(height: 12),
        Container(
          key: const Key('field_load_shortage_banner'),
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFFEF3C7),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
          ),
          child: Text(
            'Short by $short unit${short == 1 ? '' : 's'}. Missing stock is recorded against this load.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.warning,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
      if (fieldLoadHasSales(load)) ...[
        const SizedBox(height: 16),
        Text('Sales on this load', style: theme.textTheme.titleMedium),
        for (final sale in load.sales) ...[
          const SizedBox(height: 6),
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(
              sale.saleNumber.isEmpty ? 'Sale ${sale.id}' : sale.saleNumber,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              [
                if (sale.isAwaitingApproval) 'Waiting for manager approval',
                if (sale.customerName.isNotEmpty) sale.customerName,
                if (sale.paymentMethod.isNotEmpty) sale.paymentMethod,
              ].join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: sale.isAwaitingApproval
                  ? const TextStyle(
                      color: AppColors.warning,
                      fontWeight: FontWeight.w600,
                    )
                  : null,
            ),
            trailing: Text(
              formatKes(
                double.tryParse(sale.total) ?? 0,
                dropTrailingZeros: true,
              ),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ] else if (!load.isAwaitingIssue && !load.isIssueRejected) ...[
        const SizedBox(height: 12),
        Text(
          fieldLoadNoSalesLabel(load),
          key: const Key('field_load_no_sales'),
          style: theme.textTheme.bodyMedium,
        ),
      ],
      if (!load.isOpen && !load.isAwaitingIssue && !load.isIssueRejected) ...[
        const SizedBox(height: 12),
        Text(
          'Money · expected ${formatKes(double.tryParse(load.expected) ?? 0, dropTrailingZeros: true)}'
          ' · collected ${formatKes(double.tryParse(load.collected) ?? 0, dropTrailingZeros: true)}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: AppColors.mutedForeground,
          ),
        ),
      ],
      if (load.isAwaitingIssue && (state.book?.canApprove ?? false)) ...[
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.success),
            onPressed: _busy
                ? null
                : () => _confirmThenRun(
                      title: 'Approve these units?',
                      description:
                          confirmApproveIssueMessage(load.lines.length),
                      confirmLabel: 'Approve quantities',
                      confirmKey: const Key('field_load_confirm_approve_issue'),
                      work: () => ref
                          .read(fieldLoadsProvider.notifier)
                          .approveIssue(load.id),
                      success:
                          'Load approved. Those quantities have left the shop.',
                      leaveToList: true,
                    ),
            child: const Text('Approve quantities'),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: OutlinedButton(
            key: const Key('field_load_send_back_issue'),
            onPressed: _busy
                ? null
                : () => _run(
                      () => ref
                          .read(fieldLoadsProvider.notifier)
                          .declineIssue(load.id),
                      'Sent back to the sales person.',
                      leaveToList: true,
                    ),
            child: const Text('Send back'),
          ),
        ),
      ],
      if (load.isAwaitingIssue && !(state.book?.canApprove ?? false)) ...[
        const SizedBox(height: 16),
        const Text(
          'Waiting for a manager to approve these quantities. Shop stock has not moved yet.',
        ),
      ],
      if (load.isIssueRejected) ...[
        const SizedBox(height: 16),
        if (load.reviewNote.isNotEmpty) Text(load.reviewNote),
        if (state.book?.canIssue ?? false) ...[
          const SizedBox(height: 8),
          CbPrimaryButton(
            key: const Key('field_load_revise'),
            label: 'Correct and send again',
            onPressed:
                _busy ? null : () => setState(() => _screen = 'revise'),
          ),
        ],
      ],
      if (load.isPending && (state.book?.canApprove ?? false)) ...[
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.success),
            onPressed: _busy
                ? null
                : () {
                    final shortage = short > 0;
                    _confirmThenRun(
                      title: shortage
                          ? 'Approve mismatched return?'
                          : 'Approve this return?',
                      description: confirmAcceptReturnMessage(
                        itemCount: load.lines.length,
                        hasMismatchOrShortage: shortage,
                      ),
                      confirmLabel: shortage
                          ? 'Approve anyway'
                          : 'Approve reconciliation',
                      confirmKey: const Key('field_load_confirm_accept'),
                      work: () =>
                          ref.read(fieldLoadsProvider.notifier).accept(load.id),
                      success: 'Returns are back on the shelf.',
                      leaveToList: true,
                    );
                  },
            child: const Text('Approve reconciliation'),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: OutlinedButton(
            key: const Key('field_load_send_back_return'),
            onPressed: _busy
                ? null
                : () => _run(
                      () =>
                          ref.read(fieldLoadsProvider.notifier).reject(load.id),
                      'Sent back to be counted again.',
                      leaveToList: true,
                    ),
            child: const Text('Send back to recount'),
          ),
        ),
      ],
    ];
  }

  /// Open-load bag card: Taken / Sold / Left.
  Widget _bagCard(FieldLoad load, FieldLoadLine line) {
    final canSell = load.isOpen && line.available > 0;
    return CbSurfaceCard(
      onTap: canSell ? () => _openSale(load) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            line.productName,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: Text('Taken: ${line.taken}')),
              Expanded(child: Text('Sold: ${line.sold}')),
              Expanded(
                child: Text(
                  'Left: ${line.available}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text('${_unitPrice(line.unitPrice)}/unit'),
        ],
      ),
    );
  }

  /// Non-open accountability card: Taken / Sold / Returning / Check.
  Widget _accountabilityCard(FieldLoad load, FieldLoadLine line) {
    final returned = line.returned;
    final check = fieldLoadReturnCheckLabel(
      taken: line.taken,
      sold: line.sold,
      returned: returned,
    );
    final checkColor = check == 'Adds up'
        ? AppColors.success
        : check == "Doesn't add up"
            ? AppColors.warning
            : AppColors.mutedForeground;
    return CbSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            line.productName,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: Text('Taken: ${line.taken}')),
              Expanded(child: Text('Sold: ${line.sold}')),
              Expanded(
                child: Text(
                  returned == null ? 'Returning: —' : 'Returning: $returned',
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            check,
            style: TextStyle(color: checkColor, fontWeight: FontWeight.w700),
          ),
          if ((line.missing ?? 0) > 0) ...[
            const SizedBox(height: 4),
            Text(
              'Missing: ${line.missing}',
              style: const TextStyle(
                color: AppColors.warning,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _stockActions(FieldLoad load) {
    final canSell = load.lines.any((line) => line.available > 0);
    return Material(
      color: AppColors.surface,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CbPrimaryButton(
                key: const Key('field_load_sell'),
                label: 'Sell from this load',
                onPressed: _busy || !canSell ? null : () => _openSale(load),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton(
                  key: const Key('field_load_return'),
                  onPressed: _busy ? null : () => _openReturn(load),
                  child: const Text("I'm returning to shop"),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Compact step marker for the field-sale wizard (1–3).
  Widget _saleStepHeader({
    required int step,
    required String title,
    required String hint,
  }) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Step $step of 3',
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
        const SizedBox(height: 2),
        _stepTitle(title),
        Text(hint),
        const SizedBox(height: 8),
        if (_customer != null) ...[
          Container(
            key: const Key('field_load_sale_customer_chip'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              'Customer: ${_customer!.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall,
            ),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _saleStep(FieldLoad load) {
    final selling = load.lines.where((line) => line.available > 0).toList();
    final total = _basketTotal(selling);
    final chosen = _saleLines(selling);

    if (_salePhase == 'customer') {
      return Column(
        key: const Key('field_load_sale_customer'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _saleStepHeader(
            step: 1,
            title: 'Who is buying?',
            hint:
                'Choose the customer first. Walk-in is fine for a full cash or M-Pesa payment.',
          ),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton.tonal(
              key: const Key('field_load_sale_pick_customer'),
              onPressed: _busy ? null : () => _pickCustomer(),
              child: Text(
                _customer == null ? 'Choose customer' : _customer!.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (_customer != null)
            TextButton(
              key: const Key('field_load_sale_clear_customer'),
              onPressed: _busy
                  ? null
                  : () => setState(() => _customer = null),
              child: const Text('Use walk-in instead'),
            ),
          const SizedBox(height: 16),
          CbPrimaryButton(
            key: const Key('field_load_sale_continue_customer'),
            label: _customer == null
                ? 'Continue as walk-in'
                : 'Continue to products',
            onPressed: () => setState(() => _salePhase = 'goods'),
          ),
        ],
      );
    }

    if (_salePhase == 'goods') {
      return Column(
        key: const Key('field_load_sale_goods'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _saleStepHeader(
            step: 2,
            title: 'What are they taking?',
            hint:
                'Charge starts at Retail (MRP). Choose Retail or Wholesale, or type any amount down to wholesale. Leave others at zero.',
          ),
          TextButton(
            key: const Key('field_load_sale_back_customer'),
            onPressed:
                _busy ? null : () => setState(() => _salePhase = 'customer'),
            child: const Text('Change customer'),
          ),
          const SizedBox(height: 4),
          for (final line in selling) ...[
            CbSurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line.productName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  Text(
                    '${line.available} left · Retail ${_unitPrice(line.retailPrice)} · Wholesale ${_unitPrice(line.wholesalePrice)}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.mutedForeground,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: Key('field_load_price_${line.id}'),
                          controller:
                              _salePriceController(line.id, line.retailPrice),
                          textAlign: TextAlign.right,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            isDense: true,
                            border: OutlineInputBorder(),
                            labelText: 'Charge',
                          ),
                          onChanged: (_) {
                            if (!_paidEdited &&
                                !fieldLoadPaymentIsDebt(_payment)) {
                              setState(() {
                                _paid.text =
                                    _moneyInput(_basketTotal(selling));
                              });
                            } else {
                              setState(() {});
                            }
                          },
                        ),
                      ),
                      TextButton(
                        key: Key('field_load_price_retail_${line.id}'),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () {
                          _salePriceController(line.id, line.retailPrice).text =
                              _formatUnitPriceInput(line.retailPrice);
                          setState(() {
                            if (!_paidEdited &&
                                !fieldLoadPaymentIsDebt(_payment)) {
                              _paid.text = _moneyInput(_basketTotal(selling));
                            }
                          });
                        },
                        child: const Text('Retail'),
                      ),
                      TextButton(
                        key: Key('field_load_price_wholesale_${line.id}'),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () {
                          _salePriceController(line.id, line.retailPrice).text =
                              _formatUnitPriceInput(line.wholesalePrice);
                          setState(() {
                            if (!_paidEdited &&
                                !fieldLoadPaymentIsDebt(_payment)) {
                              _paid.text = _moneyInput(_basketTotal(selling));
                            }
                          });
                        },
                        child: const Text('WS'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _stepperButton(
                        Icons.remove,
                        () =>
                            _setQuantity(selling, line, _quantityFor(line) - 1),
                      ),
                      SizedBox(
                        width: 72,
                        child: TextField(
                          key: Key('field_load_qty_${line.id}'),
                          controller: _saleController(line.id),
                          textAlign: TextAlign.center,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: const InputDecoration(
                            isDense: true,
                            border: OutlineInputBorder(),
                            labelText: 'Qty',
                          ),
                          onChanged: (_) => _setQuantity(
                            selling,
                            line,
                            _quantityFor(line),
                            fromField: true,
                          ),
                        ),
                      ),
                      _stepperButton(
                        Icons.add,
                        () =>
                            _setQuantity(selling, line, _quantityFor(line) + 1),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          Text('Total', style: Theme.of(context).textTheme.bodySmall),
          Text(
            formatKes(total, dropTrailingZeros: true),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 12),
          CbPrimaryButton(
            key: const Key('field_load_sale_continue'),
            label: 'Continue to payment',
            onPressed: () {
              if (chosen.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Enter a quantity for at least one product.'),
                  ),
                );
                return;
              }
              final priceError = _priceErrorFor(selling);
              if (priceError != null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(priceError)),
                );
                return;
              }
              setState(() => _salePhase = 'pay');
            },
          ),
        ],
      );
    }

    return Column(
      key: const Key('field_load_sale_pay'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _saleStepHeader(
          step: 3,
          title: 'Payment',
          hint:
              '${chosen.length} product${chosen.length == 1 ? '' : 's'} · ${formatKes(total, dropTrailingZeros: true)}',
        ),
        TextButton(
          key: const Key('field_load_sale_back_goods'),
          onPressed: _busy ? null : () => setState(() => _salePhase = 'goods'),
          child: const Text('Change products'),
        ),
        const SizedBox(height: 8),
        const Text('Payment'),
        const SizedBox(height: 4),
        Row(
          children: [
            for (final choice in const ['cash', 'mpesa', 'debt']) ...[
              if (choice != 'cash') const SizedBox(width: 6),
              Expanded(child: _paymentButton(selling, choice)),
            ],
          ],
        ),
        if (fieldLoadPaymentIsDebt(_payment)) ...[
          const SizedBox(height: 8),
          const Text(
            'Debt puts the full sale on this customer\'s account. Nothing is received now.',
          ),
        ],
        if (fieldLoadPaymentIsDebt(_payment) && _customer == null) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: OutlinedButton(
              key: const Key('field_load_sale_debt_pick_customer'),
              onPressed: _busy
                  ? null
                  : () => _pickCustomer(requireCustomer: true),
              child: const Text('Choose customer (required for debt)'),
            ),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _paid,
          enabled: !fieldLoadPaymentIsDebt(_payment),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Amount received',
            helperText: fieldLoadPaymentIsDebt(_payment)
                ? 'Debt records KES 0 received now.'
                : 'One amount for every product in this sale.',
          ),
          onChanged: (_) => _paidEdited = true,
        ),
        const SizedBox(height: 12),
        CbPrimaryButton(
          key: const Key('field_load_save'),
          label: 'Save sale',
          onPressed: _busy
              ? null
              : () {
                  final priceError = _priceErrorFor(selling);
                  if (priceError != null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(priceError)),
                    );
                    setState(() => _salePhase = 'goods');
                    return;
                  }
                  final lines = _saleLines(selling);
                  if (lines.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content:
                            Text('Enter a quantity for at least one product.'),
                      ),
                    );
                    setState(() => _salePhase = 'goods');
                    return;
                  }
                  final isDebt = fieldLoadPaymentIsDebt(_payment);
                  if (isDebt && _customer == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Choose a customer for a debt sale.'),
                      ),
                    );
                    setState(() => _salePhase = 'customer');
                    return;
                  }
                  final paidText = isDebt
                      ? '0'
                      : (_paid.text.trim().isEmpty ? '0' : _paid.text.trim());
                  final paidAmount = double.tryParse(paidText) ?? -1;
                  if (!isDebt && paidAmount < 0) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Enter the amount received.'),
                      ),
                    );
                    return;
                  }
                  if (_payment == 'mpesa' && paidAmount != total) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('M-Pesa must pay this sale in full.'),
                      ),
                    );
                    return;
                  }
                  if (!isDebt && paidAmount < total && _customer == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Choose a customer when the sale is not fully paid.',
                        ),
                      ),
                    );
                    setState(() => _salePhase = 'customer');
                    return;
                  }
                  _run(
                    () => ref.read(fieldLoadsProvider.notifier).sell(
                          loadId: load.id,
                          lines: lines,
                          customerId: _customer?.id,
                          amountPaid: paidText,
                          paymentMethod: isDebt ? 'debt' : _payment,
                        ),
                    isDebt
                        ? 'Field load debt sale recorded.'
                        : 'Field load sale recorded.',
                  );
                },
        ),
      ],
    );
  }

  Widget _returnStep(FieldLoad load) {
    final blocked = load.lines.any((line) => _missingCount(line) < 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _stepTitle('Return to shop'),
        _lifecycleBar(
          load,
          returning: true,
          key: const Key('field_load_return_lifecycle'),
        ),
        const SizedBox(height: 8),
        const Text(
          'Count your bag and enter what you are bringing back.',
        ),
        Text(
          'Sold comes from the sales recorded on this load.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.mutedForeground,
              ),
        ),
        for (final line in load.lines) ...[
          const SizedBox(height: 12),
          CbSurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.productName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: Text('Taken: ${line.taken}')),
                    Expanded(child: Text('Sold: ${line.sold}')),
                    Expanded(
                      child: Text(
                        fieldLoadReturnCheckLabel(
                          taken: line.taken,
                          sold: line.sold,
                          returned: int.tryParse(_controllerFor(line.id).text),
                        ),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: _missingCount(line) == 0
                              ? AppColors.success
                              : _controllerFor(line.id).text.trim().isEmpty
                                  ? AppColors.mutedForeground
                                  : AppColors.warning,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  key: Key('return_${line.id}'),
                  controller: _controllerFor(line.id),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'Returning',
                    helperText: _missingCount(line) < 0
                        ? 'That is more than the units still out.'
                        : _missingCount(line) == 0
                            ? 'Adds up'
                            : 'Missing ${_missingCount(line)}',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        CbPrimaryButton(
          key: const Key('field_load_submit_count'),
          label: 'Send return to manager',
          onPressed: _busy || blocked
              ? null
              : () {
                  final mismatch =
                      load.lines.any((line) => _missingCount(line) != 0);
                  _confirmThenRun(
                    title: mismatch
                        ? 'Return counts do not match'
                        : 'Send return to manager?',
                    description: confirmSubmitReturnMessage(
                      itemCount: load.lines.length,
                      hasMismatch: mismatch,
                    ),
                    confirmLabel:
                        mismatch ? 'Send return anyway' : 'Send return',
                    confirmKey: const Key('field_load_confirm_return'),
                    work: () =>
                        ref.read(fieldLoadsProvider.notifier).submitReturn(
                              loadId: load.id,
                              lines: load.lines,
                              returned: {
                                for (final line in load.lines)
                                  line.id: int.tryParse(
                                        _controllerFor(line.id).text,
                                      ) ??
                                      0,
                              },
                            ),
                    success: 'Return count sent to the manager.',
                    leaveToList: true,
                  );
                },
        ),
      ],
    );
  }

  Widget _stepTitle(String title) {
    return Row(
      children: [
        IconButton(
          onPressed: () => setState(() => _screen = 'detail'),
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back to load',
        ),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
      ],
    );
  }

  Widget _stepperButton(IconData icon, VoidCallback onPressed) {
    return SizedBox(
      width: 48,
      height: 48,
      child: IconButton.filledTonal(
        onPressed: onPressed,
        icon: Icon(icon),
      ),
    );
  }

  Widget _paymentButton(List<FieldLoadLine> lines, String choice) {
    final selected = _payment == choice;
    final label = choice == 'mpesa'
        ? 'M-Pesa'
        : fieldLoadPaymentIsDebt(choice)
            ? 'Debt'
            : 'Cash';
    return SizedBox(
      height: 44,
      child: selected
          ? FilledButton(
              onPressed: () => _choosePayment(lines, choice),
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            )
          : OutlinedButton(
              onPressed: () => _choosePayment(lines, choice),
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
    );
  }

  /// Opens one sale for every product still on [load].
  ///
  /// Each quantity starts blank, which means that product is not in the
  /// sale. Unit prices start at Retail (MRP) and may go down to wholesale
  /// or higher. A typed quantity is later capped at the units still available,
  /// 0–100000. This does not move shop stock.
  ///
  /// Returns immediately after the step is shown.
  void _openSale(FieldLoad load) {
    setState(() {
      _screen = 'sale';
      _salePhase = 'customer';
      _customer = null;
      _payment = 'cash';
      _paidEdited = false;
      _paid.text = '';
      for (final line in load.lines.where((item) => item.available > 0)) {
        _saleController(line.id).text = '';
        _salePriceController(line.id, line.retailPrice).text =
            _formatUnitPriceInput(line.retailPrice);
      }
    });
  }

  /// Controller for one product's sale quantity. [id] is the load line.
  ///
  /// A missing controller starts empty. At most one controller per line.
  TextEditingController _saleController(int id) {
    return _saleQty.putIfAbsent(id, () => TextEditingController());
  }

  /// Controller for one product's charged unit price. [id] is the load line.
  ///
  /// Missing controllers start at [catalogPrice] (selling-price floor).
  /// At most one controller per line.
  TextEditingController _salePriceController(int id, String catalogPrice) {
    return _salePrice.putIfAbsent(
      id,
      () => TextEditingController(text: _formatUnitPriceInput(catalogPrice)),
    );
  }

  /// Formats a catalog unit price for the editable price field.
  ///
  /// [raw] is a money string from the API (0–12 chars). Returns a compact
  /// decimal string suitable for typing. Empty or invalid input becomes `0`.
  String _formatUnitPriceInput(String raw) {
    final amount = _unitAmount(raw);
    if (amount.truncateToDouble() == amount) {
      return amount.toStringAsFixed(0);
    }
    return amount.toStringAsFixed(2);
  }

  /// Opens the return count for [load].
  ///
  /// Each empty return starts as the units still out, so a full return is
  /// already filled in. A return above the units still out is blocked.
  /// The manager still accepts the count before stock goes back on the shelf.
  ///
  /// Returns immediately. Does nothing when the load is not open.
  void _openReturn(FieldLoad load) {
    if (!load.isOpen) return;
    for (final line in load.lines) {
      final controller = _controllerFor(line.id);
      if (controller.text.trim().isEmpty) {
        controller.text = '${line.available}';
      }
    }
    setState(() => _screen = 'return');
  }

  /// Sets the sale quantity for [line] and keeps the received amount in step.
  ///
  /// [lines] is every product still on the load, at most 40, so the suggested
  /// amount is the whole sale. [next] is clamped from 0 to the units still
  /// available, at most 100000. Zero leaves that product out. When [fromField]
  /// is true the typed text is kept even if it is still empty. Does not
  /// record the sale.
  void _setQuantity(
    List<FieldLoadLine> lines,
    FieldLoadLine line,
    int next, {
    bool fromField = false,
  }) {
    final cap = line.available < 0 ? 0 : line.available;
    final qty = next.clamp(0, cap > 100000 ? 100000 : cap);
    setState(() {
      final field = _saleController(line.id);
      if (!fromField || field.text.isNotEmpty) {
        field.text = '$qty';
      }
      if (!_paidEdited && !fieldLoadPaymentIsDebt(_payment)) {
        _paid.text = _moneyInput(_basketTotal(lines));
      }
    });
  }

  /// Whole units typed for [line]. Blank is 0. Does not exceed 100000.
  int _quantityFor(FieldLoadLine line) {
    final parsed = int.tryParse(_saleController(line.id).text) ?? 0;
    if (parsed < 0) return 0;
    return parsed > 100000 ? 100000 : parsed;
  }

  /// Charged unit price for [line], or Retail when blank.
  ///
  /// Typed values must be finite and non-negative. Invalid input falls back
  /// to retail so the basket preview stays usable.
  double _chargedUnitPrice(FieldLoadLine line) {
    final retail = _unitAmount(line.retailPrice);
    final raw = _salePriceController(line.id, line.retailPrice).text.trim();
    if (raw.isEmpty) return retail;
    final typed = double.tryParse(raw);
    if (typed == null || typed.isNaN || typed < 0) return retail;
    return typed;
  }

  /// First wholesale-floor violation among products with quantity ≥ 1.
  ///
  /// [lines] is at most 40 load lines. Returns null when every charged
  /// price is at or above wholesale.
  String? _priceErrorFor(List<FieldLoadLine> lines) {
    for (final line in lines.take(40)) {
      if (_quantityFor(line) < 1) continue;
      final error = saleUnitPriceOverrideError(
        catalogPrice: _unitAmount(line.wholesalePrice),
        requestedPrice: _chargedUnitPrice(line),
      );
      if (error != null) return error;
    }
    return null;
  }

  /// Sale total using charged unit prices for products with quantity ≥ 1.
  ///
  /// [lines] is the products still on the load, at most 40. A zero quantity
  /// adds nothing. Does not record the sale.
  double _basketTotal(List<FieldLoadLine> lines) {
    var total = 0.0;
    for (final line in lines.take(40)) {
      final qty = _quantityFor(line);
      if (qty < 1) continue;
      final cap = line.available < 0 ? 0 : line.available;
      final used = qty > cap ? cap : qty;
      total += _chargedUnitPrice(line) * used;
    }
    return total;
  }

  /// Products with a quantity of at least 1, capped at what is still out.
  ///
  /// Returns at most 40 maps the sell API accepts, each with ``unit_price``
  /// at or above catalog. An empty list means the sale should not be sent.
  List<Map<String, dynamic>> _saleLines(List<FieldLoadLine> lines) {
    final body = <Map<String, dynamic>>[];
    for (final line in lines) {
      if (body.length >= 40) break;
      final cap = line.available < 1 ? 0 : line.available;
      var qty = _quantityFor(line);
      if (qty > cap) qty = cap;
      if (qty < 1) continue;
      body.add({
        'product_id': line.productId,
        'quantity': qty,
        'unit_price': _chargedUnitPrice(line).toStringAsFixed(2),
        if (line.variantId != null) 'variant_id': line.variantId,
      });
    }
    return body;
  }

  void _choosePayment(List<FieldLoadLine> lines, String choice) {
    setState(() {
      _payment = choice;
      if (fieldLoadPaymentIsDebt(choice)) {
        _paid.text = '0';
      } else if (!_paidEdited) {
        _paid.text = _moneyInput(_basketTotal(lines));
      }
    });
  }

  /// Units returned subtracted from the units still out.
  ///
  /// A blank field counts as 0. The result can be negative when the typed
  /// return is larger than what is still out. It does not change stock.
  int _missingCount(FieldLoadLine line) {
    final returned = int.tryParse(_controllerFor(line.id).text) ?? 0;
    return line.available - returned;
  }

  /// Opens the customer search used when recording a field-load sale.
  ///
  /// Search uses the same lookup as the shop: name, phone, or place.
  /// Walk-in closes the dialog with no customer. At most 20 matches.
  /// The list height is half the screen, capped at 320, so a small phone
  /// can still reach Walk-in.
  ///
  /// Returns when the dialog closes.
  ///
  /// A failed lookup leaves the list empty.
  Future<void> _pickCustomer({bool requireCustomer = false}) async {
    final search = TextEditingController();
    final height = MediaQuery.sizeOf(context).height;
    final listHeight = height * 0.5 > 320 ? 320.0 : height * 0.5;
    final picked = await showDialog<CustomerSummary>(
      context: context,
      builder: (context) {
        var matches = <CustomerSummary>[];
        var looking = false;
        return StatefulBuilder(
          builder: (context, setDialog) {
            Future<void> find() async {
              setDialog(() => looking = true);
              final result = await ref.read(customersApiProvider).list(
                    search: search.text,
                    pageSize: 20,
                  );
              final rows = result.getOrNull()?.results ?? const <CustomerSummary>[];
              setDialog(() {
                looking = false;
                matches = rows;
              });
            }

            return AlertDialog(
              insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              title: Text(requireCustomer ? 'Customer (required for debt)' : 'Customer'),
              content: SizedBox(
                width: double.maxFinite,
                height: listHeight,
                child: Column(
                  children: [
                    TextField(
                      key: const Key('field_load_customer_search'),
                      controller: search,
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(
                        labelText: 'Name, phone, or place',
                      ),
                      onSubmitted: looking ? null : (_) => find(),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: looking ? null : find,
                        child: const Text('Find'),
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        children: [
                          for (final customer in matches)
                            ListTile(
                              title: Text(customer.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: customer.locationLine.isEmpty
                                  ? null
                                  : Text(
                                      customer.locationLine,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                              onTap: () => Navigator.of(context).pop(customer),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                if (!requireCustomer)
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Walk-in'),
                  ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(_customer),
                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        );
      },
    );
    search.dispose();
    if (!mounted) return;
    if (picked == null && requireCustomer) return;
    setState(() => _customer = picked);
  }
}

/// Short issued date, such as `16 Nov 2026`. Blank when [iso] is empty.
String _issuedLabel(String iso) {
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return '';
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final local = parsed.toLocal();
  return '${local.day} ${months[local.month - 1]} ${local.year}';
}

/// Catalog price as `KES 150`, or `KES 0` when the price is missing.
String _unitPrice(String raw) => formatKes(_unitAmount(raw), dropTrailingZeros: true);

/// Decimal price, never below zero. A blank or bad value is 0.
double _unitAmount(String raw) {
  final value = double.tryParse(raw) ?? 0;
  return value < 0 ? 0 : value;
}

/// Whole-number money for an input, or 2 decimals when there are cents.
String _moneyInput(double value) {
  if (value == value.roundToDouble()) return value.round().toString();
  return value.toStringAsFixed(2);
}

