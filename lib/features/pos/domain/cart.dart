import 'package:flutter/foundation.dart';

import 'product_variant.dart';
import 'sale_unit_price.dart';

@immutable
class CatalogProduct {
  const CatalogProduct({
    required this.id,
    required this.name,
    required this.price,
    this.mrp = 0,
    this.sku,
    this.barcode,
    this.stockQuantity,
    this.unit,
    this.hasVariants = false,
    this.categoryId,
    this.categoryName,
    this.subcategoryId,
    this.subcategoryName,
    this.imageUrl,
    this.imageUrls = const [],
    this.trackStock = true,
    this.isLowStock = false,
    this.hasOutOfStock = false,
    this.newSalePriceUnset = false,
  });

  final int id;
  final String name;

  /// Wholesale (today's selling / catalog) price.
  final double price;

  /// Retail (MRP); 0 when unset.
  final double mrp;
  final String? sku;
  final String? barcode;
  final double? stockQuantity;
  final String? unit;
  final bool hasVariants;
  final int? categoryId;
  final String? categoryName;
  final int? subcategoryId;
  final String? subcategoryName;
  final String? imageUrl;

  /// Product views from API ``photos`` (featured first), 0–4 URLs.
  final List<String> imageUrls;
  final bool trackStock;
  final bool isLowStock;
  final bool hasOutOfStock;

  /// True when a delivery of this product is waiting for a selling price.
  final bool newSalePriceUnset;

  /// Shown on the product row until that delivery has a selling price.
  static const newSalePriceUnsetLabel = 'New sale price has not been set';
  static const pricedStockCanBeSold =
      'You can sell the pieces that already have a price. New sale price has not been set.';

  bool get isUnavailable =>
      !hasVariants && trackStock && (stockQuantity == null || stockQuantity! <= 0);

  factory CatalogProduct.fromJson(Map<String, dynamic> json) {
    double? asDouble(Object? v) {
      if (v == null) return null;
      if (v is num) return v.toDouble();
      return double.tryParse(v.toString());
    }

    int? asInt(Object? v) {
      if (v == null) return null;
      if (v is num) return v.toInt();
      return int.tryParse(v.toString());
    }

    final stock = asDouble(json['stock_quantity']);
    final trackStock = json['track_stock'] != false;
    final apiLow = json['is_low_stock'] == true;
    // Prefer server alert; fall back only when the flag is absent.
    final lowStock = json.containsKey('is_low_stock')
        ? apiLow
        : (trackStock && stock != null && stock > 0 && stock <= 5);

    final featured = json['image_url']?.toString();
    final gallery = <String>[];
    final seen = <String>{};
    void addUrl(String? raw) {
      final value = (raw ?? '').trim();
      if (value.isEmpty || seen.contains(value)) return;
      seen.add(value);
      gallery.add(value);
    }

    final photos = json['photos'];
    if (photos is List) {
      final rows = photos
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      rows.sort((a, b) {
        final feat = (b['is_featured'] == true ? 1 : 0) -
            (a['is_featured'] == true ? 1 : 0);
        if (feat != 0) return feat;
        final slotA = a['slot'];
        final slotB = b['slot'];
        final ai = slotA is num ? slotA.toInt() : int.tryParse('$slotA') ?? 0;
        final bi = slotB is num ? slotB.toInt() : int.tryParse('$slotB') ?? 0;
        return ai.compareTo(bi);
      });
      for (final row in rows.take(4)) {
        addUrl(row['url']?.toString());
      }
    }
    // Legacy single image only when no ProductPhoto rows exist.
    if (gallery.isEmpty) addUrl(featured);

    return CatalogProduct(
      id: (json['id'] as num).toInt(),
      name: (json['name'] ?? '').toString(),
      price: asDouble(json['selling_price'] ?? json['price']) ?? 0,
      mrp: asDouble(json['mrp']) ?? 0,
      sku: json['sku']?.toString(),
      barcode: json['barcode']?.toString(),
      stockQuantity: stock,
      unit: json['unit']?.toString(),
      hasVariants: json['has_variants'] == true,
      categoryId: asInt(json['category']),
      categoryName: json['category_name']?.toString(),
      subcategoryId: asInt(json['subcategory']),
      subcategoryName: json['subcategory_name']?.toString(),
      imageUrl: featured ?? (gallery.isEmpty ? null : gallery.first),
      imageUrls: gallery,
      trackStock: trackStock,
      isLowStock: lowStock,
      hasOutOfStock: json['has_out_of_stock'] == true ||
          (trackStock && !json.containsKey('has_out_of_stock') && stock != null && stock <= 0),
      newSalePriceUnset: json['new_sale_price_unset'] == true,
    );
  }

