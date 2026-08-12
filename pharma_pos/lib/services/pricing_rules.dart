import '../models/models.dart';

/// Near-expiry helpers for the pharmacy POS product picker.
///
/// Expired medicines are never sold (enforced at cart add). Near-expiry is a
/// 90-day window so cashiers can FEFO-sort and favour those lines.
class PricingRules {
  PricingRules._();

  static const nearExpiryDays = 90;

  static bool isExpired(DateTime? expiry, DateTime now) =>
      expiry != null && expiry.isBefore(now);

  static bool isNearExpiry(DateTime? expiry, DateTime now) {
    if (expiry == null) return false;
    if (isExpired(expiry, now)) return false;
    return !expiry.isAfter(now.add(const Duration(days: nearExpiryDays)));
  }

  static bool isNearExpirySellable(Product product, DateTime now) {
    if (product.stockCount <= 0) return false;
    if (product.expired || isExpired(product.expiryDate, now)) return false;
    return isNearExpiry(product.expiryDate, now);
  }
}
