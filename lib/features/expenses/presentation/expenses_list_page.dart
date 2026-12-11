import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/format/money.dart';
import '../../../design_system/chrome/notes_field.dart';
import '../../../core/media/image_upload_guard.dart';
import '../../../core/theme/app_colors.dart';
import '../../../design_system/chrome/cb_bounded_sheet.dart';
import '../../../design_system/chrome/cb_filter_chip.dart';
import '../../../design_system/chrome/cb_surface_card.dart';
import '../../../design_system/states/async_states.dart';
import '../../approvals/application/approvals_controller.dart';
import '../../auth/application/auth_controller.dart';
import '../application/expenses_controller.dart';
import '../domain/expense.dart';
import 'expense_decisions_page.dart';


String _todayIso() {
  final now = DateTime.now();
  return '${now.year.toString().padLeft(4, '0')}-'
      '${now.month.toString().padLeft(2, '0')}-'
      '${now.day.toString().padLeft(2, '0')}';
}

class ExpensesListPage extends ConsumerStatefulWidget {
  const ExpensesListPage({super.key});

  @override
  ConsumerState<ExpensesListPage> createState() => _ExpensesListPageState();
}

class _ExpensesListPageState extends ConsumerState<ExpensesListPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(expensesProvider.notifier).load();
    });
  }

  Future<void> _openClaim() async {
    final saved = await showCbBoundedSheet<bool>(
      context: context,
      builder: (_) => const _ClaimSheet(),
    );
    if (saved == true && mounted) {
      await ref.read(expensesProvider.notifier).load();
    }
  }

  Future<void> _openForm({Expense? expense}) async {
    final saved = await showCbBoundedSheet<bool>(
      context: context,
      builder: (_) => _ExpenseFormSheet(expense: expense),
    );
    if (saved == true && mounted) {
      await ref.read(expensesProvider.notifier).load();
      await ref.read(approvalsProvider.notifier).load();
    }
  }

  Future<void> _openDetail(Expense expense) async {
    final result = await showCbBoundedSheet<Object>(
      context: context,
      builder: (_) => _ExpenseDetailSheet(expense: expense),
    );
    if (!mounted) return;
    if (result == 'edit') {
      await _openForm(expense: expense);
      return;
    }
    if (result == true) {
      await ref.read(expensesProvider.notifier).load();
      await ref.read(approvalsProvider.notifier).load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(expensesProvider);
    final session = ref.watch(authControllerProvider).session;
    final canCreate = session?.permissions.canCreateExpenses ?? false;
    final canView = session?.permissions.canViewExpenses ?? false;
    final canClaim = (session?.permissions.canClaimExpenses ?? false) &&
        (session?.features.isExpenseClaimsEnabled ?? true);

    if (!canView && !canClaim) {
      return const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'You do not have permission to view expenses.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Expenses'),
        actions: [
          if (canClaim)
            TextButton(
              key: const Key('expenses_claim'),
              onPressed: _openClaim,
              child: const Text('Claim'),
            ),
          IconButton(
            key: const Key('expenses_decisions'),
            tooltip: 'Decisions',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ExpenseDecisionsPage(),
              ),
            ),
            icon: const Icon(Icons.history),
          ),
          IconButton(
            key: const Key('expenses_refresh'),
            onPressed: () => ref.read(expensesProvider.notifier).load(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: canCreate
          ? FloatingActionButton(
              key: const Key('expenses_add'),
              onPressed: () => _openForm(),
              child: const Icon(Icons.add),
            )
          : null,
      body: Column(
        children: [
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final entry in [
                  const MapEntry('', 'All'),
                  const MapEntry('pending', 'Pending'),
                  const MapEntry('pending_admin', 'Pending admin'),
                  const MapEntry('approved', 'Approved'),
                  const MapEntry('rejected', 'Rejected'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: CbFilterChip(
                      label: entry.value,
                      selected: state.filters.status == entry.key,
                      onTap: () => ref.read(expensesProvider.notifier).load(
                            filters: state.filters.copyWith(status: entry.key),
                          ),
                    ),
                  ),
              ],
            ),
          ),
          if (state.error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              child: Text(
                state.error!,
                style: const TextStyle(color: AppColors.destructive),
              ),
            ),
          Expanded(
            child: state.loading && state.items.isEmpty
                ? const LoadingState(label: 'Loading expenses…')
                : RefreshIndicator(
                    onRefresh: () => ref.read(expensesProvider.notifier).load(),
                    child: state.items.isEmpty
                        ? ListView(
                            children: const [
                              SizedBox(height: 80),
                              Center(child: Text('No expenses yet.')),
                            ],
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
                            itemCount: state.items.length,
                            itemBuilder: (context, index) {
                              final expense = state.items[index];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: CbSurfaceCard(
                                  key: Key('expense_row_${expense.id}'),
                                  onTap: () => _openDetail(expense),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              expense.description,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleSmall,
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              [
                                                expense.statusLabel,
                                                if (expense.categoryName !=
                                                        null &&
                                                    expense.categoryName!
                                                        .isNotEmpty)
                                                  expense.categoryName!,
                                                if (expense.expenseDate
                                                    .isNotEmpty)
                                                  expense.expenseDate,
                                                if (expense.isClaim) 'Claim',
                                                if (expense.needsRedo)
                                                  'Needs redo',
                                              ].join(' · '),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    color: AppColors
                                                        .mutedForeground,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Text(
                                        formatKes(expense.amount),
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleSmall,
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _ExpenseDetailSheet extends ConsumerStatefulWidget {
  const _ExpenseDetailSheet({required this.expense});
  final Expense expense;

  @override
  ConsumerState<_ExpenseDetailSheet> createState() =>
      _ExpenseDetailSheetState();
}

class _ExpenseDetailSheetState extends ConsumerState<_ExpenseDetailSheet> {
  late bool _needsRedo = widget.expense.needsRedo;

  /// Asks why this expense is being returned.
  ///
  /// [title] is the dialog heading, at most 80 characters. The reason must
  /// be 1–300 characters. Cancel returns null. Does not save the expense.
  Future<String?> _askReturnReason(String title) async {
    final controller = TextEditingController();
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: double.maxFinite,
              child: notesField(
                key: const Key('expense_return_reason'),
                controller: controller,
                label: 'Why are you returning it?',
                hint: 'For example, the receipt is missing',
                maxLength: 300,
                minLines: 4,
                maxLines: 8,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                key: const Key('expense_return_confirm'),
                onPressed: () {
                  final text = controller.text.trim();
                  if (text.isEmpty || text.length > 300) return;
                  Navigator.pop(context, true);
                },
                child: const Text('Return'),
              ),
            ],
          );
        },
      );
      if (ok != true) return null;
      final text = controller.text.trim();
      if (text.isEmpty || text.length > 300) return null;
      return text;
    } finally {
      controller.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final expense = widget.expense;
    final state = ref.watch(expensesProvider);
    final session = ref.watch(authControllerProvider).session;
    final canApprove = sessionCanApproveExpenses(session);
    final canDelete = session?.permissions.canDeleteExpenses ?? false;
    final perms = session?.permissions;
    final canEdit = expense.canUserEdit(
      makerCheckerEnabled: state.makerCheckerEnabled,
      canUpdate: perms?.canUpdateExpenses ?? false,
      canCreate: perms?.canCreateExpenses ?? false,
      canClaim: perms?.canClaimExpenses ?? false,
      currentUserId: session?.user.id,
    );

    Future<void> act(Future<String?> Function() run) async {
      final err = await run();
      if (!mounted) return;
      if (err != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
        return;
      }
      Navigator.of(context).pop(true);
    }

    return Material(
      color: AppColors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  expense.description,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  '${expense.expenseNumber} · ${expense.statusLabel} · ${formatKes(expense.amount, dropTrailingZeros: true)}',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _fact('Category', expense.categoryName ?? '—'),
                _fact('Date', expense.expenseDate.isEmpty ? '—' : expense.expenseDate),
                _fact('Payment', expense.paymentLabel),
                if (expense.vendor.isNotEmpty) _fact('Vendor', expense.vendor),
                if (expense.receiptNumber.isNotEmpty)
                  _fact('Receipt', expense.receiptNumber),
                if (expense.notes.trim().isNotEmpty)
                  _NotesFact(
                    notes: expense.notes.trim(),
                    onOpen: () => _showNotes(context, expense.notes.trim()),
                  ),
                if (expense.hasImage &&
                    (expense.imageUrl ?? '').trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Expense image',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(
                      expense.imageUrl!,
                      height: 180,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text('Could not load expense image'),
                      ),
                    ),
                  ),
                ],
                if (expense.createdByName != null)
                  _fact('Requested by', expense.createdByName!),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (expense.isPending &&
                      expense.isClaim &&
                      (session?.permissions.canDecideExpenseClaims ?? false) &&
                      (session?.features.isExpenseClaimsEnabled ?? true) &&
                      expense.createdById != session?.user.id) ...[
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            key: Key('claim_approve_${expense.id}'),
                            onPressed: state.saving
                                ? null
                                : () => act(
                                      () => ref
                                          .read(expensesProvider.notifier)
                                          .decideClaim(expense.id, 'approved'),
                                    ),
                            child: const Text('Approve'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            key: Key('claim_return_${expense.id}'),
                            onPressed: state.saving
                                ? null
                                : () async {
                                    final reason = await _askReturnReason(
                                      'Return this claim',
                                    );
                                    if (reason == null) return;
                                    await act(
                                      () => ref
                                          .read(expensesProvider.notifier)
                                          .decideClaim(
                                            expense.id,
                                            'rejected',
                                            reason: reason,
                                          ),
                                    );
                                  },
                            child: const Text('Return'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (canApprove &&
                      ((expense.isPending && !expense.isClaim) ||
                          expense.isPendingAdmin)) ...[
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            key: Key('expense_approve_${expense.id}'),
                            onPressed: state.saving
                                ? null
                                : () => act(
                                      () => ref
                                          .read(expensesProvider.notifier)
                                          .approve(expense.id),
                                    ),
                            child: const Text('Approve'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            key: Key('expense_return_${expense.id}'),
                            onPressed: state.saving
                                ? null
                                : () async {
                                    final reason = await _askReturnReason(
                                      'Return this expense',
                                    );
                                    if (reason == null) return;
                                    await act(
                                      () => ref
                                          .read(expensesProvider.notifier)
                                          .reject(expense.id, reason),
                                    );
                                  },
                            child: const Text('Return'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (canApprove) ...[
                    OutlinedButton(
                      key: Key('expense_redo_${expense.id}'),
                      onPressed: state.saving
                          ? null
                          : () => act(() async {
                                final next = !_needsRedo;
                                final err = await ref
                                    .read(expensesProvider.notifier)
                                    .setRedo(expense.id, next);
                                if (err == null && mounted) {
                                  setState(() => _needsRedo = next);
                                }
                                return err;
                              }),
                      child: Text(
                        _needsRedo
                            ? 'Does not need to be redone'
                            : 'Needs to be redone',
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (expense.isRejected && canEdit) ...[
                    FilledButton(
                      key: Key('expense_resubmit_${expense.id}'),
                      onPressed: state.saving
                          ? null
                          : () => act(
                                () => ref
                                    .read(expensesProvider.notifier)
                                    .resubmit(expense.id),
                              ),
                      child: const Text('Send back for approval'),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (canEdit)
                    OutlinedButton(
                      key: Key('expense_edit_${expense.id}'),
                      onPressed: () => Navigator.of(context).pop('edit'),
                      child: const Text('Edit'),
                    ),
                  if (canDelete && !expense.isVoided) ...[
                    const SizedBox(height: 8),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.destructive,
                      ),
                      onPressed: state.saving
                          ? null
                          : () async {
                              final reason = expense.isPosted
                                  ? await _askVoidReason(context)
                                  : '';
                              if (expense.isPosted &&
                                  (reason == null || reason.trim().isEmpty)) {
                                return;
                              }
                              await act(
                                () => ref
                                    .read(expensesProvider.notifier)
                                    .deleteOrVoid(
                                      expense,
                                      reason: reason ?? '',
                                    ),
                              );
                            },
                      child: Text(expense.isPosted ? 'Void' : 'Delete'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _fact(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(color: AppColors.mutedForeground),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showNotes(BuildContext context, String notes) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Notes',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(ctx).height * 0.5,
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      notes,
                      style: Theme.of(ctx).textTheme.bodyLarge?.copyWith(
                            height: 1.4,
                          ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<String?> _askVoidReason(BuildContext context) async {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Void expense'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Reason',
            border: OutlineInputBorder(),
          ),
          maxLines: 2,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Void'),
          ),
        ],
      ),
    );
  }
}

class _NotesFact extends StatelessWidget {
  const _NotesFact({required this.notes, required this.onOpen});

  final String notes;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Material(
        color: AppColors.soft,
        borderRadius: BorderRadius.circular(AppColors.radiusSm),
        child: InkWell(
          key: const Key('expense_view_notes'),
          onTap: onOpen,
          borderRadius: BorderRadius.circular(AppColors.radiusSm),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                const Icon(
                  Icons.notes_outlined,
                  color: AppColors.accent,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Notes',
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: AppColors.accent,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        notes,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Tap to view full notes',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: AppColors.mutedForeground,
                            ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right,
                  color: AppColors.mutedForeground,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ExpenseFormSheet extends ConsumerStatefulWidget {
  const _ExpenseFormSheet({this.expense});
  final Expense? expense;

  @override
  ConsumerState<_ExpenseFormSheet> createState() => _ExpenseFormSheetState();
}

class _ExpenseFormSheetState extends ConsumerState<_ExpenseFormSheet> {
  late final TextEditingController _amount;
  late final TextEditingController _description;
  late final TextEditingController _vendor;
  late final TextEditingController _receipt;
  late final TextEditingController _notes;
  late final TextEditingController _reason;
  late final TextEditingController _newCategory;
  int? _categoryId;
  String _paymentMethod = 'cash';
  String _expenseDate = _todayIso();
  bool _showNewCategory = false;
  String? _error;
  Uint8List? _imageBytes;
  String? _imageName;
  String _imageContentType = 'image/jpeg';

  @override
  void initState() {
    super.initState();
    final e = widget.expense;
    _amount = TextEditingController(
      text: e == null ? '' : (e.amount == e.amount.roundToDouble()
          ? e.amount.toStringAsFixed(0)
          : e.amount.toStringAsFixed(2)),
    );
    _description = TextEditingController(text: e?.description ?? '');
    _vendor = TextEditingController(text: e?.vendor ?? '');
    _receipt = TextEditingController(text: e?.receiptNumber ?? '');
    _notes = TextEditingController(text: e?.notes ?? '');
    _reason = TextEditingController();
    _newCategory = TextEditingController();
    _categoryId = e?.categoryId;
    _paymentMethod = e?.paymentMethod ?? 'cash';
    _expenseDate = (e?.expenseDate.isNotEmpty == true)
        ? e!.expenseDate
        : _todayIso();
  }

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    _vendor.dispose();
    _receipt.dispose();
    _notes.dispose();
    _reason.dispose();
    _newCategory.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final initial = DateTime.tryParse(_expenseDate) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      initialEntryMode: DatePickerEntryMode.calendar,
    );
    if (picked == null) return;
    setState(() {
      _expenseDate =
          '${picked.year.toString().padLeft(4, '0')}-'
          '${picked.month.toString().padLeft(2, '0')}-'
          '${picked.day.toString().padLeft(2, '0')}';
    });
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

  Future<void> _submit() async {
    final amount = double.tryParse(_amount.text.trim()) ?? 0;
    final draft = Expense(
      id: widget.expense?.id ?? 0,
      expenseNumber: widget.expense?.expenseNumber ?? '',
      amount: amount,
      description: _description.text,
      status: widget.expense?.status ?? 'pending',
      categoryId: _categoryId,
      paymentMethod: _paymentMethod,
      vendor: _vendor.text,
      receiptNumber: _receipt.text,
      expenseDate: _expenseDate,
      notes: _notes.text,
    );
    final err = await ref.read(expensesProvider.notifier).save(
          draft: draft,
          existingId: widget.expense?.id,
          proposalReason: _reason.text,
          imageBytes: _imageBytes,
          imageFileName: _imageName ?? 'expense.jpg',
          imageContentType: _imageContentType,
        );
    if (!mounted) return;
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(expensesProvider);
    final categories = state.categories.where((c) => c.isActive).toList();

    return Material(
      color: AppColors.surface,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.expense == null ? 'Record expense' : 'Edit expense',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context, false),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: AppColors.destructive),
                    ),
                  ),
                notesField(
                  key: const Key('expense_description'),
                  controller: _description,
                  label: 'Description',
                  hint: 'What was this expense for?',
                  helperText: 'Write the full details — room to type',
                  maxLength: 500,
                  minLines: 5,
                  maxLines: 10,
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('expense_amount'),
                  controller: _amount,
                  textInputAction: TextInputAction.next,
                  scrollPadding: const EdgeInsets.only(bottom: 120),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  style: const TextStyle(
                    fontSize: 16,
                    height: 1.45,
                    color: AppColors.foreground,
                  ),
                  decoration: tallTypingDecoration(
                    label: 'Amount (KES)',
                    hint: 'e.g. 2500',
                  ),
                ),
                const SizedBox(height: 12),
                InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Category',
                    border: OutlineInputBorder(),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      key: const Key('expense_category'),
                      isExpanded: true,
                      menuMaxHeight: 280,
                      value: categories.any((c) => c.id == _categoryId)
                          ? _categoryId
                          : null,
                      hint: const Text('Choose category'),
                      items: [
                        for (final cat in categories)
                          DropdownMenuItem(
                            value: cat.id,
                            child: Text(cat.name),
                          ),
                      ],
                      onChanged: (id) {
                        FocusScope.of(context).unfocus();
                        setState(() => _categoryId = id);
                      },
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () =>
                        setState(() => _showNewCategory = !_showNewCategory),
                    child: Text(
                      _showNewCategory ? 'Hide new category' : 'Add category',
                    ),
                  ),
                ),
                if (_showNewCategory) ...[
                  TextField(
                    controller: _newCategory,
                    textInputAction: TextInputAction.done,
                    scrollPadding: const EdgeInsets.only(bottom: 120),
                    decoration: const InputDecoration(
                      labelText: 'New category name',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: state.saving
                          ? null
                          : () async {
                              final err = await ref
                                  .read(expensesProvider.notifier)
                                  .createCategory(_newCategory.text);
                              if (!mounted) return;
                              if (err != null) {
                                setState(() => _error = err);
                                return;
                              }
                              final needle =
                                  _newCategory.text.trim().toLowerCase();
                              ExpenseCategory? created;
                              for (final c
                                  in ref.read(expensesProvider).categories) {
                                if (c.name.toLowerCase() == needle) {
                                  created = c;
                                  break;
                                }
                              }
                              setState(() {
                                _showNewCategory = false;
                                _categoryId = created?.id ?? _categoryId;
                                _newCategory.clear();
                              });
                            },
                      child: const Text('Save category'),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Payment method',
                    border: OutlineInputBorder(),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: _paymentMethod,
                      items: [
                        for (final entry in kExpensePaymentMethods.entries)
                          DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.value),
                          ),
                      ],
                      menuMaxHeight: 280,
                      onChanged: (v) {
                        if (v == null) return;
                        FocusScope.of(context).unfocus();
                        setState(() => _paymentMethod = v);
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Expense date'),
                  subtitle: Text(_expenseDate),
                  trailing: const Icon(Icons.calendar_today_outlined),
                  onTap: () {
                    FocusScope.of(context).unfocus();
                    _pickDate();
                  },
                ),
                TextField(
                  controller: _vendor,
                  textInputAction: TextInputAction.next,
                  scrollPadding: const EdgeInsets.only(bottom: 120),
                  decoration: const InputDecoration(
                    labelText: 'Vendor (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _receipt,
                  textInputAction: TextInputAction.next,
                  scrollPadding: const EdgeInsets.only(bottom: 120),
                  decoration: const InputDecoration(
                    labelText: 'Receipt number (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Expense image (optional)'),
                  subtitle: Text(
                    _imageBytes != null
                        ? (_imageName ?? 'Image selected')
                        : (widget.expense?.hasImage == true
                            ? 'Existing image kept — tap to replace'
                            : 'Add a photo of the receipt or proof'),
                  ),
                  trailing: Icon(
                    _imageBytes != null || widget.expense?.hasImage == true
                        ? Icons.image_outlined
                        : Icons.add_photo_alternate_outlined,
                  ),
                  onTap: () {
                    FocusScope.of(context).unfocus();
                    _pickImage();
                  },
                ),
                if (_imageBytes != null) ...[
                  const SizedBox(height: 8),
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
                      }),
                      child: const Text('Remove selected image'),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                notesField(
                  controller: _notes,
                  label: 'Notes (optional)',
                ),
                if (state.makerCheckerEnabled) ...[
                  const SizedBox(height: 12),
                  notesField(
                    key: const Key('expense_proposal_reason'),
                    controller: _reason,
                    label: 'Reason for this entry',
                    helperText:
                        'Submitted for approval — accounts update after an admin approves.',
                    maxLength: 500,
                    minLines: 4,
                    maxLines: 8,
                  ),
                ],
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton(
                key: const Key('expense_save'),
                onPressed: state.saving ? null : _submit,
                child: Text(
                  state.makerCheckerEnabled
                      ? 'Submit for approval'
                      : (widget.expense == null ? 'Save expense' : 'Save changes'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Sheet where a staff member claims money they spent.
///
/// Amount is typed as text (0.01–99999999.99). Description is 1–500
/// characters in a tall multi-line box. The day defaults to today on the
/// server. Sending does not approve the claim.
class _ClaimSheet extends ConsumerStatefulWidget {
  const _ClaimSheet();

  @override
  ConsumerState<_ClaimSheet> createState() => _ClaimSheetState();
}

class _ClaimSheetState extends ConsumerState<_ClaimSheet> {
  final _amount = TextEditingController();
  final _description = TextEditingController();
  String? _localError;

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    super.dispose();
  }

  String? _validateBeforeSend() {
    final amount = _amount.text.trim();
    final description = _description.text.trim();
    if (amount.isEmpty) {
      return 'Enter the amount you spent.';
    }
    final parsed = double.tryParse(amount.replaceAll(',', ''));
    if (parsed == null || parsed < 0.01) {
      return 'Enter a valid amount (at least 0.01).';
    }
    if (description.isEmpty) {
      return 'Say what this was for.';
    }
    if (description.length > 500) {
      return 'Keep the description to 500 characters or less.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final saving = ref.watch(expensesProvider).saving;
    return Material(
      color: AppColors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Claim money you spent',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                const Text(
                  'It appears in Expenses. A manager accepts first; an admin '
                  'approves before it counts.',
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                if (_localError != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _localError!,
                      style: const TextStyle(color: AppColors.destructive),
                    ),
                  ),
                TextField(
                  key: const Key('expense_claim_amount'),
                  controller: _amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  textInputAction: TextInputAction.next,
                  style: const TextStyle(
                    fontSize: 16,
                    height: 1.45,
                    color: AppColors.foreground,
                  ),
                  decoration: tallTypingDecoration(
                    label: 'Amount (KES)',
                    hint: 'e.g. 500',
                  ),
                ),
                const SizedBox(height: 16),
                notesField(
                  key: const Key('expense_claim_description'),
                  controller: _description,
                  label: 'What was this for?',
                  hint: 'Trip, snack, fare — write the full story',
                  helperText: 'Up to 500 characters',
                  maxLength: 500,
                  minLines: 6,
                  maxLines: 12,
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton(
                key: const Key('expense_claim_send'),
                onPressed: saving
                    ? null
                    : () async {
                        final local = _validateBeforeSend();
                        if (local != null) {
                          setState(() => _localError = local);
                          return;
                        }
                        setState(() => _localError = null);
                        final err =
                            await ref.read(expensesProvider.notifier).claim(
                                  amount: _amount.text,
                                  description: _description.text,
                                );
                        if (!context.mounted) return;
                        if (err != null) {
                          setState(() => _localError = err);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(err)),
                          );
                          return;
                        }
                        Navigator.of(context).pop(true);
                      },
                child: const Text('Send claim'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
