import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../config/pos_config.dart';
import '../config/theye_storage.dart';
import '../db/pos_database.dart';

/// Bulk import of the **item master** from a CSV — names, units, selling
/// prices, reorder levels and barcodes.
///
/// This is deliberately the safest import in the app: it touches no accounting
/// whatsoever. It never writes `stock_count`, never inserts a `stock_move` and
/// never posts a journal entry, so nothing on the trial balance can move and no
/// entry needs reversing. Stock arrives the way it always has — through the
/// restock dialog, which is what posts the inventory purchase to the books.
///
/// The worst outcome of a bad file is a mis-priced or duplicated item, and
/// re-importing a corrected file fixes it: rows are matched to existing items
/// and updated in place rather than added again.
class ItemMasterImport {
  ItemMasterImport._();

  /// Column names accepted in the header, in the order a headerless file is
  /// read. Only `name` is required; every other column may be absent, and an
  /// absent column leaves that field alone on an existing item.
  static const List<String> template = [
    'name',
    'category',
    'unit',
    'retail_price',
    'limit_price',
    'buying_cost',
    'low_stock_threshold',
    'barcode',
  ];

  /// Headers we also accept, because this is what a shop's own spreadsheet
  /// tends to call them.
  static const Map<String, String> _synonyms = {
    'item': 'name',
    'item_name': 'name',
    'product': 'name',
    'product_name': 'name',
    'description': 'name',
    'uom': 'unit',
    'unit_of_measure': 'unit',
    'units': 'unit',
    'price': 'retail_price',
    'selling_price': 'retail_price',
    'sale_price': 'retail_price',
    'retail': 'retail_price',
    'min_price': 'limit_price',
    'limit': 'limit_price',
    'cost': 'buying_cost',
    'cost_price': 'buying_cost',
    'buying_price': 'buying_cost',
    'reorder_level': 'low_stock_threshold',
    'reorder': 'low_stock_threshold',
    'low_stock': 'low_stock_threshold',
    'threshold': 'low_stock_threshold',
    'barcode_number': 'barcode',
    'ean': 'barcode',
    'sku': 'barcode',
  };

  /// Read [path] and work out what it would do, without writing anything.
  /// The manager sees this before committing.
  static Future<ItemImportPlan> preview(String path) async {
    final file = File(path);
    if (!await file.exists()) {
      return ItemImportPlan.failed('File not found');
    }
    List<String> lines;
    try {
      lines = await file.readAsLines();
    } catch (e) {
      return ItemImportPlan.failed('Could not read the file: $e');
    }
    return previewLines(lines, sourcePath: path);
  }

  /// Work out what already-read CSV lines would do. Split out from [preview] so
  /// it can be exercised without a file on disk.
  static Future<ItemImportPlan> previewLines(List<String> raw,
      {String? sourcePath}) async {
    final lines = raw.where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) return ItemImportPlan.failed('File is empty');

    // A header row is optional; detect it by looking for a column we know.
    var index = template;
    var start = 0;
    final firstCells = _splitCsvLine(lines.first).map(_normalise).toList();
    if (firstCells.any((c) => template.contains(c))) {
      index = firstCells;
      start = 1;
    }
    if (!index.contains('name')) {
      return ItemImportPlan.failed(
          'No "name" column. The first column must be the item name, or add a '
          'header row: ${template.join(',')}');
    }

    // The existing item master, keyed both ways, so a row can be matched on
    // barcode (the strong key) or on name (what a spreadsheet usually has).
    final d = await PosDatabase.instance.db;
    final existing = await d.query('products',
        columns: ['id', 'name', 'barcode', 'active']);
    final byBarcode = <String, Map<String, Object?>>{};
    final byName = <String, Map<String, Object?>>{};
    for (final r in existing) {
      final code = (r['barcode'] as String?)?.trim() ?? '';
      if (code.isNotEmpty) byBarcode.putIfAbsent(code, () => r);
      byName.putIfAbsent(_key(r['name'] as String), () => r);
    }

    final defaultThreshold =
        PosConfig.instance.profile.defaultLowStockThreshold.toDouble();
    final rows = <ItemImportRow>[];
    // Names seen earlier in this same file, so a file that repeats an item
    // reports the duplicate instead of inserting it twice.
    final seen = <String>{};

