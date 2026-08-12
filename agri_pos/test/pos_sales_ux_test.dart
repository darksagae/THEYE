import 'dart:convert';
import 'dart:io';

import 'package:agri_pos/config/pos_config.dart';
import 'package:agri_pos/config/theye_storage.dart';
import 'package:agri_pos/models/models.dart';
import 'package:agri_pos/services/pos_catalog_filters.dart';
import 'package:agri_pos/services/pos_favorites.dart';
import 'package:agri_pos/services/pricing_rules.dart';
import 'package:agri_pos/services/receipt_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Product _product({
  required int id,
  required String name,
  double retail = 6000,
  double floor = 5000,
  double stock = 10,
  DateTime? expiry,
  double unexpired = 10,
  double expired = 0,
}) {
  return Product(
    id: id,
    name: name,
    buyingCost: 4000,
    limitPrice: floor,
    retailPrice: retail,
    stockCount: stock,
    expiryDate: expiry,
    unexpiredStock: unexpired,
    expiredStock: expired,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PricingRules line price customization', () {
    final now = DateTime.utc(2026, 8, 8, 12);
    final product = _product(id: 1, name: 'Dodo Force');

    test('default cart line uses retail price', () {
      final line = CartItem(product, 1);
      expect(line.unitPrice, product.retailPrice);
    });

    test('allows raising and lowering down to the floor', () {
      expect(
        PricingRules.evaluate(
          product: product,
          unitPrice: 7500,
          stockClass: SellStockClass.fresh,
          now: now,
        ).allowed,
        isTrue,
      );
      expect(
        PricingRules.evaluate(
          product: product,
          unitPrice: 5000,
          stockClass: SellStockClass.fresh,
          now: now,
        ).allowed,
        isTrue,
      );
      expect(
        PricingRules.evaluate(
          product: product,
          unitPrice: 5500,
          stockClass: SellStockClass.fresh,
          now: now,
        ).allowed,
        isTrue,
      );
    });

    test('blocks below-floor without near-expiry manager path', () {
      final blocked = PricingRules.evaluate(
        product: product,
        unitPrice: 4500,
        stockClass: SellStockClass.fresh,
        now: now,
      );
      expect(blocked.allowed, isFalse);
      expect(blocked.needsManager, isFalse);

      final markdown = PricingRules.evaluate(
        product: product,
        unitPrice: 4500,
        stockClass: SellStockClass.nearExpiry,
        now: now,
      );
      expect(markdown.needsManager, isTrue);
      expect(markdown.overrideKind, SaleOverrideKind.nearExpiryMarkdown);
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
          name: 'Expired only',
          expiry: now.subtract(const Duration(days: 2)),
          stock: 4,
          unexpired: 0,
          expired: 4,
        ),
        _product(id: 5, name: 'Favourite only', expiry: null),
      ];
    });

    test('near-expiry filter is FEFO ordered with clear date labels', () {
      final filtered = PosCatalogFilters.apply(
        products: products,
        filter: PosProductFilter.nearExpiry,
        favoriteIds: const {},
        soldQtyByProduct: const {},
        now: now,
      );
      expect(filtered.map((p) => p.id), [2, 1]);
      expect(
        PosCatalogFilters.expiryLabel(filtered.first.expiryDate, now),
        contains('Exp 5d'),
      );
      expect(
        PosCatalogFilters.expiryLabel(filtered.first.expiryDate, now),
        contains('13/08/2026'),
      );
    });

    test('favorites and top-selling filters', () {
      final favorites = PosCatalogFilters.apply(
        products: products,
        filter: PosProductFilter.favorites,
        favoriteIds: {5, 2},
        soldQtyByProduct: const {},
        now: now,
      );
      expect(favorites.map((p) => p.id).toSet(), {5, 2});

      final top = PosCatalogFilters.apply(
        products: products,
        filter: PosProductFilter.topSelling,
        favoriteIds: const {},
        soldQtyByProduct: const {3: 40, 1: 12, 5: 2},
        now: now,
      );
      expect(top.map((p) => p.id), [3, 1, 5]);
    });
  });

  group('PosFavorites persistence', () {
    test('toggle persists per staff username', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await PosFavorites.load('cashier'), isEmpty);
      expect(await PosFavorites.toggle('cashier', 11), isTrue);
      expect(await PosFavorites.toggle('cashier', 22), isTrue);
      expect(await PosFavorites.load('cashier'), {11, 22});
      expect(await PosFavorites.toggle('cashier', 11), isFalse);
      expect(await PosFavorites.load('cashier'), {22});
      expect(await PosFavorites.load('manager'), isEmpty);
    });
  });

  group('Customer receipt content', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('agri_pos_receipt_');
      TheyeStorage.overrideRootForTesting(temp);
      PosConfig.instance.profile = PosProfile(
        companyName: 'Test Agri Shop',
        currency: 'UGX',
        taxEnabled: false,
      );
    });

    tearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('does not print expiry / override warning copy', () async {
      final product = _product(id: 9, name: 'Dodo Force insecticide');
      final items = [
        CartItem(
          product,
          1,
          unitPrice: 3000,
          overrideKind: SaleOverrideKind.expiredOverride,
          overrideReason: 'Customer accepts expired disposal sale',
          overrideManager: 'manager',
          stockPreference: SellStockPreference.expired,
        ),
      ];
      expect(items.single.isOrange, isTrue);
      expect(ReceiptService.customerItemNames(items), [
        'Dodo Force insecticide',
      ]);

      final bytes = await ReceiptService.build(
        receiptNo: 'RCP-CLEAN-1',
        at: DateTime.utc(2026, 8, 8, 12),
        operator: 'cashier',
        channel: 'cash',
        items: items,
        total: 3000,
        cashReceived: 3000,
        changeDue: 0,
      );

      // Content streams may be compressed, so we assert on raw payload bytes
      // for the warning strings that must never reach the customer paper.
      final raw = String.fromCharCodes(bytes);
      final latin = latin1.decode(bytes, allowInvalid: true);
      final haystack = '$raw\n$latin';
      expect(bytes.length, greaterThan(200));
      expect(haystack.contains('ORANGE OVERRIDE'), isFalse);
      expect(haystack.contains('not a safety approval'), isFalse);
      expect(haystack.contains('EXPIRED OVERRIDE'), isFalse);
      expect(haystack.contains('NEAR-EXPIRY MARKDOWN'), isFalse);
      expect(
        haystack.contains('Customer accepts expired disposal sale'),
        isFalse,
      );
      expect(haystack.contains('safety approval'), isFalse);
      expect(haystack.contains('hazardous or ineffective'), isFalse);
    });
  });
}
