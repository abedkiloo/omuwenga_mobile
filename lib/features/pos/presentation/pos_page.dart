import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/routes.dart';
import '../../../core/media/image_upload_guard.dart';
import '../../../core/theme/app_colors.dart';
import '../../../design_system/design_system.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/persona.dart';
import '../../customers/presentation/customer_picker_sheet.dart';
import '../../payments/presentation/stk_wait_page.dart';
import '../../payments/domain/mpesa_capture.dart';
import '../../payments/presentation/mpesa_capture.dart';
import '../application/barcode_scan_lookup.dart';
import '../application/pos_controllers.dart';
import '../application/product_catalog_paging.dart';
import '../data/pos_api.dart';
import '../domain/barcode_scan.dart';
import '../domain/cart.dart';
import '../domain/payment.dart';
import '../../sales_history/application/sales_history_controllers.dart';
import '../../../core/validation/field_types.dart';
import '../domain/pos_commit.dart';
import 'barcode_scanner_page.dart';
import 'receipt_layout.dart';
import 'receipt_page.dart';
import 'pos_cart_sheet.dart';
import 'product_image_lightbox.dart';
import 'variant_picker_sheet.dart';
import '../../../core/format/money.dart';


class PosPage extends ConsumerStatefulWidget {
  const PosPage({super.key, this.resumeSaleId});

  final int? resumeSaleId;

  @override
  ConsumerState<PosPage> createState() => _PosPageState();
}

