import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../design_system/chrome/cb_commit_confirm.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/persona.dart';
import '../../pos/application/pos_controllers.dart';
import '../../pos/domain/cart.dart';
import '../../pos/domain/product_variant.dart';
import '../data/stock_purchase_api.dart';
import '../domain/delivery_payload.dart';

final stockPurchaseApiProvider = Provider<StockPurchaseApi>((ref) {
  return StockPurchaseApi(ref.watch(apiClientProvider));
});

/// Record a delivery: new price until the person chooses the current price.
class RecordDeliveryPage extends ConsumerStatefulWidget {
  const RecordDeliveryPage({super.key});

  @override
  ConsumerState<RecordDeliveryPage> createState() => _RecordDeliveryPageState();
}

class _RecordDeliveryPageState extends ConsumerState<RecordDeliveryPage> {
  final _search = TextEditingController();
  final _qty = TextEditingController(text: '1');
  final _sell = TextEditingController();
  final _mrp = TextEditingController();
  List<CatalogProduct> _results = const [];
  CatalogProduct? _product;
  List<ProductVariant> _variants = const [];
  ProductVariant? _variant;
  bool _newPrice = true;
  bool _saving = false;
  List<DeliveryLayer> _layers = const [];
  List<ReturnedPurchase> _returned = const [];
  int? _rejectedId;
  String _returnedReason = '';
  final _costs = <int, TextEditingController>{};
  final _prices = <int, TextEditingController>{};

  bool get _priceMissing => _newPrice && _sell.text.trim().isEmpty;

  @override
  void initState() {
    super.initState();
    _loadReturned();
  }

