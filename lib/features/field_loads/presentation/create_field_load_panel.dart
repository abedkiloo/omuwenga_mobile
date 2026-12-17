import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../design_system/buttons/cb_primary_button.dart';
import '../../../design_system/chrome/cb_commit_confirm.dart';
import '../../auth/application/auth_controller.dart';
import '../../pos/application/pos_controllers.dart';
import '../../pos/domain/cart.dart';
import '../../pos/presentation/variant_picker_sheet.dart';
import '../application/field_loads_controller.dart';
import '../domain/field_load.dart';
import '../domain/field_load_confirm.dart';

/// Draft line while writing or revising a field load.
class _DraftLine {
  _DraftLine({
    required this.productId,
    this.variantId,
    required this.name,
    required this.quantity,
    required this.stock,
  });

  final int productId;
  final int? variantId;
  final String name;
  int quantity;
  final int stock;

  /// Matches web `draftLineKey`: product only, or product-variant.
  String get key =>
      variantId == null ? '$productId' : '$productId-$variantId';
}

/// Create a new field load, or revise one the manager sent back.
///
/// Field Sales write for themselves and wait for approval. Managers who can
/// approve open the load immediately. Shop stock does not leave until then
/// for a sales-only writer. Variant products open the same picker as POS.
class CreateFieldLoadPanel extends ConsumerStatefulWidget {
  const CreateFieldLoadPanel({
    super.key,
    this.revise,
    required this.onDone,
    required this.onCancel,
  });

  /// When set, posts `revise-issue` instead of create.
  final FieldLoad? revise;

  final VoidCallback onDone;
  final VoidCallback onCancel;

  @override
  ConsumerState<CreateFieldLoadPanel> createState() =>
      _CreateFieldLoadPanelState();
}

class _CreateFieldLoadPanelState extends ConsumerState<CreateFieldLoadPanel> {
  final _search = TextEditingController();
  final _qtyControllers = <String, TextEditingController>{};
  final _lines = <_DraftLine>[];
  List<CatalogProduct> _hits = const [];
  bool _searching = false;
  bool _busy = false;
  String? _error;
  int? _agentId;
  bool _chooseEmployee = false;
  List<Map<String, dynamic>> _agents = const [];

  @override
  void initState() {
    super.initState();
    final revise = widget.revise;
    if (revise != null) {
      for (final line in revise.lines) {
        final qty = line.taken.clamp(1, 100000);
        final draft = _DraftLine(
          productId: line.productId,
          variantId: line.variantId,
          name: line.productName,
          quantity: qty,
          stock: 100000,
        );
        _lines.add(draft);
        _qtyControllers[draft.key] = TextEditingController(text: '$qty');
      }
    }
    Future.microtask(_loadAgents);
  }