class _PosPageState extends ConsumerState<PosPage> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _catalogScroll = ScrollController();
  final _catalog = ProductCatalogPaging();
  List<ProductCategory> _categories = const [];
  bool _chromeCollapsed = false;
  ScanStamp? _lastScan;
  bool _scanBusy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.wait([_loadCatalog(), _loadCategories()]);
      await _loadReturnedSale();
      if (widget.resumeSaleId == null) {
        await _loadActiveReturnedHolding();
      }
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _catalogScroll.dispose();
    super.dispose();
  }

  Future<void> _loadReturnedSale() async {
    final saleId = widget.resumeSaleId;
    if (saleId == null) return;
    final result = await ref.read(salesHistoryApiProvider).detail(saleId);
    if (!mounted) return;
    result.when(
      success: (detail) {
        final holding =
            detail.status == 'holding' || detail.needsSalespersonAction;
        if (!holding) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('This sale is not waiting for a fix on POS.')),
          );
          return;
        }
        final comment = (detail.rejectionReason ?? '').trim();
        final lines = [
          for (final line in detail.items)
            if ((line.productId ?? 0) > 0)
              CartLine(
                productId: line.productId!,
                name: line.productName,
                sku: line.sku,
                unitPrice: line.unitPrice,
                catalogPrice: line.unitPrice,
                quantity: line.quantity < 1 ? 1 : line.quantity,
                variantLabel: line.variantName,
              ),
        ];
        ref.read(cartControllerProvider.notifier).loadReturnedSale(
          holdingId: detail.id,
          lines: lines,
          customerId: detail.customerId,
          customerName: detail.customerName,
          taxAmount: detail.taxAmount,
          discountAmount: detail.discountAmount,
          returnComment: comment.isEmpty
              ? 'Update this sale, then send it back for approval.'
              : comment,
        );
        final method =
            PosPaymentMethodX.tryParse(detail.paymentMethod ?? '') ??
            PosPaymentMethod.cash;
        final paid = detail.amountPaid < 0 ? 0.0 : detail.amountPaid;
        ref.read(checkoutControllerProvider.notifier).setDraft(
          CheckoutDraft(
            method: method,
            amountPaid: paid,
            paymentReference: detail.paymentReference ?? '',
            paymentOnAccount:
                paid + 1e-9 < detail.total && detail.customerId != null,
          ),
        );
        if (detail.items.isNotEmpty && lines.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'This sale opened, but line products could not be loaded. Add the items again.',
              ),
            ),
          );
        }
      },
      failure: (error, _) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open this sale: $error')),
        );
      },
    );
  }

  /// When POS opens without a deep link, resume a returned-for-correction cart
  /// (including sales that were already completed then sent back).
  Future<void> _loadActiveReturnedHolding() async {
    final result = await ref.read(posApiProvider).fetchActiveHolding();
    if (!mounted) return;
    result.when(
      success: (holding) {
        if (holding == null) return;
        final needsAction = holding['needs_salesperson_action'] == true;
        final status = holding['status']?.toString() ?? '';
        if (!needsAction && status != 'holding') return;
        if (!needsAction) return;
        final id = (holding['id'] as num?)?.toInt();
        if (id == null) return;
        double asDouble(Object? v) {
          if (v is num) return v.toDouble();
          return double.tryParse(v?.toString() ?? '') ?? 0;
        }

        final rawItems = holding['items'];
        final lines = <CartLine>[];
        if (rawItems is List) {
          for (final item in rawItems) {
            if (item is! Map) continue;
            final map = Map<String, dynamic>.from(item);
            final productId = (map['product_id'] as num?)?.toInt() ?? 0;
            if (productId <= 0) continue;
            final qty = asDouble(map['quantity']);
            lines.add(
              CartLine(
                productId: productId,
                name: (map['product_name'] ?? map['name'] ?? 'Item').toString(),
                sku: map['product_sku']?.toString() ?? map['sku']?.toString(),
                unitPrice: asDouble(map['unit_price']),
                catalogPrice: asDouble(map['unit_price']),
                quantity: qty < 1 ? 1 : qty,
                variantLabel: map['variant_name']?.toString(),
              ),
            );
          }
        }
        final comment = (holding['rejection_reason']?.toString() ?? '').trim();
        final customerId = (holding['customer_id'] as num?)?.toInt();
        ref.read(cartControllerProvider.notifier).loadReturnedSale(
          holdingId: id,
          lines: lines,
          customerId: customerId,
          customerName: holding['customer_name']?.toString(),
          taxAmount: asDouble(holding['tax_amount']),
          discountAmount: asDouble(holding['discount_amount']),
          returnComment: comment.isEmpty
              ? 'Update this sale, then send it back for approval.'
              : comment,
        );
        final method =
            PosPaymentMethodX.tryParse(holding['payment_method']?.toString() ?? '') ??
            PosPaymentMethod.cash;
        final paid = asDouble(holding['amount_paid']);
        final total = asDouble(holding['total']);
        ref.read(checkoutControllerProvider.notifier).setDraft(
          CheckoutDraft(
            method: method,
            amountPaid: paid < 0 ? 0 : paid,
            paymentReference: holding['payment_reference']?.toString() ?? '',
            paymentOnAccount: paid + 1e-9 < total && customerId != null,
          ),
        );
      },
      failure: (_, _) {},
    );
  }

  Future<void> _loadCategories() async {
    final result = await ref.read(posApiProvider).listCategories();
    if (!mounted) return;
    result.when(
      success: (list) => setState(() => _categories = list),
      failure: (_, _) {},
    );
  }

  Future<void> _loadCatalog([String? raw]) async {
    await _catalog.refresh(
      ref.read(posApiProvider),
      search: raw ?? _search.text,
      onUpdate: () {
        if (mounted) setState(() {});
      },
    );
  }

  Future<void> _selectCategory(int? id) async {
    await _catalog.setCategory(
      ref.read(posApiProvider),
      categoryId: id,
      onUpdate: () {
        if (mounted) setState(() {});
      },
    );
  }

  Future<void> _selectSubcategory(int? id) async {
    await _catalog.setSubcategory(
      ref.read(posApiProvider),
      subcategoryId: id,
      onUpdate: () {
        if (mounted) setState(() {});
      },
    );
  }

  Future<void> _setStockFilter(CatalogStockFilter filter) async {
    await _catalog.setStockFilter(
      ref.read(posApiProvider),
      stockFilter: filter,
      onUpdate: () {
        if (mounted) setState(() {});
      },
    );
  }

  List<ProductCategory> get _topCategories =>
      _categories.where((c) => c.parentId == null).toList();

  List<ProductCategory> get _subcategories {
    final parentId = _catalog.categoryId;
    if (parentId == null) return const [];
    return _categories.where((c) => c.parentId == parentId).toList();
  }

  Future<void> _loadMore() async {
    await _catalog.loadMore(
      ref.read(posApiProvider),
      onUpdate: () {
        if (mounted) setState(() {});
      },
    );
  }

  bool _onScroll(ScrollNotification notification) {
    handleChromeScrollCollapse(
      notification: notification,
      collapsed: _chromeCollapsed,
      setCollapsed: (value) {
        if (_chromeCollapsed == value) return;
        setState(() => _chromeCollapsed = value);
      },
    );
    if (notification.metrics.extentAfter < 240) {
      _loadMore();
    }
    return false;
  }

  Future<void> _clearSearchAfterSelect() async {
    _search.clear();
    _searchFocus.unfocus();
    await _catalog.refresh(
      ref.read(posApiProvider),
      search: '',
      onUpdate: () {
        if (mounted) setState(() {});
      },
    );
  }

  /// Adds [product] to the cart, or opens the variant picker when needed.
  ///
  /// Returns a short error when blocked/cancelled; null when a line was added.
  /// Stock is only enforced when [CatalogProduct.trackStock] is true.
  Future<String?> _selectProduct(
    CatalogProduct product, {
    bool showSnackbars = true,
  }) async {
    if (product.hasVariants) {
      final pick = await showVariantPickerSheet(
        context: context,
        product: product,
        loadVariants: () async {
          final result = await ref
              .read(posApiProvider)
              .fetchVariants(product.id);
          return result.when(
            success: (list) => list,
            failure: (e, _) => throw e,
          );
        },
      );
      if (!mounted || pick == null) return 'Variant not selected.';
      final stock = pick.variant.stockQuantity;
      if (product.trackStock &&
          (stock == null || stock <= 0 || pick.quantity > stock)) {
        final label = pick.variant.sku ?? pick.product.name;
        if (showSnackbars) _showStockUnavailable(label);
        return '$label has no available stock.';
      }
      ref.read(cartControllerProvider.notifier).addProduct(
            pick.product,
            variant: pick.variant,
            qty: pick.quantity,
            fromPicker: true,
          );
      await _clearSearchAfterSelect();
      return null;
    }

    final stock = product.stockQuantity;
    if (product.trackStock && (stock == null || stock <= 0)) {
      final label = product.sku ?? product.name;
      if (showSnackbars) _showStockUnavailable(label);
      return '$label has no available stock.';
    }
    ref.read(cartControllerProvider.notifier).addProduct(product);
    if (product.newSalePriceUnset && showSnackbars && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(CatalogProduct.pricedStockCanBeSold)),
      );
    }
    await _clearSearchAfterSelect();
    return null;
  }

  /// Exact barcode/SKU/QR add from camera or Bluetooth HID (search Enter).
  ///
  /// [debounce] defaults to gun-friendly 450ms; continuous camera uses
  /// [kPosContinuousScanDebounce] (~1.2s). When [showSnackbars] is false,
  /// feedback is returned for the scanner chrome instead.
  Future<PosScanFeedback> _addByScanCode(
    String rawCode, {
    bool showSnackbars = true,
    Duration debounce = const Duration(milliseconds: 450),
  }) async {
    final code = extractProductScanCode(rawCode);
    if (code.isEmpty) {
      const message = 'Enter a barcode or QR code to scan.';
      if (showSnackbars && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(message)),
        );
      }
      return const PosScanFeedback(ok: false, message: message);
    }
    if (_scanBusy) return PosScanFeedback.ignored;
    if (isDuplicateScan(_lastScan, code, window: debounce)) {
      return PosScanFeedback.ignored;
    }
    _lastScan = ScanStamp(code: code, at: DateTime.now());
    setState(() => _scanBusy = true);
    try {
      final pick = await lookupScanProductWithApi(
        ref.read(posApiProvider),
        code,
      );
      if (!mounted) return PosScanFeedback.ignored;
      if (pick.product == null) {
        final message = switch (pick.reason) {
          ScanPickReason.ambiguous =>
            'Several products share that code — pick from the list.',
          ScanPickReason.empty => 'Enter a barcode or QR code to scan.',
          _ =>
            'No product for "$code". Check the barcode/QR or add it in Products.',
        };
        if (showSnackbars) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message)),
          );
        }
        if (pick.reason == ScanPickReason.ambiguous) {
          _search.text = code;
          await _loadCatalog(code);
        }
        return PosScanFeedback(ok: false, message: message);
      }
      final error = await _selectProduct(
        pick.product!,
        showSnackbars: showSnackbars,
      );
      if (!mounted) return PosScanFeedback.ignored;
      if (error != null) {
        return PosScanFeedback(ok: false, message: error);
      }
      final message = '${pick.product!.name} added';
      if (showSnackbars) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
      return PosScanFeedback(ok: true, message: message);
    } finally {
      if (mounted) setState(() => _scanBusy = false);
    }
  }

  Future<void> _onSearchSubmitted(String raw) async {
    final extracted = extractProductScanCode(raw);
    final fromPayload = extracted.isNotEmpty &&
        extracted.toLowerCase() != normalizeScanCode(raw).toLowerCase();
    if (fromPayload || looksLikeScanCode(extracted) || looksLikeScanCode(raw)) {
      await _addByScanCode(raw);
      return;
    }
    await _loadCatalog(raw);
  }

  Future<void> _onScanButtonTap() async {
    final features =
        ref.read(authControllerProvider).session?.features;
    final cameraOn = features?.isCameraBarcodeScanEnabled ?? true;
    if (!cameraOn) {
      _searchFocus.requestFocus();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Camera scan is off for this store. Focus search and use a Bluetooth gun, or type a SKU.',
          ),
        ),
      );
      return;
    }
    await openBarcodeScanner(
      context,
      onScan: (code) => _addByScanCode(
        code,
        showSnackbars: false,
        debounce: kPosContinuousScanDebounce,
      ),
    );
    if (mounted) _searchFocus.requestFocus();
  }

  void _showStockUnavailable(String product) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$product has no available stock.')));
  }

  /// Cancel server holding when abandoning a normal draft (web parity).
  ///
  /// Returned-for-correction carts keep their [PosCart.holdingId] until
  /// checkout — [PosCart.returnComment] marks those.
  Future<void> _abandonHoldingIfNeeded() async {
    final cart = ref.read(cartControllerProvider);
    final holdingId = cart.holdingId;
    final returned = (cart.returnComment ?? '').trim().isNotEmpty;
    if (holdingId == null || returned) return;
    final result = await ref.read(posApiProvider).cancelHolding(holdingId);
    if (!mounted) return;
    result.when(
      success: (_) {},
      failure: (error, _) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$error')),
        );
      },
    );
  }

  Future<void> _confirmClearCart() async {
    final clear = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear current sale?'),
        content: const Text(
          'This removes every item and customer from the current cart.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep sale'),
          ),
          FilledButton(
            key: const Key('pos_clear_confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear sale'),
          ),
        ],
      ),
    );
    if (clear == true) {
      await _abandonHoldingIfNeeded();
      if (!mounted) return;
      ref.read(cartControllerProvider.notifier).clear();
    }
  }

  Future<bool> _confirmLeave() async {
    final cart = ref.read(cartControllerProvider);
    if (!cart.isDirty) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave sale?'),
        content: const Text('Your cart has items. Leave without checking out?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Stay'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _abandonHoldingIfNeeded();
      if (!mounted) return false;
      ref.read(cartControllerProvider.notifier).clear();
      return true;
    }
    return false;
  }

  Future<void> _openCartSheet() async {
    await showPosCartSheet(
      context: context,
      onCheckout: _openPay,
      onClearCart: _confirmClearCart,
    );
  }

  Future<void> _openPay() async {
    final cart = ref.read(cartControllerProvider);
    final settings = ref
        .read(posSettingsProvider)
        .maybeWhen(data: (s) => s, orElse: () => const PosSettings());
    if (cart.isEmpty) return;

    final methods = settings.enabledPaymentMethods;
    final fallback = methods.isEmpty ? PosPaymentMethod.cash : methods.first;
    final existing = ref.read(checkoutControllerProvider).draft;
    final keepReturnedTender = cart.holdingId != null;
    final method = keepReturnedTender && methods.contains(existing.method)
        ? existing.method
        : fallback;
    ref.read(checkoutControllerProvider.notifier).setDraft(
      CheckoutDraft(
        method: method,
        amountPaid: keepReturnedTender ? existing.amountPaid : cart.total,
        paymentReference: keepReturnedTender ? existing.paymentReference : '',
        paymentOnAccount: keepReturnedTender && existing.paymentOnAccount,
      ),
    );

    await showCbBoundedSheet<void>(
      context: context,
      heightFactor: 0.92,
      builder: (context) => const _PaySheet(),
    );

    final checkout = ref.read(checkoutControllerProvider);
    if (!mounted) return;
    if (checkout.phase == CheckoutPhase.pendingApproval) {
      final receipt = checkout.receipt;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Waiting for manager approval'),
          content: Text(
            receipt?.message ??
                'A manager will approve this sale. Stock, books, and the receipt update after they approve.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      if (mounted) {
        ref.read(checkoutControllerProvider.notifier).resetPhase();
      }
      return;
    }
    if (checkout.phase == CheckoutPhase.success ||
        checkout.phase == CheckoutPhase.queued) {
      final receipt = checkout.receipt;
      if (receipt != null) {
        final settings = ref
            .read(posSettingsProvider)
            .maybeWhen(
              data: (value) => value,
              orElse: () => const PosSettings(),
            );
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ReceiptPage(
              receipt: receipt,
              store: ReceiptStoreInfo.fromPosSettings(settings),
            ),
          ),
        );
        ref.read(checkoutControllerProvider.notifier).resetPhase();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartControllerProvider);
    final settingsAsync = ref.watch(posSettingsProvider);
    final session = ref.watch(authControllerProvider).session;
    final theme = Theme.of(context);
    final userName = session?.user.displayName ?? 'Cashier';
    final roleLabel =
        session?.profile.roleDisplay ?? session?.profile.role ?? 'Cashier';

    return PopScope(
      canPop: !cart.isDirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && context.mounted) {
          ref.read(cartControllerProvider.notifier).clear();
          final router = GoRouter.maybeOf(context);
          if (router != null) {
            context.go(AppRoutes.home);
          } else {
            Navigator.of(context).maybePop();
          }
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          top: false,
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_catalog.loading && _catalog.items.isEmpty)
                const LinearProgressIndicator(minHeight: 2),
              if (_catalog.error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Text(
                    _catalog.error!,
                    style: const TextStyle(color: AppColors.destructive),
                  ),
                ),
              Expanded(
                child: NotificationListener<ScrollNotification>(
                  onNotification: _onScroll,
                  child: ListView(
                    key: const Key('pos_catalog_scroll'),
                    controller: _catalogScroll,
                    padding: const EdgeInsets.fromLTRB(0, 0, 0, 10),
                    children: [
                      CbCollapsibleChrome(
                        collapsed: _chromeCollapsed,
                        onToggle: () =>
                            setState(() => _chromeCollapsed = !_chromeCollapsed),
                        collapsedLabel: 'Sale header & customer',
                        collapsedSummary: cart.isEmpty
                            ? userName
                            : '${cart.itemCount} items · ${formatKes(cart.total)}'
                                  '${cart.customerName == null ? '' : ' · ${cart.customerName}'}',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                              child: _PosHeaderCard(
                                userName: userName,
                                roleLabel: roleLabel,
                                cartItemCount: cart.itemCount,
                                onCartTap: _openCartSheet,
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                              child: _CustomerStrip(
                                cart: cart,
                                settingsAsync: settingsAsync,
                                onPickCustomer: () =>
                                    showCustomerPickerSheet(context, ref),
                                onClearCustomer: () => ref
                                    .read(cartControllerProvider.notifier)
                                    .clearCustomer(),
                              ),
                            ),
                            if ((cart.returnComment ?? '').trim().isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                                child: Material(
                                  key: const Key('returned_sale_banner'),
                                  color: const Color(0xFFFFF7ED),
                                  borderRadius: BorderRadius.circular(8),
                                  child: Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Text(
                                      'Manager comment: ${cart.returnComment!.trim()}\nUpdate this sale, then send it back for approval.',
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                        child: _PosSearchRow(
                          controller: _search,
                          focusNode: _searchFocus,
                          onSubmitted: _onSearchSubmitted,
                          onSearchTap:
                              _catalog.loading || _scanBusy
                                  ? null
                                  : _onScanButtonTap,
                          cameraScanEnabled: ref
                                  .watch(authControllerProvider)
                                  .session
                                  ?.features
                                  .isCameraBarcodeScanEnabled ??
                              true,
                        ),
                      ),
                      if (_topCategories.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: SizedBox(
                            height: 36,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              children: [
                                _CategoryChip(
                                  label: 'All',
                                  count: null,
                                  selected: _catalog.categoryId == null,
                                  onTap: () => _selectCategory(null),
                                ),
                                const SizedBox(width: 8),
                                for (final c in _topCategories) ...[
                                  _CategoryChip(
                                    label: c.name,
                                    count: c.productCount > 0
                                        ? c.productCount
                                        : null,
                                    selected: _catalog.categoryId == c.id,
                                    onTap: () => _selectCategory(c.id),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                              ],
                            ),
                          ),
                        ),
                      if (_subcategories.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: SizedBox(
                            height: 36,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              children: [
                                _CategoryChip(
                                  label: 'All in category',
                                  count: null,
                                  selected: _catalog.subcategoryId == null,
                                  onTap: () => _selectSubcategory(null),
                                ),
                                const SizedBox(width: 8),
                                for (final c in _subcategories) ...[
                                  _CategoryChip(
                                    label: c.name,
                                    count: c.productCount > 0
                                        ? c.productCount
                                        : null,
                                    selected: _catalog.subcategoryId == c.id,
                                    onTap: () => _selectSubcategory(c.id),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                              ],
                            ),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: SizedBox(
                          height: 36,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            children: [
                              for (final filter in CatalogStockFilter.values) ...[
                                if (filter != CatalogStockFilter.values.first)
                                  const SizedBox(width: 8),
                                _CategoryChip(
                                  label: filter.label,
                                  count: null,
                                  selected: _catalog.stockFilter == filter,
                                  onTap: () => _setStockFilter(filter),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                      if (!cart.isEmpty) ...[
                        Row(
                          children: [
                            Text(
                              'Active Cart Items',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 8),
                            CbStatusPill(
                              label: '${cart.lines.length} SKUs',
                              variant: CbStatusPillVariant.info,
                            ),
                            const Spacer(),
                            TextButton.icon(
                              key: const Key('pos_clear_cart'),
                              onPressed: _confirmClearCart,
                              icon: const Icon(
                                Icons.delete_outline,
                                size: 18,
                                color: AppColors.destructive,
                              ),
                              label: const Text(
                                'Clear',
                                style: TextStyle(color: AppColors.destructive),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        for (final line in cart.lines) ...[
                          _CartLineCard(
                            key: ValueKey(line.entryId),
                            line: line,
                            onQuantityChanged: (qty) => ref
                                .read(cartControllerProvider.notifier)
                                .setQuantity(line.entryId, qty),
                            onPriceChanged: (raw) {
                              final parsed = double.tryParse(raw.trim());
                              final error = ref
                                  .read(cartControllerProvider.notifier)
                                  .setUnitPrice(
                                    line.entryId,
                                    parsed ?? double.nan,
                                  );
                              if (error != null && context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(error)),
                                );
                              }
                            },
                          ),
                          const SizedBox(height: 8),
                        ],
                        const SizedBox(height: 8),
                      ],
                      Text(
                        _catalog.query.isEmpty && _catalog.categoryId == null
                            ? 'Products'
                            : 'Catalog',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_catalog.isEmpty && !_catalog.loading)
                        EmptyState(
                          key: const Key('pos_empty_cart'),
                          title: _catalog.query.isEmpty
                              ? 'No products yet'
                              : 'No matches',
                          message: _catalog.query.isEmpty
                              ? 'Products will show here once the catalog is available.'
                              : 'Try another SKU, brand, or barcode.',
                          primaryLabel: 'Search products',
                          onPrimary: () => _searchFocus.requestFocus(),
                        )
                      else
                        for (final p in _catalog.items) ...[
                          _CatalogProductCard(
                            product: p,
                            onTap: p.hasVariants || !p.isUnavailable
                                ? () => _selectProduct(p)
                                : null,
                            onImageTap: p.galleryUrls.isNotEmpty
                                ? () => showProductImageLightbox(
                                    context,
                                    imageUrls: p.galleryUrls,
                                    imageUrl: p.imageUrl,
                                    title: p.name,
                                    subtitle: [
                                      if (p.sku != null && p.sku!.isNotEmpty)
                                        p.sku!,
                                      if (p.categoryName != null &&
                                          p.categoryName!.isNotEmpty)
                                        p.categoryName!,
                                    ].join(' · '),
                                  )
                                : null,
                          ),
                          const SizedBox(height: 8),
                        ],
                      if (_catalog.loadingMore)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Center(
                            child: SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        ),
                    ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: CbStickyActionBar(
          safeArea: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: CbEllipsisText(
                      'SUBTOTAL (${cart.lines.fold<double>(0, (s, l) => s + l.quantity).round()} PACKS)',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: AppColors.mutedForeground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  CbFitMoney(
                    formatKes(cart.total),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              LayoutBuilder(
                builder: (context, constraints) {
                  final stacked = constraints.maxWidth < 340;
                  final totals = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CbEllipsisText(
                        'NET TOTAL DUE',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: AppColors.mutedForeground,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      CbFitMoney(
                        formatKes(cart.total),
                        key: const Key('pos_total'),
                        alignment: Alignment.centerLeft,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  );
                  final pay = CbPrimaryButton(
                    key: const Key('pos_pay'),
                    label: 'Proceed',
                    onPressed: cart.isEmpty ? null : _openPay,
                  );
                  if (stacked) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [totals, const SizedBox(height: 8), pay],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: totals),
                      const SizedBox(width: 12),
                      SizedBox(width: 140, child: pay),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PosHeaderCard extends StatelessWidget {
  const _PosHeaderCard({
    required this.userName,
    required this.roleLabel,
    required this.cartItemCount,
    required this.onCartTap,
  });

  final String userName;
  final String roleLabel;
  final int cartItemCount;
  final VoidCallback? onCartTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CbSurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 340;
          return Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: AppColors.accentSoft,
                child: Text(
                  userName.isNotEmpty ? userName[0].toUpperCase() : 'C',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CbEllipsisText(
                      userName,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    CbEllipsisText(
                      roleLabel,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
              if (!narrow) ...[
                const CbStatusPill(
                  label: 'Online',
                  variant: CbStatusPillVariant.online,
                  showOnlineDot: true,
                ),
                const SizedBox(width: 4),
              ],
              Stack(
                clipBehavior: Clip.none,
                children: [
                  IconButton(
                    key: const Key('pos_cart_icon'),
                    tooltip: 'Current cart',
                    visualDensity: VisualDensity.compact,
                    onPressed: onCartTap,
                    icon: const Icon(
                      Icons.shopping_cart_outlined,
                      color: AppColors.primary,
                    ),
                  ),
                  if (cartItemCount > 0)
                    Positioned(
                      right: 2,
                      top: 0,
                      child: Container(
                        constraints: const BoxConstraints(
                          minWidth: 18,
                          minHeight: 18,
                        ),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: const BoxDecoration(
                          color: AppColors.destructive,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          cartItemCount > 99 ? '99+' : '$cartItemCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PosSearchRow extends StatelessWidget {
  const _PosSearchRow({
    required this.controller,
    required this.focusNode,
    required this.onSubmitted,
    required this.onSearchTap,
    this.cameraScanEnabled = true,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onSubmitted;
  final VoidCallback? onSearchTap;
  final bool cameraScanEnabled;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            key: const Key('pos_search'),
            controller: controller,
            focusNode: focusNode,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: cameraScanEnabled
                  ? 'Search SKU, barcode, or QR…'
                  : 'Search SKU / barcode (Bluetooth gun)…',
              prefixIcon: const Icon(
                Icons.search,
                color: AppColors.mutedForeground,
              ),
              filled: true,
              fillColor: AppColors.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppColors.radius),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppColors.radius),
                borderSide: const BorderSide(color: AppColors.border),
              ),
            ),
            onSubmitted: onSubmitted,
          ),
        ),
        const SizedBox(width: 8),
        Material(
          color: cameraScanEnabled
              ? AppColors.accentSoft
              : AppColors.surface,
          borderRadius: BorderRadius.circular(AppColors.radius),
          child: InkWell(
            key: const Key('pos_search_button'),
            onTap: onSearchTap,
            borderRadius: BorderRadius.circular(AppColors.radius),
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(
                Icons.qr_code_scanner,
                color: cameraScanEnabled
                    ? AppColors.primary
                    : AppColors.mutedForeground,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
  });

  final String label;
  final int? count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = count == null ? label : '$label $count';
    return Material(
      color: selected ? AppColors.primary : AppColors.surface,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.border,
            ),
          ),
          child: Text(
            text,
            style: theme.textTheme.labelMedium?.copyWith(
              color: selected
                  ? AppColors.primaryForeground
                  : AppColors.foreground,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _CartLineCard extends StatefulWidget {
  const _CartLineCard({
    super.key,
    required this.line,
    required this.onQuantityChanged,
    required this.onPriceChanged,
  });

  final CartLine line;
  final ValueChanged<double> onQuantityChanged;
  final ValueChanged<String> onPriceChanged;

  @override
  State<_CartLineCard> createState() => _CartLineCardState();
}

class _CartLineCardState extends State<_CartLineCard> {
  late final TextEditingController _priceController;

  @override
  void initState() {
    super.initState();
    _priceController = TextEditingController(
      text: _formatPrice(widget.line.unitPrice),
    );
  }

  @override
  void didUpdateWidget(covariant _CartLineCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.line.unitPrice != widget.line.unitPrice) {
      final next = _formatPrice(widget.line.unitPrice);
      if (_priceController.text != next) {
        _priceController.text = next;
      }
    }
  }

  @override
  void dispose() {
    _priceController.dispose();
    super.dispose();
  }

  String _formatPrice(double value) {
    if (value.truncateToDouble() == value) {
      return value.toStringAsFixed(0);
    }
    return value.toStringAsFixed(2);
  }

  void _commitPrice() {
    widget.onPriceChanged(_priceController.text);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _priceController.text = _formatPrice(widget.line.unitPrice);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final line = widget.line;
    final stock = line.stockQuantity;
    // Cart lines do not carry catalog thresholds; use a conservative cue.
    final lowStock = stock != null && stock > 0 && stock <= 5;
    final customPrice = (line.unitPrice - line.retailPrice).abs() > 0.009;

    return CbSurfaceCard(
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.inventory_2_outlined,
                  color: AppColors.primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CbEllipsisText(
                      line.displayName,
                      maxLines: 2,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (line.sku != null && line.sku!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      CbEllipsisText(
                        line.sku!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.mutedForeground,
                        ),
                      ),
                    ],
                    if (stock != null) ...[
                      const SizedBox(height: 4),
                      CbStatusPill(
                        label: 'Stock ${stock.round()}',
                        variant: lowStock
                            ? CbStatusPillVariant.warning
                            : CbStatusPillVariant.success,
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      'Retail ${_formatPrice(line.retailPrice)} · Wholesale ${_formatPrice(line.catalogPrice)}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: AppColors.mutedForeground,
                      ),
                    ),
                    if (customPrice) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Custom price',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 96),
                child: CbFitMoney(
                  formatKes(line.lineTotal),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: CbQtyStepper(
                  label: 'Unit Qty',
                  quantity: line.quantity,
                  min: 0,
                  max: stock,
                  decrementKey: Key('pos_dec_${line.entryId}'),
                  incrementKey: Key('pos_inc_${line.entryId}'),
                  valueKey: Key('pos_qty_${line.entryId}'),
                  onChanged: widget.onQuantityChanged,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Charge',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: AppColors.mutedForeground,
                ),
              ),
              const SizedBox(width: 4),
              SizedBox(
                width: 72,
                height: 36,
                child: TextField(
                  key: Key('pos_line_price_${line.entryId}'),
                  controller: _priceController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  textAlign: TextAlign.right,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    hintText: _formatPrice(line.retailPrice),
                  ),
                  onEditingComplete: _commitPrice,
                  onSubmitted: (_) => _commitPrice(),
                  onTapOutside: (_) => _commitPrice(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              TextButton(
                key: Key('pos_line_retail_${line.entryId}'),
                onPressed: () {
                  final text = _formatPrice(line.retailPrice);
                  _priceController.text = text;
                  widget.onPriceChanged(text);
                },
                child: const Text('Retail'),
              ),
              TextButton(
                key: Key('pos_line_wholesale_${line.entryId}'),
                onPressed: () {
                  final text = _formatPrice(line.catalogPrice);
                  _priceController.text = text;
                  widget.onPriceChanged(text);
                },
                child: const Text('Wholesale'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CatalogProductCard extends StatelessWidget {
  const _CatalogProductCard({
    required this.product,
    required this.onTap,
    this.onImageTap,
  });

  final CatalogProduct product;
  final VoidCallback? onTap;
  final VoidCallback? onImageTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stock = product.stockQuantity;
    final unavailable = product.isUnavailable;
    final lowStock = product.isLowStock && !unavailable;

    return CbSurfaceCard(
      key: Key('pos_product_card_${product.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      onTap: onTap,
      child: Row(
        children: [
          Builder(
            builder: (context) {
              final thumb = Stack(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: AppColors.accentSoft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child:
                        product.imageUrl != null && product.imageUrl!.isNotEmpty
                        ? Image.network(
                            product.imageUrl!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const Icon(
                              Icons.inventory_2_outlined,
                              color: AppColors.primary,
                              size: 22,
                            ),
                          )
                        : const Icon(
                            Icons.inventory_2_outlined,
                            color: AppColors.primary,
                            size: 22,
                          ),
                  ),
                  if (onImageTap != null)
                    Positioned(
                      right: 2,
                      bottom: 2,
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: product.galleryUrls.length > 1
                            ? Text(
                                '${product.galleryUrls.length}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              )
                            : const Icon(
                                Icons.zoom_in,
                                size: 12,
                                color: Colors.white,
                              ),
                      ),
                    ),
                ],
              );
              if (onImageTap == null) return thumb;
              return GestureDetector(
                onTap: onImageTap,
                behavior: HitTestBehavior.opaque,
                child: thumb,
              );
            },
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (product.newSalePriceUnset)
                  Text(
                    CatalogProduct.pricedStockCanBeSold,
                    key: Key('pos_price_unset_${product.id}'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: const Color(0xFFB45309),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                CbEllipsisText(
                  product.name,
                  key: Key('pos_product_${product.id}'),
                  maxLines: 2,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                CbEllipsisText(
                  [
                    if (product.hasVariants) 'Has variants',
                    if (product.sku != null && product.sku!.isNotEmpty)
                      product.sku!,
                    if (product.unit != null && product.unit!.isNotEmpty)
                      product.unit!,
                    if (product.subcategoryName != null &&
                        product.subcategoryName!.isNotEmpty)
                      product.subcategoryName!,
                  ].where((s) => s.isNotEmpty).join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.mutedForeground,
                  ),
                ),
                if (unavailable || product.hasOutOfStock) ...[
                  const SizedBox(height: 4),
                  CbStatusPill(
                    label: product.hasVariants
                        ? 'Some variants out of stock'
                        : 'Out of stock',
                    variant: CbStatusPillVariant.neutral,
                  ),
                ] else if (lowStock) ...[
                  const SizedBox(height: 4),
                  CbStatusPill(
                    label: stock != null
                        ? 'Low: ${stock.round()}'
                        : 'Low stock',
                    variant: CbStatusPillVariant.warning,
                  ),
                ] else if (stock != null && product.trackStock) ...[
                  const SizedBox(height: 4),
                  CbStatusPill(
                    label: 'Stock ${stock.round()}',
                    variant: CbStatusPillVariant.success,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 88),
            child: CbFitMoney(
              formatKes(product.price),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 4),
          Icon(
            product.hasVariants
                ? Icons.layers_outlined
                : Icons.add_circle_outline,
            color: unavailable ? AppColors.mutedForeground : AppColors.primary,
          ),
        ],
      ),
    );
  }
}

class _CustomerStrip extends StatelessWidget {
  const _CustomerStrip({
    required this.cart,
    required this.settingsAsync,
    required this.onPickCustomer,
    required this.onClearCustomer,
  });

  final PosCart cart;
  final AsyncValue<PosSettings> settingsAsync;
  final VoidCallback onPickCustomer;
  final VoidCallback onClearCustomer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasCustomer = cart.customerId != null;
    final customerLabel = hasCustomer
        ? cart.customerName ?? 'Customer'
        : 'No customer assigned';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.accentSoft,
        borderRadius: BorderRadius.circular(AppColors.radius),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(
              color: AppColors.surface,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.storefront_outlined,
              color: AppColors.primary,
              size: 18,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasCustomer ? 'CUSTOMER' : 'ASSIGN CUSTOMER',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
                Text(
                  key: const Key('pos_customer_label'),
                  customerLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (!hasCustomer)
                  settingsAsync.maybeWhen(
                    data: (s) => s.requireCustomer
                        ? Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              'Customer required before pay',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: AppColors.warning,
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                    orElse: () => const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
          OutlinedButton(
            key: const Key('pos_add_customer'),
            onPressed: onPickCustomer,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primary,
              side: const BorderSide(color: AppColors.primary),
              backgroundColor: AppColors.surface,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(hasCustomer ? 'Change' : 'Select'),
                const SizedBox(width: 2),
                const Icon(Icons.keyboard_arrow_down, size: 18),
              ],
            ),
          ),
          if (hasCustomer)
            IconButton(
              key: const Key('pos_clear_customer'),
              tooltip: 'Clear customer',
              onPressed: onClearCustomer,
              icon: const Icon(Icons.close),
            ),
        ],
      ),
    );
  }
}

class _PaySheet extends ConsumerStatefulWidget {
  const _PaySheet();

  @override
  ConsumerState<_PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends ConsumerState<_PaySheet> {
  late final TextEditingController _amount;
  late final TextEditingController _reference;
  late final TextEditingController _phone;
  MpesaCaptureMode _mpesaCapture = MpesaCaptureMode.code;
  bool _showMpesaErrors = false;
  String _mpesaDestination = '';
  Uint8List? _receiptBytes;
  String _receiptName = 'payment_receipt.jpg';
  String _receiptContentType = 'image/jpeg';

  @override
  void initState() {
    super.initState();
    final draft = ref.read(checkoutControllerProvider).draft;
    _amount = TextEditingController(text: draft.amountPaid.toStringAsFixed(2));
    _reference = TextEditingController(text: draft.paymentReference);
    _phone = TextEditingController();
    _mpesaDestination = draft.mpesaDestination;
    final existingReceipt = draft.paymentReceiptBytes;
    if (existingReceipt != null && existingReceipt.isNotEmpty) {
      _receiptBytes = Uint8List.fromList(existingReceipt);
      _receiptName = draft.paymentReceiptFileName;
      _receiptContentType = draft.paymentReceiptContentType;
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _pushDraft({PosPaymentMethod? method, bool? paymentOnAccount}) {
    final checkout = ref.read(checkoutControllerProvider);
    final amount =
        parseMoney(_amount.text, allowZero: true, required: false) ?? 0;
    ref
        .read(checkoutControllerProvider.notifier)
        .setDraft(
          CheckoutDraft(
            method: method ?? checkout.draft.method,
            amountPaid: amount,
            paymentReference: _reference.text,
            paymentOnAccount:
                paymentOnAccount ?? checkout.draft.paymentOnAccount,
            mpesaDestination: _mpesaDestination,
            paymentReceiptBytes: _receiptBytes,
            paymentReceiptFileName: _receiptName,
            paymentReceiptContentType: _receiptContentType,
          ),
        );
  }

  Future<void> _pickPaymentReceipt() async {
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
        _receiptBytes = Uint8List.fromList(prepared.bytes);
        _receiptName = prepared.fileName;
        _receiptContentType = prepared.contentType;
      });
      _pushDraft();
    } on ImageUploadException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    }
  }

  void _setPaid(double amount) {
    _amount.text = amount.toStringAsFixed(2);
    _pushDraft();
  }

  void _payFullAmountLater() {
    _amount.text = '0.00';
    _pushDraft(paymentOnAccount: true);
  }

  Future<bool?> _confirmCloseSale({
    required PosCart cart,
    required CheckoutKind kind,
    required double paid,
    required bool sendForApproval,
  }) {
    final balance = accountBalanceDue(cart.total, paid);
    final title = sendForApproval
        ? 'Send this sale for approval?'
        : switch (kind) {
            CheckoutKind.payLater => 'Record full sale as debt?',
            CheckoutKind.partial => 'Record balance as debt?',
            CheckoutKind.full => 'Confirm and close sale?',
          };
    final confirm = sendForApproval
        ? 'Send for approval'
        : switch (kind) {
            CheckoutKind.payLater => 'Record sale as debt',
            CheckoutKind.partial => 'Record sale & debt',
            CheckoutKind.full => 'Confirm & close sale',
          };
    final body = sendForApproval
        ? 'Record payment and any remaining debt. A manager will approve before stock, books, and the receipt go live.'
        : switch (kind) {
      CheckoutKind.payLater =>
        'No payment is collected now. The full ${formatKes(cart.total)} will be recorded as debt for ${cart.customerName ?? 'the customer'}.',
      CheckoutKind.partial =>
        'Collected ${formatKes(paid)} now. Balance ${formatKes(balance)} will be recorded as debt for ${cart.customerName ?? 'the customer'}.',
      CheckoutKind.full =>
        'Confirm payment of ${formatKes(cart.total)} and record this sale. '
            'Choose Back to sale if you need to change any item first.',
    };
    return showCommitConfirm(
      context: context,
      title: title,
      description: body,
      rows: posCloseSaleRows(cart: cart, kind: kind, paid: paid),
      confirmLabel: confirm,
      cancelLabel: 'Back to sale',
      confirmKey: const Key('pos_close_sale_confirm'),
      cancelKey: const Key('pos_review_cart'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartControllerProvider);
    final checkout = ref.watch(checkoutControllerProvider);
    final settings = ref
        .watch(posSettingsProvider)
        .maybeWhen(data: (s) => s, orElse: () => const PosSettings());
    final draft = checkout.draft;
    final session = ref.watch(authControllerProvider).session;
    final sendForApproval =
        session != null && !session.permissions.canApproveSales;
    final screenshotRequired = mobileMpesaScreenshotRequired(session?.profile);
    final valid = canSubmitCheckout(
      cart: cart,
      settings: settings,
      draft: draft,
      mpesaScreenshotRequired: screenshotRequired,
    );
    final theme = Theme.of(context);
    final amountPaid =
        parseMoney(_amount.text, allowZero: true, required: false) ?? 0;
    final amountFormatError = () {
      final text = _amount.text.trim();
      final accountMode =
          draft.paymentOnAccount &&
          settings.allowPartialPayment &&
          cart.customerId != null;
      if (text.isEmpty) {
        if (accountMode) return null;
        return 'Enter the amount received, e.g. $kPaymentAmountExample';
      }
      return moneyValidationMessage(text, allowZero: true);
    }();
    final changeDue = amountPaid > cart.total ? amountPaid - cart.total : 0.0;
    final isMpesa = draft.method == PosPaymentMethod.mpesa;
    final customerLabel = cart.customerName ?? 'No customer';

    final kind = checkoutKind(total: cart.total, paid: amountPaid);
    final balanceDue = accountBalanceDue(cart.total, amountPaid);
    final showAccount =
        settings.allowPartialPayment &&
        (draft.method == PosPaymentMethod.cash ||
            draft.method == PosPaymentMethod.mpesa);
    final collectNow = kind != CheckoutKind.payLater;
    final needsStk =
        isMpesa && collectNow && isLiveMpesaPrompt(_mpesaCapture);
    final needsMpesaCode =
        isMpesa && collectNow && !isLiveMpesaPrompt(_mpesaCapture);
    final needsDestinationBeforeCode = needsMpesaCode;
    final codeUnlocked =
        !needsDestinationBeforeCode || _mpesaDestination.isNotEmpty;

    String confirmLabel;
    if (checkout.phase == CheckoutPhase.submitting) {
      confirmLabel = 'Processing…';
    } else if (sendForApproval) {
      confirmLabel = 'Send for approval · ${formatKes(cart.total)}';
    } else if (kind == CheckoutKind.payLater) {
      confirmLabel = 'Debt — ${formatKes(cart.total)}';
    } else if (kind == CheckoutKind.partial) {
      confirmLabel = 'Pay ${formatKes(amountPaid)} · debt ${formatKes(balanceDue)}';
    } else if (needsStk) {
      confirmLabel =
          'Send M-Pesa prompt · ${formatKes(amountPaid > 0 ? amountPaid : cart.total)}';
    } else {
      confirmLabel = 'Confirm Payment - ${formatKes(cart.total)}';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
            Row(
              children: [
                IconButton(
                  key: const Key('pos_pay_back'),
                  tooltip: 'Back to sale',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.arrow_back),
                ),
                Expanded(
                  child: Text(
                    'Checkout & Tender',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            CbSurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'AMOUNT DUE',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: AppColors.mutedForeground,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      CbStatusPill(
                        label:
                            '${cart.lines.fold<double>(0, (s, l) => s + l.quantity).round()} Packs',
                        variant: CbStatusPillVariant.info,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    formatKes(cart.total),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      CbStatusPill(
                        label: customerLabel,
                        variant: CbStatusPillVariant.neutral,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Expanded(child: CbSectionLabel(label: 'Payment method')),
                Text(
                  'SELECT 1 TENDER',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppColors.mutedForeground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final m in settings.enabledPaymentMethods) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _TenderOptionCard(
                  method: m,
                  selected: draft.method == m,
                  onTap: () {
                    _pushDraft(method: m);
                    if (m == PosPaymentMethod.mpesa &&
                        !draft.paymentOnAccount) {
                      _setPaid(cart.total);
                      _pushDraft(method: m);
                    }
                    if (m != PosPaymentMethod.mpesa) {
                      setState(() {
                        _mpesaCapture = MpesaCaptureMode.code;
                        _showMpesaErrors = false;
                        _mpesaDestination = '';
                        _receiptBytes = null;
                      });
                    }
                  },
                ),
              ),
            ],
            if (showAccount) ...[
              const SizedBox(height: 4),
              CbSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      key: const Key('pos_payment_on_account'),
                      onTap: () {
                        final on = !draft.paymentOnAccount;
                        if (!on && amountPaid <= 0) {
                          _amount.text = cart.total.toStringAsFixed(2);
                        }
                        _pushDraft(paymentOnAccount: on);
                      },
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Checkbox(
                            value: draft.paymentOnAccount,
                            onChanged: (checked) {
                              final on = checked == true;
                              if (!on && amountPaid <= 0) {
                                _amount.text = cart.total.toStringAsFixed(2);
                              }
                              _pushDraft(paymentOnAccount: on);
                            },
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Allow debt / partial payment',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  cart.customerId == null
                                      ? 'Assign a customer before recording debt.'
                                      : 'Collect part now, or record the full sale as debt for this customer.',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: AppColors.mutedForeground,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (draft.paymentOnAccount && cart.customerId != null) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: const Key('pos_pay_later'),
                        onPressed: _payFullAmountLater,
                        icon: const Icon(Icons.schedule, size: 18),
                        label: const Text('Record full sale as debt'),
                      ),
                      if (kind != CheckoutKind.full) ...[
                        const SizedBox(height: 8),
                        Text(
                          kind == CheckoutKind.payLater
                              ? 'Debt: entire ${formatKes(cart.total)} will be recorded as customer debt.'
                              : 'Balance (debt): ${formatKes(balanceDue)}',
                          key: const Key('pos_account_balance'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: AppColors.warning,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final amount in [1000.0, 2000.0, 5000.0, cart.total])
                  ChoiceChip(
                    label: Text(
                      amount == cart.total
                          ? 'Exact ${formatGroupedNumber(cart.total)}'
                          : 'KES ${amount.toStringAsFixed(0)}',
                    ),
                    selected: (double.tryParse(_amount.text) ?? 0) == amount,
                    selectedColor: AppColors.accentSoft,
                    onSelected: (_) => _setPaid(amount),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('pos_amount_paid'),
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Amount paid',
                helperText: kPaymentAmountHelper,
                errorText: amountFormatError,
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => _pushDraft(),
            ),
            if (changeDue > 0) ...[
              const SizedBox(height: 8),
              Text(
                'Change due: ${formatKes(changeDue)}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppColors.success,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (isMpesa) ...[
              if (needsDestinationBeforeCode) ...[
                const SizedBox(height: 12),
                Text(
                  'Did the payment come via till or bank?',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      key: const Key('pos_mpesa_via_till'),
                      label: const Text('Till'),
                      selected: _mpesaDestination == 'till',
                      onSelected: (_) {
                        setState(() => _mpesaDestination = 'till');
                        _pushDraft();
                      },
                    ),
                    ChoiceChip(
                      key: const Key('pos_mpesa_via_bank'),
                      label: const Text('Bank'),
                      selected: _mpesaDestination == 'bank',
                      onSelected: (_) {
                        setState(() => _mpesaDestination = 'bank');
                        _pushDraft();
                      },
                    ),
                  ],
                ),
                if (_showMpesaErrors && _mpesaDestination.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Choose till or bank before entering the code.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Choose till or bank first, then enter the M-Pesa code.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.mutedForeground,
                      ),
                    ),
                  ),
              ],
              if (codeUnlocked) ...[
                const SizedBox(height: 8),
                MpesaCapture(
                  mode: _mpesaCapture,
                  onModeChanged: (next) => setState(() {
                    _mpesaCapture = next;
                    _showMpesaErrors = false;
                  }),
                  phoneController: _phone,
                  codeController: _reference,
                  phoneFieldKey: const Key('pos_mpesa_phone'),
                  codeFieldKey: const Key('pos_payment_ref'),
                  promptKey: const Key('pos_mpesa_capture_prompt'),
                  codeModeKey: const Key('pos_mpesa_capture_code'),
                  showErrors: _showMpesaErrors,
                  onChanged: () {
                    _pushDraft();
                    setState(() {});
                  },
                ),
                if (needsMpesaCode) ...[
                  const SizedBox(height: 16),
                  Text(
                    screenshotRequired
                        ? 'Payment screenshot *'
                        : 'Payment screenshot',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const Key('pos_payment_receipt_pick'),
                    onPressed: _pickPaymentReceipt,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: Text(
                      _receiptBytes == null
                          ? 'Attach receipt screenshot'
                          : 'Change receipt screenshot',
                    ),
                  ),
                  if (_receiptBytes != null) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(
                        _receiptBytes!,
                        height: 140,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ] else if (screenshotRequired && _showMpesaErrors)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Attach a screenshot of the M-Pesa payment (till or bank).',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    )
                  else if (!screenshotRequired && _receiptBytes == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Optional. You can attach a screenshot, or finish the sale without one.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.mutedForeground,
                        ),
                      ),
                    ),
                ],
              ],
            ] else if (draft.method.requiresReference && collectNow) ...[
              const SizedBox(height: 12),
              TextField(
                key: const Key('pos_payment_ref'),
                controller: _reference,
                decoration: const InputDecoration(
                  labelText: 'Payment reference',
                  hintText: 'Card slip / receipt',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => _pushDraft(),
              ),
            ],
            if (checkout.message != null) ...[
              const SizedBox(height: 8),
              Text(
                checkout.message!,
                key: const Key('pos_checkout_error'),
                style: const TextStyle(color: AppColors.destructive),
              ),
            ],
              ],
            ),
          ),
        ),
        CbStickyActionBar(
          safeArea: false,
          child: CbPrimaryButton(
              key: const Key('pos_confirm_pay'),
              label: confirmLabel,
              onPressed: !valid || checkout.phase == CheckoutPhase.submitting
                  ? null
                  : () async {
                      final phone = _phone.text.trim();
                      if (amountFormatError != null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(amountFormatError)),
                        );
                        return;
                      }
                      if (needsStk) {
                        setState(() => _showMpesaErrors = true);
                        final phoneErr = phoneValidationMessage(
                          phone,
                          required: true,
                        );
                        if (phoneErr != null) {
                          ScaffoldMessenger.of(
                            context,
                          ).showSnackBar(SnackBar(content: Text(phoneErr)));
                          return;
                        }
                      }
                      if (needsMpesaCode) {
                        setState(() => _showMpesaErrors = true);
                        if (_mpesaDestination.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Choose till or bank before entering the code.',
                              ),
                            ),
                          );
                          return;
                        }
                        if (screenshotRequired &&
                            (_receiptBytes == null || _receiptBytes!.isEmpty)) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Attach a screenshot of the M-Pesa payment (till or bank).',
                              ),
                            ),
                          );
                          return;
                        }
                        final refErr = mpesaReceiptValidationMessage(
                          _reference.text,
                        );
                        if (refErr != null) {
                          ScaffoldMessenger.of(
                            context,
                          ).showSnackBar(SnackBar(content: Text(refErr)));
                          return;
                        }
                        _reference.text = normalizeMpesaReceipt(
                          _reference.text,
                        );
                        _pushDraft();
                      }
                      if (draft.method.requiresReference && collectNow) {
                        final refErr = _reference.text.trim().isEmpty
                            ? 'Enter the M-Pesa confirmation code.'
                            : null;
                        if (refErr != null) {
                          ScaffoldMessenger.of(
                            context,
                          ).showSnackBar(SnackBar(content: Text(refErr)));
                          return;
                        }
                      }

                      final closeSale = await _confirmCloseSale(
                        cart: cart,
                        kind: kind,
                        paid: amountPaid,
                        sendForApproval: sendForApproval,
                      );
                      if (!context.mounted) return;
                      if (closeSale == false) {
                        Navigator.pop(context);
                        return;
                      }
                      if (closeSale != true) return;

                      if (needsStk) {
                        final stkAmount = amountPaid > 0
                            ? amountPaid
                            : cart.total;
                        final paid = await showStkWaitSheet(
                          context,
                          amount: stkAmount,
                          phone: phone,
                          purpose: 'pos',
                          customerId: cart.customerId,
                          customerName: cart.customerName ?? '',
                        );
                        if (paid == null || !context.mounted) return;
                        _reference.text =
                            paid.mpesaReceipt ?? paid.invoiceNumber;
                        _pushDraft();
                      }
                      final ok = await ref
                          .read(checkoutControllerProvider.notifier)
                          .submit();
                      if (ok && context.mounted) Navigator.pop(context);
                    },
          ),
        ),
      ],
    );
  }
}

class _TenderOptionCard extends StatelessWidget {
  const _TenderOptionCard({
    required this.method,
    required this.selected,
    required this.onTap,
  });

  final PosPaymentMethod method;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final icon = switch (method) {
      PosPaymentMethod.mpesa => Icons.phone_android,
      PosPaymentMethod.cash => Icons.payments_outlined,
      PosPaymentMethod.card => Icons.payments_outlined,
      PosPaymentMethod.other => Icons.payments_outlined,
    };
    final subtitle = switch (method) {
      PosPaymentMethod.mpesa => 'Prompt PIN or add the SMS code',
      PosPaymentMethod.cash => 'Direct till physical note collection',
      PosPaymentMethod.card => 'Cash or M-Pesa only',
      PosPaymentMethod.other => 'Cash or M-Pesa only',
    };

    return CbSurfaceCard(
      key: Key('pos_method_${method.name}'),
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppColors.radius - 2),
          border: Border.all(
            color: selected ? AppColors.success : Colors.transparent,
            width: 1.5,
          ),
        ),
        padding: selected ? const EdgeInsets.all(2) : EdgeInsets.zero,
        child: Row(
          children: [
            Icon(icon, color: selected ? AppColors.success : AppColors.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        method.label,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.mutedForeground,
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              const Icon(Icons.check_circle, color: AppColors.success)
            else
              const Icon(Icons.circle_outlined, color: AppColors.border),
          ],
        ),
      ),
    );
  }
}