    for (var i = start; i < lines.length; i++) {
      final cells = _splitCsvLine(lines[i]);
      final lineNo = i + 1;
      bool has(String column) => index.contains(column);
      String field(String column) {
        final at = index.indexOf(column);
        return at >= 0 && at < cells.length ? cells[at].trim() : '';
      }

      final name = field('name');
      if (name.isEmpty) {
        rows.add(ItemImportRow.skipped(lineNo, '(blank)', 'No item name'));
        continue;
      }

      final barcode = has('barcode') ? field('barcode') : '';
      final match = (barcode.isNotEmpty ? byBarcode[barcode] : null) ??
          byName[_key(name)];

      // Numbers: an unparseable cell is an error worth showing, but a blank
      // one just means "leave this alone". Only the first bad cell is reported,
      // so a mangled line is one line in the preview rather than four.
      String? numberError;
      double? number(String column, String label, {double? fallback}) {
        if (!has(column)) return fallback;
        final text = field(column).replaceAll(',', '');
        if (text.isEmpty) return fallback;
        final v = double.tryParse(text);
        if (v == null || v < 0) {
          numberError ??= '$label is not a number: "${field(column)}"';
          return null;
        }
        return v;
      }

      final retail = number('retail_price', 'Selling price',
          fallback: match == null ? 0 : null);
      final limit = number('limit_price', 'Limit price',
          fallback: match == null ? 0 : null);
      final cost = number('buying_cost', 'Buying cost',
          fallback: match == null ? 0 : null);
      final threshold = number('low_stock_threshold', 'Reorder level',
          fallback: match == null ? defaultThreshold : null);
      if (numberError != null) {
        rows.add(ItemImportRow.skipped(lineNo, name, numberError!));
        continue;
      }

      final values = <String, Object?>{
        'name': name,
        if (has('category')) 'category': field('category'),
        if (has('unit')) 'unit': field('unit'),
        if (retail != null) 'retail_price': retail,
        if (limit != null) 'limit_price': limit,
        if (cost != null) 'buying_cost': cost,
        if (threshold != null) 'low_stock_threshold': threshold,
        // A blank barcode cell must not wipe a barcode already on the item.
        if (barcode.isNotEmpty) 'barcode': barcode,
      };

      // The app's own saving rule: a selling price may never sit below the
      // limit price or the buying cost. Check it against the values that will
      // actually end up on the row, not just the ones in this file.
      final err = await _priceRule(d, match, values);
      if (err != null) {
        rows.add(ItemImportRow.skipped(lineNo, name, err));
        continue;
      }

      if (match == null) {
        if (!seen.add(_key(name))) {
          rows.add(ItemImportRow.skipped(
              lineNo, name, 'Repeated in this file — first row wins'));
          continue;
        }
        rows.add(ItemImportRow.added(lineNo, name, values));
      } else {
        rows.add(ItemImportRow.updated(
            lineNo, name, values, match['id'] as int,
            reactivating: (match['active'] as int? ?? 1) == 0));
      }
    }

