import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/models.dart';

/// Read-only item-master queries shared by inventory UI and regression tests.
class InventoryCatalog {
  InventoryCatalog._();

  /// Inventory management shows every saved row, including inactive and
  /// zero-stock products. Sale eligibility is enforced separately by the POS.
  static Future<List<Product>> search(Database db, String text) async {
    final query = text.trim();
    final escaped = query
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
    final rows = await db.query(
      'products',
      where: query.isEmpty
          ? null
          : "(name LIKE ? ESCAPE '\\' COLLATE NOCASE OR "
                "category LIKE ? ESCAPE '\\' COLLATE NOCASE OR "
                "tag LIKE ? ESCAPE '\\' COLLATE NOCASE OR "
                "barcode LIKE ? ESCAPE '\\' COLLATE NOCASE)",
      whereArgs: query.isEmpty ? null : List.filled(4, '%$escaped%'),
      orderBy: 'name COLLATE NOCASE',
    );
    return rows.map(Product.fromRow).toList();
  }
}