  /// URLs for the product image lightbox (1–4), featured first.
  List<String> get galleryUrls {
    if (imageUrls.isNotEmpty) return imageUrls;
    final single = (imageUrl ?? '').trim();
    return single.isEmpty ? const [] : [single];
  }
}

/// Stock alert filter for catalog browse (mirrors web Products / POS).
enum CatalogStockFilter {
  all,
  lowStock,
  outOfStock,
}

extension CatalogStockFilterX on CatalogStockFilter {
  String get label => switch (this) {
    CatalogStockFilter.all => 'All stock',
    CatalogStockFilter.lowStock => 'Low stock',
    CatalogStockFilter.outOfStock => 'Out of stock',
  };
}

@immutable
class CartLine {
  /// Creates a cart row. Pass [entryId] to keep a stable id; otherwise a new
  /// unique id is allocated (needed when several rows share the same product).
  CartLine({
    String? entryId,
    required this.productId,
    required this.name,
    required this.unitPrice,
    required this.quantity,
    double? catalogPrice,
    double? retailPrice,
    this.sku,
    this.stockQuantity,
    this.variantId,
    this.variantLabel,
  })  : entryId = entryId ?? allocateCartEntryId(),
        catalogPrice = catalogPrice ?? unitPrice,
        retailPrice = retailPrice ?? unitPrice;

  /// Unique row id for this cart session (not product id).
  ///
  /// Qty/price/remove must use this so editing one Alloy Handles line does not
  /// rewrite every other line with the same [lineKey].
  final String entryId;
  final int productId;
  final String name;
  final String? sku;
  final double unitPrice;

  /// Wholesale (catalog selling) floor for this line.
  final double catalogPrice;

  /// Retail (MRP) preset for this line.
  final double retailPrice;
  final double quantity;
  final double? stockQuantity;
  final int? variantId;
  final String? variantLabel;

  /// Matches web `cartItemKey`: `productId` or `productId-variantId` (merge key).
  String get lineKey =>
      variantId == null ? '$productId' : '$productId-$variantId';

  String get displayName {
    final label = variantLabel?.trim();
    if (label == null || label.isEmpty) return name;
    return '$name · $label';
  }

  double get lineTotal => unitPrice * quantity;

  CartLine copyWith({
    double? quantity,
    double? unitPrice,
    double? catalogPrice,
    double? retailPrice,
  }) {
    return CartLine(
      entryId: entryId,
      productId: productId,
      name: name,
      sku: sku,
      unitPrice: unitPrice ?? this.unitPrice,
      catalogPrice: catalogPrice ?? this.catalogPrice,
      retailPrice: retailPrice ?? this.retailPrice,
      quantity: quantity ?? this.quantity,
      stockQuantity: stockQuantity,
      variantId: variantId,
      variantLabel: variantLabel,
    );
  }
}

int _cartEntrySeq = 0;

/// Allocates a new cart [CartLine.entryId] (monotonic, session-local).
///
/// Returns:
///   Strings like `e-1`, `e-2`, … (no upper bound in practice; resets only in tests).
@visibleForTesting
String allocateCartEntryId() => 'e-${++_cartEntrySeq}';

/// Resets the entry-id sequence (tests only).
@visibleForTesting
void resetCartEntryIdSequence([int value = 0]) {
  _cartEntrySeq = value < 0 ? 0 : value;
}

@immutable
class PosCart {
  const PosCart({
    this.lines = const [],
    this.customerId,
    this.customerName,
    this.taxAmount = 0,
    this.discountAmount = 0,
    this.holdingId,
    this.returnComment,
  });

  final List<CartLine> lines;
  final int? customerId;
  final String? customerName;
  final double taxAmount;
  final double discountAmount;
  final int? holdingId;
  final String? returnComment;

  bool get isEmpty => lines.isEmpty;
  bool get isDirty => lines.isNotEmpty || customerId != null;

  double get subtotal =>
      lines.fold<double>(0, (sum, line) => sum + line.lineTotal);

  double get total {
    final raw = subtotal + taxAmount - discountAmount;
    return raw < 0 ? 0 : raw;
  }

  int get itemCount => lines.fold<int>(0, (sum, l) => sum + l.quantity.round());