    return ItemImportPlan(rows: rows, sourcePath: sourcePath);
  }

  /// A selling price below the limit price or the buying cost is the one thing
  /// the add/edit dialog refuses, so the import refuses it too. Fields absent
  /// from the CSV are read back off the existing row.
  static Future<String?> _priceRule(Database d, Map<String, Object?>? match,
      Map<String, Object?> values) async {
    var retail = values['retail_price'] as double?;
    var limit = values['limit_price'] as double?;
    var cost = values['buying_cost'] as double?;
    if (match != null && (retail == null || limit == null || cost == null)) {
      final rows = await d.query('products',
          columns: ['retail_price', 'limit_price', 'buying_cost'],
          where: 'id = ?',
          whereArgs: [match['id']]);
      if (rows.isNotEmpty) {
        final r = rows.first;
        retail ??= (r['retail_price'] as num).toDouble();
        limit ??= (r['limit_price'] as num).toDouble();
        cost ??= (r['buying_cost'] as num).toDouble();
      }
    }
    retail ??= 0;
    limit ??= 0;
    cost ??= 0;
    if (retail < limit) {
      return 'Selling price ${_n(retail)} is below the limit price ${_n(limit)}';
    }
    if (retail < cost) {
      return 'Selling price ${_n(retail)} is below the buying cost ${_n(cost)}';
    }
    return null;
  }

  static String _n(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  /// Commit a previewed [plan]. Only the item-master columns in each row are
  /// written; `stock_count`, `expiry_date` and the books are untouched.
  static Future<ItemImportResult> apply(
      ItemImportPlan plan, String operator) async {
    if (!plan.ok) return ItemImportResult(0, 0, plan.rows.length);
    final d = await PosDatabase.instance.db;
    final now = DateTime.now().toIso8601String();
    var added = 0, updated = 0;

    await d.transaction((txn) async {
      for (final row in plan.rows) {
        switch (row.action) {
          case ItemImportAction.add:
            await txn.insert('products', {
              ...row.values,
              // Stock deliberately starts at zero: an item existing is not the
              // same as stock existing, and stock is what the books care about.
              'stock_count': 0,
              'active': 1,
              'created_at': now,
            });
            added++;
          case ItemImportAction.update:
            await txn.update('products', row.values,
                where: 'id = ?', whereArgs: [row.productId]);
            updated++;
          case ItemImportAction.skip:
            break;
        }
      }
    });

    await PosDatabase.instance.audit(operator, 'item_master_import',
        '$added added, $updated updated, ${plan.skipped} skipped');

    // Keep the source file beside the data so the shop can see what was loaded.
    final source = plan.sourcePath;
    if (source != null) {
      try {
        final dir = await TheyeStorage.catalogue();
        await File(source).copy(p.join(dir.path, p.basename(source)));
      } catch (_) {
        // Copying is a convenience, not a requirement.
      }
    }
    return ItemImportResult(added, updated, plan.skipped);
  }

  /// Write a blank CSV with the accepted headers, for a shop that would rather
  /// start from the right columns than guess them.
  static Future<String> writeTemplate() async {
    final dir = await TheyeStorage.exports();
    final file = File(p.join(dir.path, 'item_master_template.csv'));
    await file.writeAsString(
      '${template.join(',')}\n'
      'Maize flour 2kg,Dry goods,pc,7500,7000,6200,10,6009800100015\n'
      'Sugar 1kg,Dry goods,pc,4500,4300,4000,12,6009800100022\n',
    );
    return file.path;
  }

  /// Items are matched case- and space-insensitively, because "Maize Flour" and
  /// "maize  flour" are the same item to the shop that typed them.
  static String _key(String name) =>
      name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static String _normalise(String header) {
    final h = header.trim().toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');
    return _synonyms[h] ?? h;
  }

  /// Minimal CSV split that honours double-quoted cells containing commas.
  static List<String> _splitCsvLine(String line) {
    final cells = <String>[];
    final buffer = StringBuffer();
    var quoted = false;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (quoted && i + 1 < line.length && line[i + 1] == '"') {
          buffer.write('"');
          i++;
        } else {
          quoted = !quoted;
        }
      } else if (ch == ',' && !quoted) {
        cells.add(buffer.toString());
        buffer.clear();
      } else {
        buffer.write(ch);
      }
    }
    cells.add(buffer.toString());
    return cells;
  }
}

enum ItemImportAction { add, update, skip }

/// What the import would do with one CSV line.
class ItemImportRow {
  final int line;
  final String name;
  final ItemImportAction action;
  final Map<String, Object?> values;
  final int? productId;
  final String? reason;

  /// True when the matched item had been de-activated and this row brings it
  /// back — worth saying out loud in the preview.
  final bool reactivating;

  const ItemImportRow._({
    required this.line,
    required this.name,
    required this.action,
    this.values = const {},
    this.productId,
    this.reason,
    this.reactivating = false,
  });

  factory ItemImportRow.added(
          int line, String name, Map<String, Object?> values) =>
      ItemImportRow._(
          line: line,
          name: name,
          action: ItemImportAction.add,
          values: values);

  factory ItemImportRow.updated(
          int line, String name, Map<String, Object?> values, int productId,
          {bool reactivating = false}) =>
      ItemImportRow._(
        line: line,
        name: name,
        action: ItemImportAction.update,
        values: values,
        productId: productId,
        reactivating: reactivating,
      );

  factory ItemImportRow.skipped(int line, String name, String reason) =>
      ItemImportRow._(
          line: line,
          name: name,
          action: ItemImportAction.skip,
          reason: reason);
}

/// The dry run: what would happen, before anything is written.
class ItemImportPlan {
  final List<ItemImportRow> rows;
  final String? sourcePath;
  final String? error;

  const ItemImportPlan({required this.rows, this.sourcePath, this.error});

  const ItemImportPlan.failed(String this.error)
      : rows = const [],
        sourcePath = null;

  bool get ok => error == null;

  Iterable<ItemImportRow> get _adds =>
      rows.where((r) => r.action == ItemImportAction.add);
  Iterable<ItemImportRow> get _updates =>
      rows.where((r) => r.action == ItemImportAction.update);
  Iterable<ItemImportRow> get problems =>
      rows.where((r) => r.action == ItemImportAction.skip);

  int get toAdd => _adds.length;
  int get toUpdate => _updates.length;
  int get skipped => problems.length;
  bool get hasWork => toAdd > 0 || toUpdate > 0;
}

/// What the import actually did.
class ItemImportResult {
  final int added;
  final int updated;
  final int skipped;
  const ItemImportResult(this.added, this.updated, this.skipped);

  String get summary =>
      '$added added, $updated updated, $skipped skipped — no stock or books '
      'were touched';
}
