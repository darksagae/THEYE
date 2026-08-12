import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../config/pos_config.dart';
import '../config/theye_storage.dart';
import '../db/pos_database.dart';
import 'barcode_generator.dart';
import 'csv_codec.dart';
import 'ledger.dart';

/// Bulk import of the **item master** from a CSV — names, units, selling
/// prices, reorder levels and barcodes.
///
/// Existing products are protected reference rows: import never updates them.
/// Genuinely new rows may include initial stock, which is posted as an
/// auditable inventory purchase (same path as Restock). New rows without a
/// barcode get a unique in-store EAN-13.
class ItemMasterImport {
  ItemMasterImport._();

  /// Column names accepted in the header, in the order a headerless file is
  /// read. Only `name` is required; every other column may be absent.
  static const List<String> template = [
    'row_type',
    'reference_hash',
    'name',
    'category',
    'unit',
    'retail_price',
    'limit_price',
    'buying_cost',
    'low_stock_threshold',
    'barcode',
    'initial_stock',
  ];
  static const List<String> _legacyHeaderless = [
    'name',
    'category',
    'unit',
    'retail_price',
    'limit_price',
    'buying_cost',
    'low_stock_threshold',
    'barcode',
  ];
  static const List<String> _formattedMoneyColumns = [
    'retail_price_formatted',
    'limit_price_formatted',
    'buying_cost_formatted',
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
    'upc': 'barcode',
    'plu': 'barcode',
    'item_code': 'barcode',
    'dept': 'category',
    'department': 'category',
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
  static Future<ItemImportPlan> previewLines(
    List<String> raw, {
    String? sourcePath,
  }) async {
    final lines = raw.where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) return ItemImportPlan.failed('File is empty');

    // A header row is optional; detect it by looking for a column we know.
    var index = _legacyHeaderless;
    var start = 0;
    final firstCells = _splitCsvLine(lines.first).map(_normalise).toList();
    if (firstCells.any((c) => template.contains(c))) {
      index = firstCells;
      start = 1;
    }
    if (!index.contains('name')) {
      return ItemImportPlan.failed(
        'No "name" column. The first column must be the item name, or add a '
        'header row: ${template.join(',')}',
      );
    }

    // The existing item master, keyed both ways, so a row can be matched on
    // barcode (the strong key) or on name (what a spreadsheet usually has).
    final d = await PosDatabase.instance.db;
    final existing = await d.query('products');
    final byBarcode = <String, Map<String, Object?>>{};
    final byName = <String, Map<String, Object?>>{};
    final byReferenceHash = <String, Map<String, Object?>>{};
    for (final r in existing) {
      final code = (r['barcode'] as String?)?.trim() ?? '';
      if (code.isNotEmpty) byBarcode.putIfAbsent(code, () => r);
      byName.putIfAbsent(_key(r['name'] as String), () => r);
      byReferenceHash[_referenceHash(r)] = r;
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
      final suppliedHash = field('reference_hash');
      final match =
          byReferenceHash[suppliedHash] ??
          (barcode.isNotEmpty ? byBarcode[barcode] : null) ??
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

      final retail = number(
        'retail_price',
        'Selling price',
        fallback: match == null ? 0 : null,
      );
      final limit = number(
        'limit_price',
        'Limit price',
        fallback: match == null ? 0 : null,
      );
      final cost = number(
        'buying_cost',
        'Buying cost',
        fallback: match == null ? 0 : null,
      );
      final threshold = number(
        'low_stock_threshold',
        'Reorder level',
        fallback: match == null ? defaultThreshold : null,
      );
      final initialStock = number(
        'initial_stock',
        'Initial stock',
        fallback: 0,
      );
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

      if (match != null) {
        final expectedHash = _referenceHash(match);
        final submitted = <String, Object?>{
          ...match,
          ...values,
          'stock_count': initialStock,
          if (has('barcode')) 'barcode': barcode,
        };
        final protectedUnchanged =
            field('row_type').toLowerCase() == 'reference' &&
            suppliedHash.isNotEmpty &&
            suppliedHash == expectedHash &&
            _referenceHash(submitted) == suppliedHash;
        rows.add(
          ItemImportRow.skipped(
            lineNo,
            name,
            protectedUnchanged
                ? 'Protected reference row — existing products are never imported'
                : 'Protected existing product was changed — use Inventory edit/restock',
          ),
        );
        continue;
      }
      if (field('row_type').toLowerCase() == 'reference') {
        rows.add(
          ItemImportRow.skipped(
            lineNo,
            name,
            'Protected reference hash is invalid or stale',
          ),
        );
        continue;
      }

      // The app's own saving rule: a selling price may never sit below the
      // limit price or the buying cost. Check it against the values that will
      // actually end up on the row, not just the ones in this file.
      final err = await _priceRule(d, match, values);
      if (err != null) {
        rows.add(ItemImportRow.skipped(lineNo, name, err));
        continue;
      }

      if (!seen.add(_key(name))) {
        rows.add(
          ItemImportRow.skipped(
            lineNo,
            name,
            'Repeated in this file — first row wins',
          ),
        );
        continue;
      }
      rows.add(ItemImportRow.added(lineNo, name, values, initialStock ?? 0));
    }

    return ItemImportPlan(rows: rows, sourcePath: sourcePath);
  }

