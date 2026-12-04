import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/result/result.dart';
import '../../../sync/domain/client_uuid.dart';
import '../../auth/application/auth_controller.dart';
import '../data/customers_api.dart';
import '../domain/customer.dart';
import '../domain/customer_intelligence.dart';
import '../domain/kenya_admin_units.dart';
import 'customer_list_paging.dart';

final customersApiProvider = Provider<CustomersApi>((ref) {
  return CustomersApi(ref.watch(apiClientProvider));
});

final kenyaAdminUnitsProvider = FutureProvider<KenyaAdminUnits>((ref) async {
  final result = await ref.watch(customersApiProvider).fetchKenyaLocations();
  return result.getOrThrow();
});

/// When true (production), register form asks snap vs skip on open.
/// Widget tests override to false so they do not fight the prompt sheet.
final customerFormAutoSnapLocationProvider = Provider<bool>((ref) => true);

final customersSettingsProvider = FutureProvider<CustomersModuleSettings>((
  ref,
) async {
  final result = await ref.watch(customersApiProvider).loadSettings();
  return result.getOrNull() ?? const CustomersModuleSettings();
});

class CustomersListState {
  const CustomersListState({
    this.items = const [],
    this.loading = false,
    this.loadingMore = false,
    this.hasMore = true,
    this.count = 0,
    this.query = '',
    this.engagementTier = EngagementTier.all,
    this.buyerSegment = BuyerSegment.any,
    this.locationStatus = CustomerLocationStatus.any,
    this.county = '',
    this.subCounty = '',
    this.ward = '',
    this.error,
  });

  final List<CustomerSummary> items;
  final bool loading;
  final bool loadingMore;
  final bool hasMore;
  final int count;
  final String query;
  final EngagementTier engagementTier;
  final BuyerSegment buyerSegment;
  final CustomerLocationStatus locationStatus;
  final String county;
  final String subCounty;
  final String ward;
  final String? error;

  bool get hasLocationFilter =>
      locationStatus != CustomerLocationStatus.any ||
      county.isNotEmpty ||
      subCounty.isNotEmpty ||
      ward.isNotEmpty;

