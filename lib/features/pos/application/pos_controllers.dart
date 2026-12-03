import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart' as app;
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/persona.dart';
import '../../../sync/application/connectivity_monitor.dart';
import '../../../sync/data/outbox_store.dart';
import '../../../sync/domain/client_uuid.dart';
import '../../../sync/domain/outbox_entry.dart';
import '../../../sync/providers.dart';
import '../data/pos_api.dart';
import '../domain/cart.dart';
import '../domain/payment.dart';
import '../domain/product_variant.dart';

final posApiProvider = Provider<PosApi>((ref) {
  return PosApi(ref.watch(app.apiClientProvider));
});

final posSettingsProvider = FutureProvider<PosSettings>((ref) async {
  final result = await ref.watch(posApiProvider).loadSettings();
  return result.when(success: (s) => s, failure: (_, _) => const PosSettings());
});

class CartController extends StateNotifier<PosCart> {
  CartController({DateTime Function()? now})
      : _now = now ?? DateTime.now,
        super(const PosCart());

  final DateTime Function() _now;

  /// Same-line explicit qty double-fire window (mirrors web POS 500ms guard).
  static const Duration pickerDebounce = Duration(milliseconds: 500);

  String? _lastPickerStamp;
  DateTime? _lastPickerAt;

  /// Adds [product] to the cart, merging quantity for the same line key.
  ///
  /// When [qty] is an explicit picker amount (not the default 1 from a simple
  /// tap), a second identical add within [pickerDebounce] is ignored so
  /// double-tap / double-fire cannot turn 1→2 or 3→6.
  void addProduct(
    CatalogProduct product, {
    ProductVariant? variant,
    double qty = 1,
    bool fromPicker = false,
  }) {
    final lineKey = variant == null
        ? '${product.id}'
        : '${product.id}-${variant.id}';
    if (fromPicker || qty != 1) {
      final stamp = '$lineKey:$qty';
      final now = _now();
      final lastAt = _lastPickerAt;
      if (_lastPickerStamp == stamp &&
          lastAt != null &&
          now.difference(lastAt) < pickerDebounce) {
        return;
      }
      _lastPickerStamp = stamp;
      _lastPickerAt = now;
    }
    state = state.addProduct(product, variant: variant, qty: qty);
  }

  /// Sets qty for one cart row ([CartLine.entryId]).
  void setQuantity(String entryId, double quantity) {
    state = state.updateQuantity(entryId, quantity);
  }

  /// Sets unit price for one cart row ([CartLine.entryId]).
  ///
  /// Returns an error when below that line's selling price; null on success.
  /// Other rows (even the same SKU) are left unchanged.
  String? setUnitPrice(String entryId, double unitPrice) {
    final error = state.tryUpdateUnitPrice(entryId, unitPrice);
    if (error != null) return error;
    state = state.updateUnitPrice(entryId, unitPrice);
    return null;
  }

  /// Removes one cart row by [CartLine.entryId].
  void removeProduct(String entryId) {
    state = state.removeLine(entryId);
  }

  void attachCustomer({required int id, required String name}) {
    state = state.attachCustomer(id: id, name: name);
  }

  void clearCustomer() {
    state = state.clearCustomer();
  }

  void clear() {
    state = const PosCart();
  }

  void loadReturnedSale({
    required int holdingId,
    required List<CartLine> lines,
    int? customerId,
    String? customerName,
    double taxAmount = 0,
    double discountAmount = 0,
    String? returnComment,
  }) {
    state = PosCart(
      lines: lines,
      customerId: customerId,
      customerName: customerName,
      taxAmount: taxAmount,
      discountAmount: discountAmount,
      holdingId: holdingId,
      returnComment: returnComment,
    );
  }
}

final cartControllerProvider = StateNotifierProvider<CartController, PosCart>(
  (ref) => CartController(),
);

enum CheckoutPhase { idle, submitting, success, queued, pendingApproval, error }

class CheckoutState {
  const CheckoutState({
    this.phase = CheckoutPhase.idle,
    this.receipt,
    this.message,
    this.draft = const CheckoutDraft(
      method: PosPaymentMethod.cash,
      amountPaid: 0,
    ),
  });

  final CheckoutPhase phase;
  final SaleReceipt? receipt;
  final String? message;
  final CheckoutDraft draft;

  CheckoutState copyWith({
    CheckoutPhase? phase,
    SaleReceipt? receipt,
    String? message,
    CheckoutDraft? draft,
    bool clearMessage = false,
    bool clearReceipt = false,
  }) {
    return CheckoutState(
      phase: phase ?? this.phase,
      receipt: clearReceipt ? null : (receipt ?? this.receipt),
      message: clearMessage ? null : (message ?? this.message),
      draft: draft ?? this.draft,
    );
  }
}