  PosCart addProduct(
    CatalogProduct product, {
    ProductVariant? variant,
    double qty = 1,
  }) {
    final variantId = variant?.id;
    final lineKey = variantId == null
        ? '${product.id}'
        : '${product.id}-$variantId';
    final existing = lines.indexWhere((l) => l.lineKey == lineKey);
    if (existing >= 0) {
      final updated = List<CartLine>.from(lines);
      final line = updated[existing];
      updated[existing] = line.copyWith(quantity: line.quantity + qty);
      return copyWith(lines: updated);
    }
    final wholesale = variant?.effectivePrice ?? product.price;
    final retail = defaultSaleUnitPrice(
      wholesale: wholesale,
      retail: variant != null
          ? (variant.effectiveMrp > 0 ? variant.effectiveMrp : null)
          : (product.mrp > 0 ? product.mrp : null),
    );
    return copyWith(
      lines: [
        ...lines,
        CartLine(
          productId: product.id,
          name: product.name,
          sku: variant?.sku ?? product.sku,
          unitPrice: retail,
          catalogPrice: wholesale,
          retailPrice: retail,
          quantity: qty,
          stockQuantity: variant?.stockQuantity ?? product.stockQuantity,
          variantId: variantId,
          variantLabel: variant?.displayLabel,
        ),
      ],
    );
  }

  /// Updates quantity for a single cart row by [entryId] (not [CartLine.lineKey]).
  ///
  /// Args:
  ///   entryId: [CartLine.entryId] of the row to change.
  ///   quantity: New qty; values ≤ 0 remove that row only.
  PosCart updateQuantity(String entryId, double quantity) {
    if (quantity <= 0) return removeLine(entryId);
    final updated = lines
        .map((l) => l.entryId == entryId ? l.copyWith(quantity: quantity) : l)
        .toList();
    return copyWith(lines: updated);
  }

  /// Validates a unit-price change for one cart row.
  ///
  /// Returns an error when [entryId] is missing or [unitPrice] is below the
  /// line's wholesale floor; otherwise null.
  String? tryUpdateUnitPrice(String entryId, double unitPrice) {
    final index = lines.indexWhere((l) => l.entryId == entryId);
    if (index < 0) return 'Item not found in cart.';
    final line = lines[index];
    final error = saleUnitPriceOverrideError(
      catalogPrice: line.catalogPrice,
      requestedPrice: unitPrice,
    );
    if (error != null) return error;
    return null;
  }

  /// Sets unit price on exactly one row ([entryId]); siblings stay unchanged.
  ///
  /// Throws [ArgumentError] when below wholesale or the row is missing.
  PosCart updateUnitPrice(String entryId, double unitPrice) {
    final error = tryUpdateUnitPrice(entryId, unitPrice);
    if (error != null) {
      throw ArgumentError(error);
    }
    final updated = lines
        .map(
          (l) => l.entryId == entryId ? l.copyWith(unitPrice: unitPrice) : l,
        )
        .toList();
    return copyWith(lines: updated);
  }

  /// Backward-compatible: updates the first line for [productId] (no variant).
  PosCart updateQuantityForProduct(int productId, double quantity) {
    final index = lines.indexWhere((l) => l.lineKey == '$productId');
    if (index < 0) return this;
    return updateQuantity(lines[index].entryId, quantity);
  }

  /// Removes a single cart row by [entryId].
  PosCart removeLine(String entryId) {
    return copyWith(lines: lines.where((l) => l.entryId != entryId).toList());
  }

  /// Removes every row whose merge [CartLine.lineKey] is bare [productId].
  PosCart removeProduct(int productId) {
    final key = '$productId';
    return copyWith(lines: lines.where((l) => l.lineKey != key).toList());
  }
  PosCart attachCustomer({required int id, required String name}) {
    return copyWith(customerId: id, customerName: name);
  }

  PosCart clearCustomer() => copyWith(clearCustomer: true);

  PosCart clear() => const PosCart();

  PosCart copyWith({
    List<CartLine>? lines,
    int? customerId,
    String? customerName,
    double? taxAmount,
    double? discountAmount,
    int? holdingId,
    String? returnComment,
    bool clearCustomer = false,
    bool clearHolding = false,
  }) {
    return PosCart(
      lines: lines ?? this.lines,
      customerId: clearCustomer ? null : (customerId ?? this.customerId),
      customerName: clearCustomer ? null : (customerName ?? this.customerName),
      taxAmount: taxAmount ?? this.taxAmount,
      discountAmount: discountAmount ?? this.discountAmount,
      holdingId: clearHolding ? null : (holdingId ?? this.holdingId),
      returnComment: clearHolding ? null : (returnComment ?? this.returnComment),
    );
  }

  List<Map<String, dynamic>> toSaleItemsJson() {
    return [
      for (final line in lines)
        {
          'product_id': line.productId,
          'quantity': line.quantity,
          'unit_price': line.unitPrice,
          if (line.variantId != null) 'variant_id': line.variantId,
        },
    ];
  }
}
