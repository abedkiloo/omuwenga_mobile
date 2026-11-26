/// Body for recording one stock delivery from the phone.
///
/// [productId] is 1 or greater. [quantity] is at least 1.
/// [newPrice] stays true until the person chooses the current price.
/// [sellingPrice] and [mrp] are optional money strings, at most 12 characters.
/// [variantId] is the size and colour, required for a product that has them.
/// [rejectedChangeId] is a purchase an admin sent back, 1 or more.
/// When it is set, the body includes a correction reason.
///
/// Returns the purchase body. An empty new selling price is left off the body
/// so those pieces cannot be sold until a price is saved.
Map<String, dynamic> deliveryWriteBody({
  required int productId,
  required int quantity,
  required bool newPrice,
  String sellingPrice = '',
  String mrp = '',
  int? variantId,
  int? rejectedChangeId,
}) {
  final body = <String, dynamic>{
    'product_id': productId,
    'quantity': quantity < 1 ? 1 : quantity,
    'price_mode': newPrice ? 'new' : 'old',
  };
  if (variantId != null && variantId > 0) body['variant_id'] = variantId;
  final sell = sellingPrice.trim();
  final marked = mrp.trim();
  if (newPrice && sell.isNotEmpty) body['unit_sell_price'] = sell;
  if (newPrice && marked.isNotEmpty) body['unit_mrp'] = marked;
  if (rejectedChangeId != null && rejectedChangeId > 0) {
    body['rejected_change_id'] = rejectedChangeId;
    body['reason'] = 'Corrected the purchase that was sent back';
  }
  return body;
}

/// A stock purchase an admin sent back to the person who keyed it in.
///
/// [id] is the pending change, 1 or more. [reason] is the admin's words,
/// at most 500 characters. [productId] and [quantity] are at least 1.
class ReturnedPurchase {
  const ReturnedPurchase({
    required this.id,
    required this.name,
    required this.reason,
    required this.productId,
    required this.quantity,
    this.variantId,
    this.newPrice = true,
    this.sellingPrice = '',
    this.mrp = '',
  });

  final int id;
  final String name;
  final String reason;
  final int productId;
  final int quantity;
  final int? variantId;
  final bool newPrice;
  final String sellingPrice;
  final String mrp;

  /// Reads one row from my submissions. Returns null when the product id is missing.
  static ReturnedPurchase? fromJson(Map<String, dynamic> json) {
    final payload = json['apply_payload'];
    final body = payload is Map ? Map<String, dynamic>.from(payload) : const {};
    final productId = int.tryParse('${body['product_id'] ?? ''}') ?? 0;
    if (productId < 1) return null;
    final variant = int.tryParse('${body['variant_id'] ?? ''}');
    final quantity = int.tryParse('${body['quantity'] ?? ''}') ?? 1;
    final reason = (json['rejection_reason'] ?? '').toString().trim();
    return ReturnedPurchase(
      id: int.tryParse('${json['id']}') ?? 0,
      name: (json['entity_repr'] ?? 'Stock purchase').toString(),
      reason: reason.isEmpty ? 'Sent back for correction.' : reason,
      productId: productId,
      quantity: quantity < 1 ? 1 : quantity,
      variantId: variant != null && variant > 0 ? variant : null,
      newPrice: body['price_mode'] != 'old',
      sellingPrice: (body['unit_sell_price'] ?? '').toString(),
      mrp: (body['unit_mrp'] ?? '').toString(),
    );
  }
}

/// Words shown before a delivery is saved.
///
/// [variantStock] is the count already on that size, 0–1000000.
/// Null means the product has no size. A count of 0 says this delivery
/// is the first stock for that size.
///
/// Returns one short sentence. Does not change stock.
String deliveryConfirmDescription({int? variantStock}) {
  if (variantStock != null && variantStock <= 0) {
    return 'This size has no stock yet. Confirm to record these pieces as its first stock.';
  }
  return 'Check what you entered, then save.';
}
