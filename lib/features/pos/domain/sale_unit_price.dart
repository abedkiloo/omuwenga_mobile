/// Sale-line unit price rules — matches web `saleUnitPrice.js` and
/// backend `validate_sale_unit_price_override`.
///
/// - Retail = MRP (default charged amount)
/// - Wholesale = catalog selling price (floor)
/// - Seller may type any amount ≥ wholesale (below or above retail)

String? saleUnitPriceOverrideError({
  required double catalogPrice,
  required double? requestedPrice,
}) {
  if (requestedPrice == null || requestedPrice.isNaN || requestedPrice < 0) {
    return 'Enter a valid unit price.';
  }
  if (catalogPrice.isNaN) {
    return 'Wholesale (selling) price is missing for this item.';
  }
  if (requestedPrice + 1e-9 < catalogPrice) {
    final floor = catalogPrice.toStringAsFixed(
      catalogPrice.truncateToDouble() == catalogPrice ? 0 : 2,
    );
    return 'Unit price cannot be below wholesale ($floor).';
  }
  return null;
}

bool isSaleUnitPriceOverrideAllowed({
  required double catalogPrice,
  required double? requestedPrice,
}) {
  return saleUnitPriceOverrideError(
        catalogPrice: catalogPrice,
        requestedPrice: requestedPrice,
      ) ==
      null;
}

/// Retail (MRP) default charge: prefers [retail], else [wholesale].
double defaultSaleUnitPrice({
  required double wholesale,
  double? retail,
}) {
  if (retail != null && !retail.isNaN && retail > 0) return retail;
  return wholesale;
}
