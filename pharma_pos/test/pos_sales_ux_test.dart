import 'package:flutter_test/flutter_test.dart';
import 'package:pharma_pos/models/models.dart';
import 'package:pharma_pos/services/pos_catalog_filters.dart';
import 'package:pharma_pos/services/pos_favorites.dart';
import 'package:pharma_pos/services/pricing_rules.dart';
import 'package:shared_preferences/shared_preferences.dart';

Product _product({
  required int id,
  required String name,
  double retail = 6000,
  double floor = 5000,
  double stock = 10,
  DateTime? expiry,
}) {
  return Product(
    id: id,
    name: name,
    buyingCost: 4000,
    limitPrice: floor,
    retailPrice: retail,
    stockCount: stock,
    expiryDate: expiry,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PricingRules near-expiry', () {
    final now = DateTime.utc(2026, 8, 8, 12);

    test('marks stock inside the 90-day window', () {
      expect(
        PricingRules.isNearExpiry(now.add(const Duration(days: 30)), now),
        isTrue,
      );
      expect(
        PricingRules.isNearExpiry(now.add(const Duration(days: 120)), now),
        isFalse,
      );
      expect(
        PricingRules.isExpired(now.subtract(const Duration(days: 1)), now),
        isTrue,
      );
    });
  });

  group('PosCatalogFilters', () {
    final now = DateTime.utc(2026, 8, 8, 12);
    late List<Product> products;

    setUp(() {
      products = [
        _product(
          id: 1,
          name: 'Near A',
          expiry: now.add(const Duration(days: 10)),
        ),
        _product(
          id: 2,
          name: 'Near B',
          expiry: now.add(const Duration(days: 5)),
        ),
        _product(
          id: 3,
          name: 'Fresh',
          expiry: now.add(const Duration(days: 120)),
        ),
        _product(
          id: 4,
          name: 'Expired',
          expiry: now.subtract(const Duration(days: 2)),
        ),
        _product(id: 5, name: 'Out', stock: 0),
      ];
    });

    test('near-expiry sorts FEFO and skips expired/out-of-stock', () {
      final filtered = PosCatalogFilters.apply(
        products: products,
        filter: PosProductFilter.nearExpiry,
        favoriteIds: {},
        soldQtyByProduct: {},
        now: now,
      );
      expect(filtered.map((p) => p.name).toList(), ['Near B', 'Near A']);
    });

    test('favorites and top-selling filters', () {
      final favorites = PosCatalogFilters.apply(
        products: products,
        filter: PosProductFilter.favorites,
        favoriteIds: {3, 1},
        soldQtyByProduct: {},
        now: now,
      );
      expect(favorites.map((p) => p.id).toList(), [1, 3]);

      final top = PosCatalogFilters.apply(
        products: products,
        filter: PosProductFilter.topSelling,
        favoriteIds: {},
        soldQtyByProduct: {3: 5, 1: 12, 2: 0},
        now: now,
      );
      expect(top.map((p) => p.id).toList(), [1, 3]);
    });
  });

  group('PosFavorites', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('toggles and persists per username', () async {
      expect(await PosFavorites.toggle('alice', 7), isTrue);
      expect(await PosFavorites.load('alice'), {7});
      expect(await PosFavorites.toggle('alice', 7), isFalse);
      expect(await PosFavorites.load('alice'), isEmpty);
      expect(await PosFavorites.load('bob'), isEmpty);
    });
  });
}