  /// A selling price below the limit price or the buying cost is the one thing
  /// the add/edit dialog refuses, so the import refuses it too. Fields absent
  /// from the CSV are read back off the existing row.
  static Future<String?> _priceRule(
    Database d,
    Map<String, Object?>? match,
    Map<String, Object?> values,
  ) async {
    var retail = values['retail_price'] as double?;
    var limit = values['limit_price'] as double?;
    var cost = values['buying_cost'] as double?;
    if (match != null && (retail == null || limit == null || cost == null)) {
      final rows = await d.query(
        'products',
        columns: ['retail_price', 'limit_price', 'buying_cost'],
        where: 'id = ?',
        whereArgs: [match['id']],
      );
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

  /// Commit only genuinely new products. Initial stock uses the same purchase
  /// posting as Restock; existing products remain intact.
  static Future<ItemImportResult> apply(
    ItemImportPlan plan,
    String operator,
  ) async {
    if (!plan.ok) return ItemImportResult(0, 0, plan.rows.length);
    final d = await PosDatabase.instance.db;
    final now = DateTime.now().toIso8601String();
    var added = 0, updated = 0;

    for (final row in plan.rows) {
      if (row.action != ItemImportAction.add) continue;
      final values = Map<String, Object?>.from(row.values);
      final barcode = await d.transaction((txn) async {
        return BarcodeGenerator.ensure(txn, values['barcode'] as String?);
      });
      values['barcode'] = barcode;
      final buyingCost = (values['buying_cost'] as num?)?.toDouble() ?? 0;
      final stock = row.initialStock;

      final id = await d.insert('products', {
        ...values,
        'stock_count': stock,
        'active': 1,
        'created_at': now,
      });

      if (stock > 0) {
        await d.insert('stock_moves', {
          'product_id': id,
          'flow': 'in',
          'volume': stock,
          'unit_cost': buyingCost,
          'operator': operator,
          'reason': 'csv_initial_import',
          'at': now,
        });
        if (buyingCost > 0) {
          await Ledger.postStockPurchase(
            value: stock * buyingCost,
            memo: 'CSV initial ${values['name']}',
            operator: operator,
          );
        }
      }
      added++;
    }

    await PosDatabase.instance.audit(
      operator,
      'item_master_import',
      '$added added, $updated updated, ${plan.skipped} skipped',
    );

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

  /// Save a template containing protected current products plus blank rows.
  /// CSV cannot lock cells, so hashes let import detect reference-row edits.
  static Future<String> writeTemplate({String? destination}) async {
    final dir = await TheyeStorage.exports();
    final file = File(
      destination ?? p.join(dir.path, 'item_master_template.csv'),
    );
    final d = await PosDatabase.instance.db;
    final products = await d.query('products', orderBy: 'name');
    final exportColumns = [...template, ..._formattedMoneyColumns];
    final out = StringBuffer()..writeln(CsvCodec.encodeRow(exportColumns));
    for (final row in products) {
      out.writeln(
        CsvCodec.encodeRow([
          'reference',
          _referenceHash(row),
          row['name'],
          row['category'],
          row['unit'],
          row['retail_price'],
          row['limit_price'],
          row['buying_cost'],
          row['low_stock_threshold'],
          row['barcode'],
          row['stock_count'],
          CsvCodec.formatMoney(row['retail_price'] as num),
          CsvCodec.formatMoney(row['limit_price'] as num),
          CsvCodec.formatMoney(row['buying_cost'] as num),
        ]),
      );
    }
    for (var i = 0; i < 20; i++) {
      out.writeln(CsvCodec.encodeRow(List.filled(exportColumns.length, '')));
    }
    await file.writeAsString(out.toString());
    return file.path;
  }

  static String _referenceHash(Map<String, Object?> row) {
    final canonical = [
      row['id'],
      row['name'],
      row['category'],
      row['unit'],
      row['retail_price'],
      row['limit_price'],
      row['buying_cost'],
      row['low_stock_threshold'],
      row['barcode'],
      row['stock_count'],
    ].join('|');
    return sha256.convert(canonical.codeUnits).toString();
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
  static List<String> _splitCsvLine(String line) => CsvCodec.decodeRow(line);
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
  final double initialStock;

  /// Kept for API compatibility; protect-existing never updates/reactivates.
  final bool reactivating;

  const ItemImportRow._({
    required this.line,
    required this.name,
    required this.action,
    this.values = const {},
    this.productId,
    this.reason,
    this.reactivating = false,
    this.initialStock = 0,
  });

  factory ItemImportRow.added(
    int line,
    String name,
    Map<String, Object?> values,
    double initialStock,
  ) =>
      ItemImportRow._(
        line: line,
        name: name,
        action: ItemImportAction.add,
        values: values,
        initialStock: initialStock,
      );

  factory ItemImportRow.updated(
    int line,
    String name,
    Map<String, Object?> values,
    int productId, {
    bool reactivating = false,
  }) =>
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
        reason: reason,
      );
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
  int get toReactivate => _updates.where((r) => r.reactivating).length;
  bool get hasWork => toAdd > 0 || toUpdate > 0;
}

/// What the import actually did.
class ItemImportResult {
  final int added;
  final int updated;
  final int skipped;
  const ItemImportResult(this.added, this.updated, this.skipped);

  String get summary =>
      '$added new products added, $skipped protected/invalid rows skipped; '
      'initial stock (if any) was posted to the books';
}
