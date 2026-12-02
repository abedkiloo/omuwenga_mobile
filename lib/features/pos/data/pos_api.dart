import 'dart:convert';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_error_message.dart';
import '../../../core/result/result.dart';
import '../domain/cart.dart';
import '../domain/payment.dart';
import '../domain/product_variant.dart';

class SaleReceipt {
  const SaleReceipt({
    required this.id,
    required this.saleNumber,
    required this.total,
    required this.paymentMethod,
    required this.amountPaid,
    required this.change,
    required this.items,
    this.customerName,
    this.subtotal,
    this.taxAmount = 0,
    this.taxRate = 0,
    this.discountAmount = 0,
    this.deliveryCost = 0,
    this.paymentReference,
    this.mpesaDestination = '',
    this.paymentMethodLabel = '',
    this.createdAt,
    this.servedByName,
    this.queuedOffline = false,
    this.pendingApproval = false,
    this.message,
  });

  final int? id;
  final String saleNumber;
  final double total;
  final String paymentMethod;
  final double amountPaid;
  final double change;
  final List<CartLine> items;
  final String? customerName;
  final double? subtotal;
  final double taxAmount;
  final double taxRate;
  final double discountAmount;
  final double deliveryCost;
  final String? paymentReference;
  final String mpesaDestination;
  final String paymentMethodLabel;
  final DateTime? createdAt;
  final String? servedByName;
  final bool queuedOffline;
  final bool pendingApproval;
  final String? message;

  factory SaleReceipt.fromJson(Map<String, dynamic> json) {
    double asDouble(Object? v) {
      if (v is num) return v.toDouble();
      return double.tryParse(v?.toString() ?? '') ?? 0;
    }

    final rawItems = json['items'];
    final items = <CartLine>[];
    if (rawItems is List) {
      for (final item in rawItems) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final variantParts =
            [
                  map['size_name'],
                  map['color_name'],
                  map['variant_name'],
                  map['variant_label'],
                  map['variant_display'],
                ]
                .where(
                  (value) =>
                      value != null && value.toString().trim().isNotEmpty,
                )
                .map((value) => value.toString().trim())
                .toList();
        items.add(
          CartLine(
            productId: (map['product_id'] as num?)?.toInt() ?? 0,
            name: (map['product_name'] ?? map['name'] ?? 'Item').toString(),
            sku: (map['product_sku'] ?? map['variant_sku'] ?? map['sku'])
                ?.toString(),
            unitPrice: asDouble(map['unit_price']),
            quantity: asDouble(map['quantity']),
            variantLabel: variantParts.isEmpty
                ? null
                : variantParts.join(' · '),
          ),
        );
      }
    }

    return SaleReceipt(
      id: (json['id'] as num?)?.toInt(),
      saleNumber: (json['sale_number'] ?? json['id'] ?? '').toString(),
      total: asDouble(json['total']),
      paymentMethod: (json['payment_method'] ?? '').toString(),
      amountPaid: asDouble(json['amount_paid']),
      change: asDouble(json['change']),
      items: items,
      customerName: json['customer_name']?.toString(),
      subtotal: json.containsKey('subtotal')
          ? asDouble(json['subtotal'])
          : null,
      taxAmount: asDouble(json['tax_amount']),
      taxRate: asDouble(json['tax_rate']),
      discountAmount: asDouble(json['discount_amount']),
      deliveryCost: asDouble(json['delivery_cost']),
      paymentReference: json['payment_reference']?.toString(),
      mpesaDestination: (json['mpesa_destination'] ?? '').toString(),
      paymentMethodLabel: (json['payment_method_label'] ?? '').toString(),
      createdAt: DateTime.tryParse(
        (json['occurred_at'] ?? json['created_at'] ?? '').toString(),
      ),
      servedByName: () {
        final served = json['served_by_name']?.toString().trim() ?? '';
        if (served.isNotEmpty) return served;
        final cashier = json['cashier_name']?.toString().trim() ?? '';
        return cashier.isEmpty ? null : cashier;
      }(),
      pendingApproval: json['status']?.toString() == 'pending_approval',
      message: json['message']?.toString(),
    );
  }
}

/// One page from `GET /products/` (DRF page-number pagination).
class CatalogProductPage {
  const CatalogProductPage({
    required this.results,
    required this.count,
    required this.page,
    required this.pageSize,
    required this.hasNext,
  });

  final List<CatalogProduct> results;
  final int count;
  final int page;
  final int pageSize;
  final bool hasNext;
}

class ProductCategory {
  const ProductCategory({
    required this.id,
    required this.name,
    this.productCount = 0,
    this.parentId,
    this.isActive = true,
  });