  @override
  void dispose() {
    _search.dispose();
    _qty.dispose();
    _sell.dispose();
    _mrp.dispose();
    for (final c in _costs.values) {
      c.dispose();
    }
    for (final c in _prices.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadReturned() async {
    final result = await ref.read(stockPurchaseApiProvider).returnedPurchases();
    if (!mounted) return;
    result.when(
      success: (rows) => setState(() => _returned = rows),
      failure: (_, _) {},
    );
  }

  Future<void> _correct(ReturnedPurchase row) async {
    await _choose(
      CatalogProduct(
        id: row.productId,
        name: row.name,
        price: 0,
        hasVariants: row.variantId != null,
      ),
    );
    if (!mounted) return;
    setState(() {
      _rejectedId = row.id;
      _returnedReason = row.reason;
      _qty.text = '${row.quantity}';
      _newPrice = row.newPrice;
      _sell.text = row.sellingPrice;
      _mrp.text = row.mrp;
    });
    if (row.variantId == null) return;
    final match = _variants.where((item) => item.id == row.variantId);
    if (match.isEmpty) return;
    setState(() => _variant = match.first);
    await _loadLayers(row.variantId);
  }

  Future<void> _searchProducts() async {
    final result = await ref.read(posApiProvider).searchProducts(_search.text);
    if (!mounted) return;
    result.when(
      success: (rows) => setState(() => _results = rows),
      failure: (e, _) => _toast(e.toString()),
    );
  }

  Future<void> _choose(CatalogProduct product) async {
    setState(() {
      _product = product;
      _variant = null;
      _variants = const [];
      _layers = const [];
      _results = const [];
      _newPrice = true;
      _sell.clear();
      _mrp.clear();
    });
    if (product.hasVariants) {
      final found = await ref.read(posApiProvider).fetchVariants(product.id);
      if (!mounted) return;
      found.when(
        success: (rows) => setState(() => _variants = rows),
        failure: (e, _) => _toast(e.toString()),
      );
      return;
    }
    await _loadLayers();
  }

  Future<void> _loadLayers([int? variantId]) async {
    final product = _product;
    if (product == null) return;
    if (product.hasVariants && variantId == null) {
      setState(() => _layers = const []);
      return;
    }
    final layers = await ref.read(stockPurchaseApiProvider).pendingPrices(
          product.id,
          variantId: variantId,
        );
    if (!mounted) return;
    layers.when(
      success: (rows) => setState(() => _layers = rows),
      failure: (_, _) => setState(() => _layers = const []),
    );
  }

  Future<void> _save() async {
    final product = _product;
    final qty = int.tryParse(_qty.text.trim()) ?? 0;
    if (product == null || qty < 1) {
      _toast('Choose a product and a quantity of at least 1.');
      return;
    }
    if (product.hasVariants && _variant == null) {
      _toast('Choose a size and colour.');
      return;
    }
    final selling = _sell.text.trim();
    final mrp = _mrp.text.trim();
    final onHand = _variant == null
        ? null
        : (_variant!.stockQuantity ?? 0).toInt();
    final confirmed = await showCommitConfirm(
      context: context,
      title: 'Save this delivery?',
      description: deliveryConfirmDescription(variantStock: onHand),
      confirmLabel: 'Save',
      rows: [
        CommitSummaryRow(label: 'Product', value: product.name, emphasis: true),
        if (_variant != null)
          CommitSummaryRow(label: 'Size and colour', value: _variant!.displayLabel),
        if (onHand != null)
          CommitSummaryRow(label: 'On the shelf now', value: '$onHand'),
        CommitSummaryRow(label: 'Quantity', value: '$qty', emphasis: true),
        CommitSummaryRow(
          label: 'Price choice',
          value: _newPrice ? 'New price' : 'Old price',
        ),
        CommitSummaryRow(
          label: 'Selling price',
          value: !_newPrice
              ? 'Current price'
              : (selling.isEmpty
                  ? CatalogProduct.newSalePriceUnsetLabel
                  : selling),
        ),
        if (_newPrice && mrp.isNotEmpty) CommitSummaryRow(label: 'MRP', value: mrp),
      ],
    );
    if (!confirmed || !mounted) return;
    setState(() => _saving = true);
    final result = await ref.read(stockPurchaseApiProvider).record(
          deliveryWriteBody(
            productId: product.id,
            quantity: qty,
            newPrice: _newPrice,
            sellingPrice: _sell.text,
            mrp: _mrp.text,
            variantId: _variant?.id,
            rejectedChangeId: _rejectedId,
          ),
        );
    if (!mounted) return;
    setState(() => _saving = false);
    result.when(
      success: (_) {
        setState(() {
          _rejectedId = null;
          _returnedReason = '';
        });
        _loadReturned();
        _toast(
          _priceMissing
              ? CatalogProduct.newSalePriceUnsetLabel
              : 'Delivery recorded.',
        );
        _loadLayers(_variant?.id);
      },
      failure: (e, _) => _toast(e.toString()),
    );
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(authControllerProvider).session;
    final maySeeCost = session != null &&
        sessionMaySeeCost(
          profile: session.profile,
          permissions: session.permissions,
          isSuperuser: session.user.isSuperuser,
        );
    final maySetCost = session != null &&
        sessionCanSetCost(
          profile: session.profile,
          isSuperuser: session.user.isSuperuser,
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Record delivery')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_returnedReason.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('Sent back for correction. $_returnedReason'),
            ),
          if (_rejectedId == null && _returned.isNotEmpty) ...[
            const Text('Purchases sent back'),
            for (final row in _returned)
              ListTile(
                key: Key('returned_purchase_${row.id}'),
                title: Text(row.name),
                subtitle: Text(row.reason),
                trailing: TextButton(
                  onPressed: () => _correct(row),
                  child: const Text('Correct'),
                ),
              ),
            const SizedBox(height: 8),
          ],
          TextField(
            key: const Key('delivery_search'),
            controller: _search,
            decoration: const InputDecoration(
              labelText: 'Product',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _searchProducts(),
          ),
          const SizedBox(height: 8),
          for (final product in _results)
            ListTile(
              key: Key('delivery_product_${product.id}'),
              title: Text(product.name),
              subtitle: product.newSalePriceUnset
                  ? const Text(CatalogProduct.newSalePriceUnsetLabel)
                  : null,
              onTap: () => _choose(product),
            ),
          if (_product != null) ...[
            const SizedBox(height: 12),
            Text(_product!.name, style: Theme.of(context).textTheme.titleMedium),
            if (_product!.hasVariants) ...[
              const SizedBox(height: 8),
              DropdownButton<int>(
                key: const Key('delivery_variant'),
                isExpanded: true,
                hint: const Text('Size and colour'),
                value: _variant?.id,
                items: [
                  for (final row in _variants)
                    DropdownMenuItem<int>(
                      value: row.id,
                      child: Text('${row.displayLabel} — ${row.stockQuantity?.toInt() ?? 0}'),
                    ),
                ],
                onChanged: (id) {
                  final row = _variants.where((item) => item.id == id);
                  final picked = row.isEmpty ? null : row.first;
                  setState(() => _variant = picked);
                  _loadLayers(picked?.id);
                },
              ),
              const SizedBox(height: 4),
              const Text(
                'The new pieces are added to this size and colour only. A size with no stock yet can take this delivery.',
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              key: const Key('delivery_qty'),
              controller: _qty,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Quantity',
                border: OutlineInputBorder(),
              ),
            ),
            SegmentedButton<bool>(
              key: const Key('delivery_price_mode'),
              segments: const [
                ButtonSegment(value: true, label: Text('New price')),
                ButtonSegment(value: false, label: Text('Old price')),
              ],
              selected: {_newPrice},
              onSelectionChanged: (next) => setState(() => _newPrice = next.first),
            ),
            if (_newPrice) ...[
              TextField(
                key: const Key('delivery_sell'),
                controller: _sell,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'New selling price',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _mrp,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'New MRP (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_priceMissing)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    CatalogProduct.newSalePriceUnsetLabel,
                    key: Key('delivery_price_unset'),
                    style: TextStyle(
                      color: Color(0xFFB45309),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('delivery_save'),
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Review and save'),
            ),
            for (final layer in _layers) ...[
              const SizedBox(height: 12),
              Text(
                layer.salePricePending
                    ? '${layer.quantity} pieces. ${CatalogProduct.newSalePriceUnsetLabel}'
                    : '${layer.quantity} pieces. Selling price ${layer.unitSellPrice}',
              ),
              TextField(
                key: Key('delivery_price_${layer.layerId}'),
                controller: _prices.putIfAbsent(layer.layerId, TextEditingController.new),
                decoration: const InputDecoration(labelText: 'Selling price'),
              ),
              OutlinedButton(
                key: Key('delivery_update_price_${layer.layerId}'),
                onPressed: () async {
                  final raw = _prices[layer.layerId]?.text ?? '';
                  final saved = await ref.read(stockPurchaseApiProvider).setSalePrice(
                        layerId: layer.layerId,
                        unitSellPrice: raw,
                      );
                  if (!mounted) return;
                  saved.when(
                    success: (_) {
                      _toast('Selling price updated for the pieces still in stock.');
                      _loadLayers(_variant?.id);
                    },
                    failure: (e, _) => _toast(e.toString()),
                  );
                },
                child: Text(layer.salePricePending ? 'Save price' : 'Update price'),
              ),
            ],
            if (maySeeCost)
              for (final layer in _layers) ...[
                const SizedBox(height: 8),
                Text(
                  layer.unitCost == null || layer.unitCost!.trim().isEmpty
                      ? 'Cost for ${layer.quantity} pieces still in stock'
                      : 'Cost for ${layer.quantity} pieces still in stock: ${layer.unitCost}',
                ),
                if (maySetCost) ...[
                  TextField(
                    key: Key('delivery_cost_${layer.layerId}'),
                    controller: _costs.putIfAbsent(
                      layer.layerId,
                      TextEditingController.new,
                    ),
                    decoration: InputDecoration(
                      labelText: layer.unitCost == null ? 'Cost' : 'New cost',
                    ),
                  ),
                  OutlinedButton(
                    key: Key('delivery_save_cost_${layer.layerId}'),
                    onPressed: () async {
                      final raw = _costs[layer.layerId]?.text ?? '';
                      final saved = await ref
                          .read(stockPurchaseApiProvider)
                          .setLayerCost(
                            layerId: layer.layerId,
                            unitCost: raw,
                          );
                      if (!mounted) return;
                      saved.when(
                        success: (_) => _toast(
                          'Cost saved for the pieces still in stock.',
                        ),
                        failure: (e, _) => _toast(e.toString()),
                      );
                    },
                    child: const Text('Save cost'),
                  ),
                ],
              ],
          ],
        ],
      ),
    );
  }
}
