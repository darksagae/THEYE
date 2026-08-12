import '../models/models.dart';
import 'pricing_rules.dart';

/// Salesperson filters on the POS product picker.
enum PosProductFilter { all, nearExpiry, favorites, topSelling }

/// Pure filter/sort helpers so FEFO-aware POS lists stay testable without UI.
class PosCatalogFilters {
  PosCatalogFilters._();

  static bool isNearExpirySellable(Product product, DateTime now) {
    if (product.stockCount <= 0) return false;
    if (product.expired) return false;
    return PricingRules.isNearExpiry(product.expiryDate, now);
  }

  /// Apply the active filter. Near-expiry sorts FEFO (soonest first). Top
  /// sellers sort by historical units sold. Favourites keep the search order.
  static List<Product> apply({
    required List<Product> products,
    required PosProductFilter filter,
    required Set<int> favoriteIds,
    required Map<int, double> soldQtyByProduct,
    required DateTime now,
  }) {
    switch (filter) {
      case PosProductFilter.all:
        return List<Product>.of(products);
      case PosProductFilter.nearExpiry:
        final list = products
            .where((p) => isNearExpirySellable(p, now))
            .toList();
        list.sort((a, b) {
          final ae = a.expiryDate;
          final be = b.expiryDate;
          if (ae == null && be == null) return a.name.compareTo(b.name);
          if (ae == null) return 1;
          if (be == null) return -1;
          final byDate = ae.compareTo(be);
          return byDate != 0 ? byDate : a.name.compareTo(b.name);
        });
        return list;
      case PosProductFilter.favorites:
        return products.where((p) => favoriteIds.contains(p.id)).toList();
      case PosProductFilter.topSelling:
        final list = products
            .where((p) => (soldQtyByProduct[p.id] ?? 0) > 0)
            .toList();
        list.sort((a, b) {
          final sold = (soldQtyByProduct[b.id] ?? 0).compareTo(
            soldQtyByProduct[a.id] ?? 0,
          );
          return sold != 0 ? sold : a.name.compareTo(b.name);
        });
        return list;
    }
  }

  static String expiryLabel(DateTime? expiry, DateTime now) {
    if (expiry == null) return '';
    final days = expiry
        .difference(DateTime(now.year, now.month, now.day))
        .inDays;
    if (PricingRules.isExpired(expiry, now)) return 'EXPIRED';
    if (days <= 0) return 'Expires today';
    if (days == 1) return 'Expires tomorrow';
    return 'Exp ${days}d · ${_fmt(expiry)}';
  }

  static String _fmt(DateTime d) {
    final dd = d.day.toString().padLeft(2, '0');
    final mm = d.month.toString().padLeft(2, '0');
    return '$dd/$mm/${d.year}';
  }
}