  @override
  void dispose() {
    _search.dispose();
    for (final controller in _qtyControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadAgents() async {
    final selfId = ref.read(authControllerProvider).session?.user.id;
    final api = ref.read(fieldLoadsApiProvider);
    final result = await api.agents();
    if (!mounted) return;
    result.when(
      success: (data) {
        final rows = <Map<String, dynamic>>[];
        final raw = data['results'];
        if (raw is List) {
          for (final item in raw) {
            if (item is Map) {
              rows.add(Map<String, dynamic>.from(item));
            }
          }
        }
        setState(() {
          _chooseEmployee = data['choose_employee'] == true;
          _agents = rows;
          if (!_chooseEmployee && rows.isNotEmpty) {
            _agentId = int.tryParse('${rows.first['id']}') ?? selfId;
          } else {
            _agentId = selfId;
          }
        });
      },
      failure: (error, _) {
        setState(() {
          _error = '$error';
          _agentId = selfId;
        });
      },
    );
  }

  Future<void> _runSearch(String query) async {
    final q = query.trim();
    if (q.isEmpty) {
      setState(() {
        _hits = const [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    final result = await ref.read(posApiProvider).searchProducts(q, limit: 20);
    if (!mounted) return;
    result.when(
      success: (rows) => setState(() {
        _hits = rows.take(20).toList();
        _searching = false;
      }),
      failure: (error, _) => setState(() {
        _hits = const [];
        _searching = false;
        _error = '$error';
      }),
    );
  }

  Future<void> _addProduct(CatalogProduct product) async {
    if (product.hasVariants) {
      final pick = await showVariantPickerSheet(
        context: context,
        product: product,
        loadVariants: () async {
          final result =
              await ref.read(posApiProvider).fetchVariants(product.id);
          return result.when(
            success: (list) => list,
            failure: (e, _) => throw e,
          );
        },
      );
      if (!mounted || pick == null) return;
      final stock = (pick.variant.stockQuantity ?? 0).floor().clamp(0, 100000);
      final variantLabel = pick.variant.displayLabel;
      if (product.trackStock && stock < 1) {
        setState(
          () => _error =
              '${variantLabel.isEmpty ? product.name : variantLabel} does not have enough stock in the shop.',
        );
        return;
      }
      final label = variantLabel.trim().isEmpty
          ? product.name
          : '${product.name} · $variantLabel';
      _upsertLine(
        productId: product.id,
        variantId: pick.variant.id,
        name: label,
        stock: stock > 0 ? stock : 100000,
        addQty: pick.quantity.round().clamp(1, stock > 0 ? stock : 100000),
      );
      return;
    }

    final stock = (product.stockQuantity ?? 0).floor().clamp(0, 100000);
    if (stock < 1 && product.trackStock) {
      setState(
        () => _error =
            '${product.name} does not have enough stock in the shop.',
      );
      return;
    }
    _upsertLine(
      productId: product.id,
      variantId: null,
      name: product.name,
      stock: stock > 0 ? stock : 100000,
      addQty: 1,
    );
  }

  void _upsertLine({
    required int productId,
    required int? variantId,
    required String name,
    required int stock,
    required int addQty,
  }) {
    setState(() {
      _error = null;
      final key =
          variantId == null ? '$productId' : '$productId-$variantId';
      final existing = _lines.where((l) => l.key == key).toList();
      if (existing.isEmpty) {
        if (_lines.length >= 40) {
          _error = 'A load needs between 1 and 40 products.';
          return;
        }
        final qty = addQty.clamp(1, stock);
        _lines.add(
          _DraftLine(
            productId: productId,
            variantId: variantId,
            name: name,
            quantity: qty,
            stock: stock,
          ),
        );
        _qtyControllers[key] = TextEditingController(text: '$qty');
      } else {
        final line = existing.first;
        line.quantity = (line.quantity + addQty).clamp(1, line.stock);
        _qtyControllers[line.key]?.text = '${line.quantity}';
      }
      _hits = const [];
      _search.clear();
    });
  }

  void _removeLine(String key) {
    setState(() {
      _lines.removeWhere((row) => row.key == key);
      _qtyControllers.remove(key)?.dispose();
    });
  }

  Future<void> _submit() async {
    final agentId = _agentId;
    if (agentId == null || _lines.isEmpty) return;
    final ok = await showCommitConfirm(
      context: context,
      title: 'Save this field load?',
      description: confirmSaveFieldLoadMessage(_lines.length),
      confirmLabel: widget.revise == null ? 'Save field load' : 'Send again',
      confirmKey: const Key('field_load_confirm_save'),
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final payload = [
      for (final line in _lines)
        {
          'product_id': line.productId,
          if (line.variantId != null) 'variant_id': line.variantId,
          'quantity': line.quantity.clamp(1, 100000),
        },
    ];
    final notifier = ref.read(fieldLoadsProvider.notifier);
    final revise = widget.revise;
    final error = revise == null
        ? await notifier.createLoad(agentId: agentId, lines: payload)
        : await notifier.reviseIssue(loadId: revise.id, lines: payload);
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _chooseEmployee
              ? 'Load issued. Those quantities have left the shop.'
              : 'Load sent to the manager. Shop stock has not moved yet.',
        ),
      ),
    );
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final revise = widget.revise;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          revise == null ? 'Create field load' : 'Correct and send again',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 4),
        Text(
          revise == null
              ? (_chooseEmployee
                  ? 'Shop stock leaves as soon as you issue this load.'
                  : 'A manager confirms these quantities. Shop stock leaves only after that approval.')
              : (revise.reviewNote.isEmpty
                  ? 'Change the products and quantities, then send for approval again.'
                  : revise.reviewNote),
          style: theme.textTheme.bodyMedium,
        ),
        if (_chooseEmployee && revise == null) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            value: _agentId,
            decoration: const InputDecoration(
              labelText: 'Person carrying this load',
            ),
            items: [
              for (final row in _agents)
                DropdownMenuItem(
                  value: int.tryParse('${row['id']}'),
                  child: Text('${row['name'] ?? ''}'),
                ),
            ],
            onChanged: _busy
                ? null
                : (id) {
                    if (id == null) return;
                    setState(() => _agentId = id);
                  },
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _search,
          enabled: !_busy,
          decoration: InputDecoration(
            labelText: 'Find product',
            suffixIcon: IconButton(
              icon: const Icon(Icons.search),
              onPressed: _busy ? null : () => _runSearch(_search.text),
            ),
          ),
          textInputAction: TextInputAction.search,
          onSubmitted: _busy ? null : _runSearch,
        ),
        if (_searching)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(),
          ),
        for (final product in _hits) ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(product.name),
            subtitle: Text(
              product.hasVariants
                  ? 'Has sizes/colours — tap to choose'
                  : 'Available: ${(product.stockQuantity ?? 0).floor()}',
            ),
            trailing: const Icon(Icons.add_circle_outline),
            onTap: _busy ? null : () => _addProduct(product),
          ),
        ],
        const SizedBox(height: 8),
        Text('Products on this load', style: theme.textTheme.titleMedium),
        if (_lines.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('No products on this draft yet.'),
          ),
        for (final line in _lines) ...[
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          line.name,
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove',
                        onPressed:
                            _busy ? null : () => _removeLine(line.key),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                  TextField(
                    controller: _qtyControllers[line.key],
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Quantity to take',
                    ),
                    onChanged: (raw) {
                      final next = int.tryParse(raw) ?? 1;
                      setState(
                        () => line.quantity = next.clamp(1, line.stock),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
        ],
        const SizedBox(height: 16),
        CbPrimaryButton(
          label: _busy
              ? 'Sending…'
              : (_chooseEmployee && revise == null
                  ? 'Issue load'
                  : 'Submit for approval'),
          onPressed:
              _busy || _lines.isEmpty || _agentId == null ? null : _submit,
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: _busy ? null : widget.onCancel,
          child: const Text('Cancel'),
        ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.soft.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            _chooseEmployee && revise == null
                ? 'Shop stock leaves as soon as you issue this load. No second approval.'
                : 'A manager confirms these quantities. Shop stock leaves only after that approval.',
            style: theme.textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}