  CustomersListState copyWith({
    List<CustomerSummary>? items,
    bool? loading,
    bool? loadingMore,
    bool? hasMore,
    int? count,
    String? query,
    EngagementTier? engagementTier,
    BuyerSegment? buyerSegment,
    CustomerLocationStatus? locationStatus,
    String? county,
    String? subCounty,
    String? ward,
    String? error,
    bool clearError = false,
  }) {
    return CustomersListState(
      items: items ?? this.items,
      loading: loading ?? this.loading,
      loadingMore: loadingMore ?? this.loadingMore,
      hasMore: hasMore ?? this.hasMore,
      count: count ?? this.count,
      query: query ?? this.query,
      engagementTier: engagementTier ?? this.engagementTier,
      buyerSegment: buyerSegment ?? this.buyerSegment,
      locationStatus: locationStatus ?? this.locationStatus,
      county: county ?? this.county,
      subCounty: subCounty ?? this.subCounty,
      ward: ward ?? this.ward,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class CustomersListController extends StateNotifier<CustomersListState> {
  CustomersListController(this._api) : super(const CustomersListState());

  final CustomersApi _api;
  final _paging = CustomerListPaging();

  void _sync() {
    state = CustomersListState(
      items: _paging.items,
      loading: _paging.loading,
      loadingMore: _paging.loadingMore,
      hasMore: _paging.hasMore,
      count: _paging.count,
      query: _paging.query,
      engagementTier: _paging.engagementTier,
      buyerSegment: _paging.buyerSegment,
      locationStatus: _paging.locationStatus,
      county: _paging.county,
      subCounty: _paging.subCounty,
      ward: _paging.ward,
      error: _paging.error,
    );
  }

  Future<void> load({
    String? search,
    EngagementTier? engagementTier,
    BuyerSegment? buyerSegment,
    CustomerLocationStatus? locationStatus,
    String? county,
    String? subCounty,
    String? ward,
  }) {
    return _paging.refresh(
      _api,
      search: search,
      engagementTier: engagementTier,
      buyerSegment: buyerSegment,
      locationStatus: locationStatus,
      county: county,
      subCounty: subCounty,
      ward: ward,
      onUpdate: _sync,
    );
  }

  Future<void> setEngagementTier(EngagementTier tier) {
    final segment = tier == EngagementTier.prospect
        ? BuyerSegment.any
        : _paging.buyerSegment;
    return _paging.refresh(
      _api,
      engagementTier: tier,
      buyerSegment: segment,
      onUpdate: _sync,
    );
  }

  Future<void> setBuyerSegment(BuyerSegment segment) {
    return _paging.refresh(
      _api,
      buyerSegment: segment,
      onUpdate: _sync,
    );
  }

  Future<void> setLocationStatus(CustomerLocationStatus status) {
    return _paging.refresh(
      _api,
      locationStatus: status,
      onUpdate: _sync,
    );
  }

  Future<void> setCounty(String county) {
    return _paging.refresh(
      _api,
      county: county,
      subCounty: '',
      ward: '',
      onUpdate: _sync,
    );
  }

  Future<void> setSubCounty(String subCounty) {
    return _paging.refresh(
      _api,
      subCounty: subCounty,
      ward: '',
      onUpdate: _sync,
    );
  }

  Future<void> setWard(String ward) {
    return _paging.refresh(
      _api,
      ward: ward,
      onUpdate: _sync,
    );
  }

  Future<void> clearLocationFilters() {
    return _paging.refresh(
      _api,
      locationStatus: CustomerLocationStatus.any,
      county: '',
      subCounty: '',
      ward: '',
      onUpdate: _sync,
    );
  }

  Future<void> loadMore() {
    return _paging.loadMore(_api, onUpdate: _sync);
  }
}

final customersListProvider =
    StateNotifierProvider<CustomersListController, CustomersListState>((ref) {
      return CustomersListController(ref.watch(customersApiProvider));
    });

class CustomerDetailState {
  const CustomerDetailState({
    this.detail,
    this.loading = false,
    this.error,
    this.settling = false,
    this.queuedForApproval = false,
  });

  final CustomerDetail? detail;
  final bool loading;
  final String? error;
  final bool settling;
  final bool queuedForApproval;

  CustomerDetailState copyWith({
    CustomerDetail? detail,
    bool? loading,
    String? error,
    bool? settling,
    bool? queuedForApproval,
    bool clearError = false,
  }) {
    return CustomerDetailState(
      detail: detail ?? this.detail,
      loading: loading ?? this.loading,
      error: clearError ? null : (error ?? this.error),
      settling: settling ?? this.settling,
      queuedForApproval: queuedForApproval ?? this.queuedForApproval,
    );
  }
}

class CustomerDetailController extends StateNotifier<CustomerDetailState> {
  CustomerDetailController(this._api, this._ids)
    : super(const CustomerDetailState());

  final CustomersApi _api;
  final ClientUuid _ids;

  Future<void> load(int id) async {
    state = state.copyWith(loading: true, clearError: true);
    final result = await _api.detail(id);
    result.when(
      success: (detail) =>
          state = state.copyWith(detail: detail, loading: false),
      failure: (e, _) =>
          state = state.copyWith(loading: false, error: e.toString()),
    );
  }

  Future<bool> receivePayment({
    required double amount,
    required String paymentMethod,
    String reference = '',
    String notes = '',
    String payerName = '',
    String payerPhone = '',
    String mpesaDestination = '',
    String paymentDate = '',
    int? resubmitOf,
    List<int>? receiptImageBytes,
    String receiptFileName = 'mpesa_receipt.jpg',
    String receiptContentType = 'image/jpeg',
  }) async {
    final detail = state.detail;
    if (detail == null) return false;
    state = state.copyWith(
      settling: true,
      clearError: true,
      queuedForApproval: false,
    );
    final result = await _api.receiveWalletPayment(
      customerId: detail.id,
      amount: amount,
      paymentMethod: paymentMethod,
      reference: reference,
      notes: notes,
      payerName: payerName,
      payerPhone: payerPhone,
      mpesaDestination: mpesaDestination,
      paymentDate: paymentDate,
      resubmitOf: resubmitOf,
      receiptImageBytes: receiptImageBytes,
      receiptFileName: receiptFileName,
      receiptContentType: receiptContentType,
      idempotencyKey: _ids.next(),
    );
    if (result.isFailure) {
      final f = result as Failure;
      state = state.copyWith(settling: false, error: f.error.toString());
      return false;
    }
    final payment = result.getOrThrow();
    await load(detail.id);
    state = state.copyWith(
      settling: false,
      queuedForApproval: payment.pendingApproval,
    );
    return true;
  }
}

final customerDetailProvider = StateNotifierProvider.autoDispose
    .family<CustomerDetailController, CustomerDetailState, int>((ref, id) {
      final controller = CustomerDetailController(
        ref.watch(customersApiProvider),
        ClientUuid(),
      );
      // ignore: discarded_futures
      controller.load(id);
      return controller;
    });

bool canSettleCustomerDebt({
  required AuthState auth,
  required CustomersModuleSettings settings,
  required double debtAmount,
}) {
  final perms = auth.session?.permissions;
  if (perms == null || !perms.canUpdateDebtManagement) return false;
  if (debtAmount <= 0) return false;
  return settings.canSettleDebt(hasUpdatePermission: true);
}