class CheckoutController extends StateNotifier<CheckoutState> {
  CheckoutController({
    required PosApi api,
    required OutboxStore outbox,
    required ConnectivityMonitor connectivity,
    required Ref ref,
    ClientUuid? ids,
  }) : _api = api,
       _outbox = outbox,
       _connectivity = connectivity,
       _ref = ref,
       _ids = ids ?? ClientUuid(),
       super(const CheckoutState());

  final PosApi _api;
  final OutboxStore _outbox;
  final ConnectivityMonitor _connectivity;
  final Ref _ref;
  final ClientUuid _ids;

  void setDraft(CheckoutDraft draft) {
    state = state.copyWith(draft: draft, clearMessage: true);
  }

  Future<bool> submit({bool deferPayment = false}) async {
    final cart = _ref.read(cartControllerProvider);
    final settings = _ref
        .read(posSettingsProvider)
        .maybeWhen(data: (s) => s, orElse: () => const PosSettings());
    final screenshotRequired = mobileMpesaScreenshotRequired(
      _ref.read(authControllerProvider).session?.profile,
    );
    final reason = validateCheckout(
      cart: cart,
      settings: settings,
      draft: state.draft,
      deferPayment: deferPayment,
      mpesaScreenshotRequired: screenshotRequired,
    );
    if (reason != null) {
      state = state.copyWith(phase: CheckoutPhase.error, message: reason);
      return false;
    }

    state = state.copyWith(phase: CheckoutPhase.submitting, clearMessage: true);
    final key = _ids.next();
    final online = await _connectivity.isOnline;

    if (!online) {
      final draft = state.draft;
      final collectingMpesa =
          draft.method == PosPaymentMethod.mpesa && draft.amountPaid > 0;
      final hasReceipt = draft.paymentReceiptBytes != null &&
          draft.paymentReceiptBytes!.isNotEmpty;
      if (collectingMpesa && (hasReceipt || screenshotRequired)) {
        state = state.copyWith(
          phase: CheckoutPhase.error,
          message:
              'M-Pesa till/bank payments with a screenshot need an internet connection.',
        );
        return false;
      }
      final body = posSaleRequestBody(cart: cart, draft: draft);
      await _outbox.enqueue(
        EnqueueMutation(
          method: 'POST',
          path: 'sales/',
          bodyJson: jsonEncode(body),
          idempotencyKey: key,
          clientResourceId: key,
        ),
      );
      final payLater = draft.paymentOnAccount && draft.amountPaid <= 0;
      final method = payLater ? 'on_account' : draft.method.apiValue;
      final queued = SaleReceipt(
        id: null,
        saleNumber: 'QUEUED',
        total: cart.total,
        paymentMethod: method,
        amountPaid: draft.amountPaid,
        change: (draft.amountPaid - cart.total).clamp(0, double.infinity),
        items: cart.lines,
        customerName: cart.customerName,
        subtotal: cart.subtotal,
        taxAmount: cart.taxAmount,
        discountAmount: cart.discountAmount,
        paymentReference: draft.paymentReference,
        mpesaDestination: draft.mpesaDestination,
        paymentMethodLabel: payLater
            ? 'Debt'
            : (method == 'mpesa' ? 'M-Pesa' : method),
        createdAt: DateTime.now(),
        servedByName: _ref.read(authControllerProvider).session?.user.displayName,
        queuedOffline: true,
      );
      state = state.copyWith(phase: CheckoutPhase.queued, receipt: queued);
      _ref.read(cartControllerProvider.notifier).clear();
      return true;
    }

    final result = await _api.createSale(
      cart: cart,
      draft: state.draft,
      idempotencyKey: key,
    );
    return result.when(
      success: (receipt) {
        state = state.copyWith(
          phase: receipt.pendingApproval
              ? CheckoutPhase.pendingApproval
              : CheckoutPhase.success,
          receipt: receipt,
        );
        _ref.read(cartControllerProvider.notifier).clear();
        return true;
      },
      failure: (error, _) {
        state = state.copyWith(
          phase: CheckoutPhase.error,
          message: error.toString(),
        );
        return false;
      },
    );
  }

  void resetPhase() {
    state = state.copyWith(
      phase: CheckoutPhase.idle,
      clearMessage: true,
      clearReceipt: true,
    );
  }
}

final checkoutControllerProvider =
    StateNotifierProvider<CheckoutController, CheckoutState>((ref) {
      return CheckoutController(
        api: ref.watch(posApiProvider),
        outbox: ref.watch(outboxStoreProvider),
        connectivity: ref.watch(connectivityMonitorProvider),
        ref: ref,
      );
    });
