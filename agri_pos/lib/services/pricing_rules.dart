import '../models/models.dart';

/// Sell-price / expiry gate for Agri POS cart lines.
///
/// Master data keeps retail, floor ([Product.limitPrice]) and weighted-average
/// cost. Default cart line price is retail. At the till a salesperson may move
/// the unit price up or down per line, but never below the floor — except:
/// - near-expiry stock with an authenticated manager markdown
/// - expired stock with an authenticated manager override
class PricingRules {
  PricingRules._();

  static const nearExpiryDays = 60;

  static const expiredSafetyWarning =
      'This override is NOT a safety approval. Expired agricultural inputs '
      'may be hazardous or ineffective. The manager and customer accept '
      'responsibility for proceeding.';

  static bool isExpired(DateTime? expiry, DateTime now) =>
      expiry != null && expiry.isBefore(now);

  static bool isNearExpiry(DateTime? expiry, DateTime now) {
    if (expiry == null) return false;
    if (isExpired(expiry, now)) return false;
    return !expiry.isAfter(now.add(const Duration(days: nearExpiryDays)));
  }

  /// Decide whether [unitPrice] may be charged for the stock class represented
  /// by [stockClass] on [product].
  static PriceDecision evaluate({
    required Product product,
    required double unitPrice,
    required SellStockClass stockClass,
    required DateTime now,
    SaleOverrideKind alreadyApproved = SaleOverrideKind.none,
  }) {
    if (unitPrice < 0) {
      return const PriceDecision.blocked('Price cannot be negative');
    }
    if (stockClass == SellStockClass.expired) {
      if (alreadyApproved == SaleOverrideKind.expiredOverride) {
        return PriceDecision.allow(SaleOverrideKind.expiredOverride);
      }
      return const PriceDecision.needsManager(
        SaleOverrideKind.expiredOverride,
        'Expired stock requires an authenticated manager override and reason.',
      );
    }
    if (unitPrice + 0.0001 >= product.retailPrice) {
      return const PriceDecision.allow(SaleOverrideKind.none);
    }
    if (unitPrice + 0.0001 >= product.limitPrice) {
      return const PriceDecision.allow(SaleOverrideKind.none);
    }
    // Below floor.
    if (stockClass == SellStockClass.nearExpiry) {
      if (alreadyApproved == SaleOverrideKind.nearExpiryMarkdown) {
        return PriceDecision.allow(SaleOverrideKind.nearExpiryMarkdown);
      }
      return const PriceDecision.needsManager(
        SaleOverrideKind.nearExpiryMarkdown,
        'Below-floor price on near-expiry stock needs manager-approved markdown.',
      );
    }
    return PriceDecision.blocked(
      'Cannot sell below the floor of ${product.limitPrice.toStringAsFixed(0)} '
      'without near-expiry manager markdown.',
    );
  }

  static SellStockClass classifyLot(DateTime? expiry, DateTime now) {
    if (isExpired(expiry, now)) return SellStockClass.expired;
    if (isNearExpiry(expiry, now)) return SellStockClass.nearExpiry;
    return SellStockClass.fresh;
  }
}

enum SellStockClass { fresh, nearExpiry, expired }

class PriceDecision {
  final bool allowed;
  final bool needsManager;
  final SaleOverrideKind overrideKind;
  final String message;

  const PriceDecision._({
    required this.allowed,
    required this.needsManager,
    required this.overrideKind,
    required this.message,
  });

  const PriceDecision.allow(SaleOverrideKind kind)
    : this._(
        allowed: true,
        needsManager: false,
        overrideKind: kind,
        message: '',
      );

  const PriceDecision.needsManager(SaleOverrideKind kind, String message)
    : this._(
        allowed: false,
        needsManager: true,
        overrideKind: kind,
        message: message,
      );

  const PriceDecision.blocked(String message)
    : this._(
        allowed: false,
        needsManager: false,
        overrideKind: SaleOverrideKind.none,
        message: message,
      );
}