  final int id;
  final String name;
  final int productCount;
  final int? parentId;
  final bool isActive;

  factory ProductCategory.fromJson(Map<String, dynamic> json) {
    return ProductCategory(
      id: (json['id'] as num).toInt(),
      name: (json['name'] ?? '').toString(),
      productCount:
          (json['product_count'] as num?)?.toInt() ??
          (json['linked_product_count'] as num?)?.toInt() ??
          0,
      parentId: (json['parent'] as num?)?.toInt(),
      isActive: json['is_active'] != false,
    );
  }
}

class PosApi {
  PosApi(this._client);

  final ApiClient _client;

  /// Paginated catalog browse / filter. Backend default page size is 10.
  Future<Result<CatalogProductPage>> listProducts({
    String search = '',
    int page = 1,
    int pageSize = 10,
    int? categoryId,
    int? subcategoryId,
    CatalogStockFilter stockFilter = CatalogStockFilter.all,
  }) async {
    final params = <String, String>{
      'page': '$page',
      'page_size': '$pageSize',
      'is_active': 'true',
    };
    final q = search.trim();
    if (q.isNotEmpty) params['search'] = q;
    if (subcategoryId != null) {
      params['subcategory'] = '$subcategoryId';
    } else if (categoryId != null) {
      params['category'] = '$categoryId';
    }
    switch (stockFilter) {
      case CatalogStockFilter.lowStock:
        params['low_stock'] = 'true';
      case CatalogStockFilter.outOfStock:
        params['out_of_stock'] = 'true';
      case CatalogStockFilter.all:
        break;
    }

    final query = params.entries
        .map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
        )
        .join('&');
    final response = await _client.get('products/?$query');
    if (response.isFailure) {
      final f = response as Failure;
      return Failure(f.error, f.stackTrace);
    }
    final res = response.getOrThrow();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      return Failure(PosApiException(_safeError(res.body)));
    }
    return Success(_parseCatalogPage(res.body, page: page, pageSize: pageSize));
  }

  /// Abandon a draft holding so it is cancelled (not left in history).
  ///
  /// Mirrors web `salesAPI.cancelHolding`. Call when clearing or leaving a
  /// cart that still has [holdingId], unless the cart was returned for
  /// correction (keep that holding until checkout).
  ///
  /// Args:
  ///   holdingId: Positive sale primary key in `holding` status.
  ///
  /// Returns:
  ///   [Success] on 2xx; [Failure] with a safe message otherwise.
  Future<Result<void>> cancelHolding(int holdingId) async {
    final response = await _client.post('sales/$holdingId/cancel-holding/');
    if (response.isFailure) {
      final f = response as Failure;
      return Failure(f.error, f.stackTrace);
    }
    final res = response.getOrThrow();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      return Failure(PosApiException(_safeError(res.body)));
    }
    return const Success(null);
  }

  /// Open holding for this user; returned-for-correction carts are preferred.
  Future<Result<Map<String, dynamic>?>> fetchActiveHolding() async {
    final response = await _client.get('sales/active-holding/');
    if (response.isFailure) {
      final f = response as Failure;
      return Failure(f.error, f.stackTrace);
    }
    final res = response.getOrThrow();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      return Failure(PosApiException(_safeError(res.body)));
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! Map) return const Success(null);
    final holding = decoded['holding'];
    if (holding is! Map) return const Success(null);
    return Success(Map<String, dynamic>.from(holding));
  }

  /// Active top-level categories for POS chips (`GET /products/categories/`).
  Future<Result<List<ProductCategory>>> listCategories() async {
    final response = await _client.get('products/categories/?is_active=true');
    if (response.isFailure) {
      final f = response as Failure;
      return Failure(f.error, f.stackTrace);
    }
    final res = response.getOrThrow();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      return Failure(PosApiException(_safeError(res.body)));
    }
    final decoded = jsonDecode(res.body);
    final rows = <Map<String, dynamic>>[];
    if (decoded is List) {
      for (final item in decoded) {
        if (item is Map) rows.add(Map<String, dynamic>.from(item));
      }
    } else if (decoded is Map && decoded['results'] is List) {
      for (final item in decoded['results'] as List) {
        if (item is Map) rows.add(Map<String, dynamic>.from(item));
      }
    }
    // Keep parents and children — POS shows top-level chips + subcategory row.
    return Success([
      for (final row in rows) ProductCategory.fromJson(row),
    ].where((c) => c.isActive).toList());
  }

  /// Quick POS search (`GET /products/search/?q=`). Prefer [listProducts] when
  /// you need pagination; this stays for barcode/short lookups.
  Future<Result<List<CatalogProduct>>> searchProducts(
    String query, {
    int limit = 20,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const Success([]);
    final response = await _client.get(
      'products/search/?q=${Uri.encodeQueryComponent(q)}&limit=$limit',
    );
    if (response.isFailure) {
      final f = response as Failure;
      return Failure(f.error, f.stackTrace);
    }
    final res = response.getOrThrow();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      return Failure(PosApiException(_safeError(res.body)));
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! List) return const Success([]);
    return Success([
      for (final item in decoded)
        if (item is Map)
          CatalogProduct.fromJson(Map<String, dynamic>.from(item)),
    ]);
  }

  static CatalogProductPage _parseCatalogPage(
    String body, {
    required int page,
    required int pageSize,
  }) {
    final decoded = jsonDecode(body);
    if (decoded is List) {
      final results = [
        for (final item in decoded)
          if (item is Map)
            CatalogProduct.fromJson(Map<String, dynamic>.from(item)),
      ];
      return CatalogProductPage(
        results: results,
        count: results.length,
        page: page,
        pageSize: pageSize,
        hasNext: false,
      );
    }
    if (decoded is! Map) {
      return const CatalogProductPage(
        results: [],
        count: 0,
        page: 1,
        pageSize: 10,
        hasNext: false,
      );
    }
    final map = Map<String, dynamic>.from(decoded);
    final raw = map['results'];
    final results = <CatalogProduct>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          results.add(CatalogProduct.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    final count = (map['count'] as num?)?.toInt() ?? results.length;
    final hasNext = map['next'] != null;
    return CatalogProductPage(
      results: results,
      count: count,
      page: page,
      pageSize: pageSize,
      hasNext: hasNext,
    );
  }

  /// Active sizes for one product, including a size that still has no stock.
  ///
  /// Requests up to 200 rows, the API page cap, so a newly added size is not
  /// dropped by the default page of 10.
  ///
  /// [productId] is the parent product, 1–2^31-1.
  /// Returns the active rows, at most 200. A failed response is a [Failure].
  Future<Result<List<ProductVariant>>> fetchVariants(int productId) async {
    final response = await _client.get(
      'products/variants/?product=$productId&is_active=true&page_size=200',
    );
    if (response.isFailure) {
      final f = response as Failure;
      return Failure(f.error, f.stackTrace);
    }
    final res = response.getOrThrow();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      return Failure(PosApiException(_safeError(res.body)));
    }
    final decoded = jsonDecode(res.body);
    final rows = <Map<String, dynamic>>[];
    if (decoded is List) {
      for (final item in decoded) {
        if (item is Map) rows.add(Map<String, dynamic>.from(item));
      }
    } else if (decoded is Map) {
      final results = decoded['results'];
      if (results is List) {
        for (final item in results) {
          if (item is Map) rows.add(Map<String, dynamic>.from(item));
        }
      }
    }
    return Success(
      [
        for (final row in rows) ProductVariant.fromJson(row),
      ].where((v) => v.isActive).toList(),
    );
  }

  Future<Result<PosSettings>> loadSettings() async {
    try {
      Map<String, dynamic>? sales;
      Map<String, dynamic>? store;

      final salesRes = await _client.get('settings/sales/');
      if (salesRes.isSuccess) {
        final r = salesRes.getOrThrow();
        if (r.statusCode >= 200 && r.statusCode < 300) {
          final d = jsonDecode(r.body);
          if (d is Map) sales = Map<String, dynamic>.from(d);
        }
      }

      final storeRes = await _client.get('settings/store-settings/');
      if (storeRes.isSuccess) {
        final r = storeRes.getOrThrow();
        if (r.statusCode >= 200 && r.statusCode < 300) {
          final d = jsonDecode(r.body);
          if (d is Map) store = Map<String, dynamic>.from(d);
        }
      }

      return Success(
        PosSettings.fromApis(
          sales: sales,
          store: store,
          apiBaseUrl: _client.baseUrl,
        ),
      );
    } on Object catch (e, st) {
      return Failure(e, st);
    }
  }

  Future<Result<SaleReceipt>> createSale({
    required PosCart cart,
    required CheckoutDraft draft,
    required String idempotencyKey,
  }) async {
    if (cart.holdingId != null) {
      final saved = await _saveHolding(cart);
      if (saved.isFailure) {
        final f = saved as Failure;
        return Failure(f.error, f.stackTrace);
      }
      return _checkoutHolding(
        holdingId: cart.holdingId!,
        draft: draft,
        idempotencyKey: idempotencyKey,
      );
    }
    final body = posSaleRequestBody(cart: cart, draft: draft);
    final receiptBytes = draft.paymentReceiptBytes;
    final response;
    if (receiptBytes != null && receiptBytes.isNotEmpty) {
      final fields = <String, String>{
        for (final entry in body.entries)
          if (entry.key != 'items')
            entry.key: entry.value is bool || entry.value is num
                ? entry.value.toString()
                : entry.value?.toString() ?? '',
        'items': jsonEncode(body['items']),
      };
      response = await _client.postMultipart(
        'sales/',
        fields: fields,
        fileField: 'payment_receipt_image',
        fileBytes: receiptBytes,
        fileName: draft.paymentReceiptFileName,
        contentType: draft.paymentReceiptContentType,
        idempotencyKey: idempotencyKey,
      );
    } else {
      response = await _client.post(
        'sales/',
        body: body,
        idempotencyKey: idempotencyKey,
      );
    }
    if (response.isFailure) {
      final f = response as Failure;
      return Failure(f.error, f.stackTrace);
    }
    final res = response.getOrThrow();
    if (res.statusCode == 400 || res.statusCode == 422) {
      return Failure(PosApiException(_safeError(res.body)));
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      return Failure(PosApiException(_safeError(res.body)));
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! Map) {
      return Failure(PosApiException('Unexpected sale response.'));
    }
    return Success(SaleReceipt.fromJson(Map<String, dynamic>.from(decoded)));
  }

  Future<Result<void>> _saveHolding(PosCart cart) async {
    final response = await _client.post(
      'sales/holding/',
      body: {
        'holding_id': cart.holdingId,
        'items': cart.toSaleItemsJson(),
        'tax_amount': cart.taxAmount,
        'discount_amount': cart.discountAmount,
        'client_channel': 'mobile',
        if (cart.customerId != null) 'customer_id': cart.customerId,
      },
    );
    if (response.isFailure) {
      final f = response as Failure;
      return Failure(f.error, f.stackTrace);
    }
    final res = response.getOrThrow();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      return Failure(PosApiException(_safeError(res.body)));
    }
    return const Success(null);
  }

  Future<Result<SaleReceipt>> _checkoutHolding({
    required int holdingId,
    required CheckoutDraft draft,
    required String idempotencyKey,
  }) async {
    final payLater = draft.paymentOnAccount && draft.amountPaid <= 0;
    final method = payLater ? 'on_account' : draft.method.apiValue;
    final checkoutBody = <String, dynamic>{
      'payment_method': method,
      'amount_paid': draft.amountPaid,
      'allow_partial_payment': draft.paymentOnAccount && draft.amountPaid >= 0,
      'excess_payment_choice': 'change',
      'client_channel': 'mobile',
      'pos_surface': 'mobile',
      if (!payLater &&
          draft.method.requiresReference &&
          draft.paymentReference.trim().isNotEmpty)
        'payment_reference': draft.paymentReference.trim(),
      if (!payLater &&
          draft.method == PosPaymentMethod.mpesa &&
          draft.amountPaid > 0 &&
          draft.mpesaDestination.trim().isNotEmpty)
        'mpesa_destination': draft.mpesaDestination.trim().toLowerCase(),
    };
    final receiptBytes = draft.paymentReceiptBytes;
    final response;
    if (receiptBytes != null && receiptBytes.isNotEmpty) {
      response = await _client.postMultipart(
        'sales/$holdingId/checkout/',
        fields: {
          for (final entry in checkoutBody.entries)
            entry.key: entry.value is bool || entry.value is num
                ? entry.value.toString()
                : entry.value?.toString() ?? '',
        },
        fileField: 'payment_receipt_image',
        fileBytes: receiptBytes,
        fileName: draft.paymentReceiptFileName,
        contentType: draft.paymentReceiptContentType,
        idempotencyKey: idempotencyKey,
      );
    } else {
      response = await _client.post(
        'sales/$holdingId/checkout/',
        body: checkoutBody,
        idempotencyKey: idempotencyKey,
      );
    }
    if (response.isFailure) {
      final f = response as Failure;
      return Failure(f.error, f.stackTrace);
    }
    final res = response.getOrThrow();
    if (res.statusCode == 400 || res.statusCode == 422) {
      return Failure(PosApiException(_safeError(res.body)));
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      return Failure(PosApiException(_safeError(res.body)));
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! Map) {
      return Failure(PosApiException('Unexpected sale response.'));
    }
    return Success(SaleReceipt.fromJson(Map<String, dynamic>.from(decoded)));
  }

  static String _safeError(String body) => apiErrorMessage(
    body,
    fallback: 'Could not complete sale. Please try again.',
  );
}

class PosApiException implements Exception {
  PosApiException(this.message);
  final String message;

  @override
  String toString() => message;
}
