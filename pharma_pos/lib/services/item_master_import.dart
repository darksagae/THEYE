import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../config/pos_config.dart';
import '../config/theye_storage.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import 'barcode_generator.dart';
import 'csv_codec.dart';
import 'ledger.dart';

/// Bulk import of the **medicine item master** from a CSV — names, prices,
/// batches, expiry, reorder levels and barcodes.
///
/// Existing products are protected reference rows: import never updates or
/// restocks them. Genuinely new rows may include initial stock, which is posted
/// as an auditable inventory purchase (same path as Add medicine).
class ItemMasterImport {
  ItemMasterImport._();

  /// Column names accepted in the header, in the order a headerless file is
  /// read. Only `name` is required; pharmacy rows also need `batch_no` and
  /// `expiry_date` (same rules as the add-medicine dialog).
  static const List<String> template = [
    'row_type',
    'reference_hash',
    'name',
    'generic_name',
    'form',
    'strength',
    'usage',
    'description',
    'category',
    'retail_price',
    'limit_price',
    'buying_cost',
    'qty_per_pack',
    'pack_cost',
    'pack_sale_price',
    'pack_qty',
    'low_stock_threshold',
    'barcode',
    'batch_no',
    'expiry_date',
    'reorder_qty',
    'supplier',
    'initial_stock',
  ];

  static const List<String> _legacyHeaderless = [
    'name',
    'category',
    'retail_price',
    'limit_price',
    'buying_cost',
    'low_stock_threshold',
    'barcode',
    'batch_no',
    'expiry_date',
  ];

  static const List<String> _formattedMoneyColumns = [
    'retail_price_formatted',
    'limit_price_formatted',
    'buying_cost_formatted',
    'pack_cost_formatted',
    'pack_sale_price_formatted',
  ];

  /// Headers a pharmacy spreadsheet tends to use.
  static const Map<String, String> _synonyms = {
    'item': 'name',
    'item_name': 'name',
    'product': 'name',
    'product_name': 'name',
    'medicine': 'name',
    'medicine_name': 'name',
    'drug': 'name',
    'drug_name': 'name',
    'brand': 'name',
    'brand_name': 'name',
    'generic': 'generic_name',
    'inn': 'generic_name',
    'active_ingredient': 'generic_name',
    'dosage_form': 'form',
    'dosage': 'form',
    'tab': 'form',
    'pharmaceutical_form': 'form',
    'concentration': 'strength',
    'potency': 'strength',
    'quantity_mg': 'strength',
    'mg': 'strength',
    'therapeutic_class': 'category',
    'class': 'category',
    'usage_text': 'usage',
    'directions': 'usage',
    'indications': 'usage',
    'desc': 'description',
    'notes': 'description',
    'price': 'retail_price',
    'selling_price': 'retail_price',
    'sale_price': 'retail_price',
    'retail': 'retail_price',
    'unit_sale': 'retail_price',
    'unit_sale_price': 'retail_price',
    'min_price': 'limit_price',
    'limit': 'limit_price',
    'cost': 'buying_cost',
    'cost_price': 'buying_cost',
    'buying_price': 'buying_cost',
    'unit_cost': 'buying_cost',
    'qty_pack': 'qty_per_pack',
    'units_per_pack': 'qty_per_pack',
    'pack_size': 'qty_per_pack',
    'pack_buying_cost': 'pack_cost',
    'pack_price': 'pack_sale_price',
    'pack_selling_price': 'pack_sale_price',
    'packs': 'pack_qty',
    'initial_packs': 'pack_qty',
    'reorder_level': 'low_stock_threshold',
    'reorder': 'low_stock_threshold',
    'reorder_on': 'low_stock_threshold',
    'low_stock': 'low_stock_threshold',
    'threshold': 'low_stock_threshold',
    'barcode_number': 'barcode',
    'ean': 'barcode',
    'sku': 'barcode',
    'batch': 'batch_no',
    'batch_number': 'batch_no',
    'lot': 'batch_no',
    'lot_no': 'batch_no',
    'lot_number': 'batch_no',
    'expiry': 'expiry_date',
    'expires': 'expiry_date',
    'exp_date': 'expiry_date',
    'expiration': 'expiry_date',
    'expiration_date': 'expiry_date',
    'order_qty': 'reorder_qty',
    'reorder_quantity': 'reorder_qty',
    'vendor': 'supplier',
  };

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

  static Future<ItemImportPlan> previewLines(
    List<String> raw, {
    String? sourcePath,
  }) async {
    final lines = raw.where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) return ItemImportPlan.failed('File is empty');

    var index = _legacyHeaderless;
    var start = 0;
    final firstCells = _splitCsvLine(lines.first).map(_normalise).toList();
    if (firstCells.any((c) => template.contains(c))) {
      index = firstCells;
      start = 1;
    }
    if (!index.contains('name')) {
      return ItemImportPlan.failed(
        'No "name" column. The first column must be the medicine name, or add a '
        'header row: ${template.join(',')}',
      );
    }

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
    final sellingMode = PosConfig.instance.profile.sellingMode;
    final rows = <ItemImportRow>[];
    final seen = <String>{};

    for (var i = start; i < lines.length; i++) {
      final cells = _splitCsvLine(lines[i]);
      final lineNo = i + 1;
      bool has(String column) => index.contains(column);
      String field(String column) {
        final at = index.indexOf(column);
        return at >= 0 && at < cells.length ? cells[at].trim() : '';
      }

      final rawName = field('name');
      if (rawName.isEmpty) {
        rows.add(ItemImportRow.skipped(lineNo, '(blank)', 'No medicine name'));
        continue;
      }

      final displayName = _displayName(
        rawName,
        genericName: field('generic_name'),
        form: field('form'),
        strength: field('strength'),
      );

      final barcode = has('barcode') ? field('barcode') : '';
      final suppliedHash = field('reference_hash');
      final match = byReferenceHash[suppliedHash] ??
          (barcode.isNotEmpty ? byBarcode[barcode] : null) ??
          byName[_key(displayName)] ??
          byName[_key(rawName)];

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
        'Unit sale price',
        fallback: match == null ? 0 : null,
      );
      final limit = number(
        'limit_price',
        'Limit price',
        fallback: match == null ? 0 : null,
      );
      final cost = number(
        'buying_cost',
        'Unit cost',
        fallback: match == null ? 0 : null,
      );
      final qtyPerPack = number(
        'qty_per_pack',
        'Qty per pack',
        fallback: match == null ? 1 : null,
      );
      final packCostVal = number(
        'pack_cost',
        'Pack cost',
        fallback: match == null ? 0 : null,
      );
      final packSaleVal = number(
        'pack_sale_price',
        'Pack sale price',
        fallback: match == null ? 0 : null,
      );
      final packQtyVal = number('pack_qty', 'Pack qty', fallback: 0);
      final threshold = number(
        'low_stock_threshold',
        'Reorder level',
        fallback: match == null ? defaultThreshold : null,
      );
      final reorderQty = number('reorder_qty', 'Reorder quantity', fallback: 0);
      var initialStock = number(
        'initial_stock',
        'Initial stock',
        fallback: 0,
      );
      if (numberError != null) {
        rows.add(ItemImportRow.skipped(lineNo, displayName, numberError!));
        continue;
      }

      // Packs → units when initial_stock blank.
      final qpp = (qtyPerPack == null || qtyPerPack <= 0) ? 1.0 : qtyPerPack;
      if ((initialStock == null || initialStock == 0) &&
          packQtyVal != null &&
          packQtyVal > 0) {
        initialStock = packQtyVal * qpp;
      }

      // Derive missing pack/unit prices from each other.
      var unitCost = cost ?? 0;
      var unitSale = retail ?? 0;
      var unitLimit = limit ?? 0;
      var pCost = packCostVal ?? 0;
      var pSale = packSaleVal ?? 0;
      if (sellingMode.showsPackPricing && !sellingMode.showsUnitPricing) {
        if (pCost > 0) unitCost = pCost / qpp;
        if (pSale > 0) unitSale = pSale / qpp;
        if (unitLimit <= 0) unitLimit = unitCost;
      } else if (sellingMode.showsUnitPricing && !sellingMode.showsPackPricing) {
        if (unitCost > 0 && pCost <= 0) pCost = unitCost * qpp;
        if (unitSale > 0 && pSale <= 0) pSale = unitSale * qpp;
      } else {
        if (pCost > 0 && unitCost <= 0) unitCost = pCost / qpp;
        if (pSale > 0 && unitSale <= 0) unitSale = pSale / qpp;
        if (unitCost > 0 && pCost <= 0) pCost = unitCost * qpp;
        if (unitSale > 0 && pSale <= 0) pSale = unitSale * qpp;
        if (unitLimit <= 0) unitLimit = unitCost;
      }

      DateTime? expiry;
      if (has('expiry_date')) {
        final text = field('expiry_date');
        if (text.isNotEmpty) {
          expiry = _parseDate(text);
          if (expiry == null) {
            rows.add(
              ItemImportRow.skipped(
                lineNo,
                displayName,
                'Expiry date is not a date: "$text"',
              ),
            );
            continue;
          }
        }
      }

      final batchNo = has('batch_no') ? field('batch_no') : '';
      final values = <String, Object?>{
        'name': displayName,
        if (has('category')) 'category': field('category'),
        'retail_price': unitSale,
        'limit_price': unitLimit,
        'buying_cost': unitCost,
        'qty_per_pack': qpp,
        'pack_cost': pCost,
        'pack_sale_price': pSale,
        if (threshold != null) 'low_stock_threshold': threshold,
        if (barcode.isNotEmpty) 'barcode': barcode,
        if (has('batch_no')) 'batch_no': batchNo,
        if (expiry != null) 'expiry_date': expiry.toIso8601String(),
        if (reorderQty != null) 'reorder_qty': reorderQty,
        if (has('supplier')) 'supplier': field('supplier'),
        if (field('generic_name').isNotEmpty)
          'generic_name': field('generic_name'),
        if (field('form').isNotEmpty) 'form': field('form'),
        if (field('strength').isNotEmpty) 'strength': field('strength'),
        if (has('usage') && field('usage').isNotEmpty) 'usage': field('usage'),
        if (has('description') && field('description').isNotEmpty)
          'description': field('description'),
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
            displayName,
            protectedUnchanged
                ? 'Protected reference row — existing medicines are never imported'
                : 'Protected existing medicine was changed — use Inventory edit/restock',
          ),
        );
        continue;
      }
      if (field('row_type').toLowerCase() == 'reference') {
        rows.add(
          ItemImportRow.skipped(
            lineNo,
            displayName,
            'Protected reference hash is invalid or stale',
          ),
        );
        continue;
      }

      final batch = (values['batch_no'] as String?) ?? '';
      if (batch.trim().isEmpty) {
        rows.add(
          ItemImportRow.skipped(
            lineNo,
            displayName,
            'Batch number is required for medicines',
          ),
        );
        continue;
      }
      if (values['expiry_date'] == null) {
        rows.add(
          ItemImportRow.skipped(
            lineNo,
            displayName,
            'Expiry date is required for medicines',
          ),
        );
        continue;
      }

      final err = await _priceRule(d, match, values);
      if (err != null) {
        rows.add(ItemImportRow.skipped(lineNo, displayName, err));
        continue;
      }

      if (!seen.add(_key(displayName))) {
        rows.add(
          ItemImportRow.skipped(
            lineNo,
            displayName,
            'Repeated in this file — first row wins',
          ),
        );
        continue;
      }
      rows.add(
        ItemImportRow.added(lineNo, displayName, values, initialStock ?? 0),
      );
    }

    return ItemImportPlan(rows: rows, sourcePath: sourcePath);
  }

  static Future<String?> _priceRule(
    Database d,
    Map<String, Object?>? match,
    Map<String, Object?> values,
  ) async {
    final mode = PosConfig.instance.profile.sellingMode;
    var retail = (values['retail_price'] as num?)?.toDouble();
    var limit = (values['limit_price'] as num?)?.toDouble();
    var cost = (values['buying_cost'] as num?)?.toDouble();
    var packCost = (values['pack_cost'] as num?)?.toDouble();
    var packSale = (values['pack_sale_price'] as num?)?.toDouble();
    if (match != null) {
      final rows = await d.query(
        'products',
        columns: [
          'retail_price',
          'limit_price',
          'buying_cost',
          'pack_cost',
          'pack_sale_price',
        ],
        where: 'id = ?',
        whereArgs: [match['id']],
      );
      if (rows.isNotEmpty) {
        final r = rows.first;
        retail ??= (r['retail_price'] as num).toDouble();
        limit ??= (r['limit_price'] as num).toDouble();
        cost ??= (r['buying_cost'] as num).toDouble();
        packCost ??= (r['pack_cost'] as num?)?.toDouble() ?? 0;
        packSale ??= (r['pack_sale_price'] as num?)?.toDouble() ?? 0;
      }
    }
    retail ??= 0;
    limit ??= 0;
    cost ??= 0;
    packCost ??= 0;
    packSale ??= 0;
    if (mode.showsUnitPricing) {
      if (retail < limit) {
        return 'Unit sale ${_n(retail)} is below the limit price ${_n(limit)}';
      }
      if (retail < cost) {
        return 'Unit sale ${_n(retail)} is below the unit cost ${_n(cost)}';
      }
    }
    if (mode.showsPackPricing && packSale < packCost) {
      return 'Pack sale ${_n(packSale)} is below the pack cost ${_n(packCost)}';
    }
    return null;
  }

  static String _n(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  /// Commit only genuinely new medicines. Initial stock uses the same purchase
  /// path as the add-medicine dialog; existing products remain intact.
  static Future<ItemImportResult> apply(
    ItemImportPlan plan,
    String operator,
  ) async {
    if (!plan.ok) return ItemImportResult(0, 0, plan.rows.length);
    var added = 0, updated = 0;
    final d = await PosDatabase.instance.db;

    for (final row in plan.rows) {
      if (row.action != ItemImportAction.add) continue;
      final v = row.values;
      final product = Product(
        name: v['name'] as String,
        category: (v['category'] as String?) ?? '',
        retailPrice: (v['retail_price'] as num?)?.toDouble() ?? 0,
        limitPrice: (v['limit_price'] as num?)?.toDouble() ?? 0,
        buyingCost: (v['buying_cost'] as num?)?.toDouble() ?? 0,
        lowStockThreshold:
            (v['low_stock_threshold'] as num?)?.toDouble() ?? 5,
        barcode: v['barcode'] as String?,
        batchNo: (v['batch_no'] as String?) ?? '',
        expiryDate: v['expiry_date'] == null
            ? null
            : DateTime.tryParse(v['expiry_date'] as String),
        reorderQty: (v['reorder_qty'] as num?)?.toDouble() ?? 0,
        supplier: (v['supplier'] as String?) ?? '',
        stockCount: row.initialStock,
        genericName: (v['generic_name'] as String?) ?? '',
        form: (v['form'] as String?) ?? '',
        strength: (v['strength'] as String?) ?? '',
        usageText: (v['usage'] as String?) ?? '',
        description: (v['description'] as String?) ?? '',
        qtyPerPack: (v['qty_per_pack'] as num?)?.toDouble() ?? 1,
        packCost: (v['pack_cost'] as num?)?.toDouble() ?? 0,
        packSalePrice: (v['pack_sale_price'] as num?)?.toDouble() ?? 0,
        tag: _tagFromMeta(v),
      );
      final err = product.validate(
        mode: PosConfig.instance.profile.sellingMode,
      );
      if (err != null) continue;

      final barcode = await BarcodeGenerator.ensure(d, product.barcode);
      product.barcode = barcode;
      final dbRow = product.toRow()
        ..['active'] = 1
        ..['barcode'] = barcode
        ..['created_at'] = DateTime.now().toIso8601String();
      final id = await d.insert('products', dbRow);
      int? journalEntryId;
      if (product.stockCount > 0) {
        await d.insert('stock_moves', {
          'product_id': id,
          'flow': 'in',
          'volume': product.stockCount,
          'unit_cost': product.buyingCost,
          'operator': operator,
          'reason': 'csv_initial_import',
          'at': DateTime.now().toIso8601String(),
        });
        journalEntryId = await Ledger.postStockPurchase(
          value: product.stockCount * product.buyingCost,
          memo: 'initial stock ${product.name}',
          operator: operator,
        );
      }
      await d.insert('product_changes', {
        'product_id': id,
        'at': DateTime.now().toIso8601String(),
        'operator': operator,
        'action': 'csv_initial_import',
        'field': 'stock_count',
        'old_value': '0',
        'new_value': product.stockCount.toString(),
        'quantity': product.stockCount,
        'unit_cost': product.buyingCost,
        'journal_entry_id': journalEntryId,
        'status': 'recorded',
        'note': 'CSV line ${row.line}; new medicines only',
      });
      await PosDatabase.instance.audit(
        operator,
        'product_add',
        'CSV line ${row.line}; ${product.name}',
      );
      added++;
    }

    await PosDatabase.instance.audit(
      operator,
      'item_master_import',
      '$added added, $updated updated, ${plan.skipped} skipped',
    );

    final source = plan.sourcePath;
    if (source != null) {
      try {
        final dir = await TheyeStorage.catalogue();
        await File(source).copy(p.join(dir.path, p.basename(source)));
      } catch (_) {}
    }
    return ItemImportResult(added, updated, plan.skipped);
  }

  /// Save a template containing protected current medicines plus blank rows.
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
      final meta = _metaFromTag((row['tag'] as String?) ?? '');
      final generic = ((row['generic_name'] as String?)?.isNotEmpty == true)
          ? row['generic_name']
          : meta.genericName;
      final form = ((row['form'] as String?)?.isNotEmpty == true)
          ? row['form']
          : meta.form;
      final strength = ((row['strength'] as String?)?.isNotEmpty == true)
          ? row['strength']
          : meta.strength;
      out.writeln(
        CsvCodec.encodeRow([
          'reference',
          _referenceHash(row),
          row['name'],
          generic,
          form,
          strength,
          row['usage_text'] ?? '',
          row['description'] ?? '',
          row['category'],
          row['retail_price'],
          row['limit_price'],
          row['buying_cost'],
          row['qty_per_pack'] ?? 1,
          row['pack_cost'] ?? 0,
          row['pack_sale_price'] ?? 0,
          '', // pack_qty blank on export — stock_count is units in initial_stock
          row['low_stock_threshold'],
          row['barcode'],
          row['batch_no'],
          _expiryDateOnly(row['expiry_date']),
          row['reorder_qty'],
          row['supplier'],
          row['stock_count'],
          CsvCodec.formatMoney(row['retail_price'] as num),
          CsvCodec.formatMoney(row['limit_price'] as num),
          CsvCodec.formatMoney(row['buying_cost'] as num),
          CsvCodec.formatMoney((row['pack_cost'] as num?) ?? 0),
          CsvCodec.formatMoney((row['pack_sale_price'] as num?) ?? 0),
        ]),
      );
    }
    for (var i = 0; i < 20; i++) {
      out.writeln(CsvCodec.encodeRow(List.filled(exportColumns.length, '')));
    }
    await file.writeAsString(out.toString());
    return file.path;
  }

  static String _tagFromMeta(Map<String, Object?> v) {
    final parts = <String>[
      if ((v['generic_name'] as String?)?.isNotEmpty == true)
        v['generic_name'] as String,
      if ((v['strength'] as String?)?.isNotEmpty == true)
        v['strength'] as String,
      if ((v['form'] as String?)?.isNotEmpty == true) v['form'] as String,
    ];
    return parts.join(' · ');
  }

  /// Inverse of [_tagFromMeta] for template export so pharmacists see the
  /// pharmacy columns that were stored on the product tag.
  static ({String genericName, String form, String strength}) _metaFromTag(
    String tag,
  ) {
    final parts = tag
        .split(' · ')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) {
      return (genericName: '', form: '', strength: '');
    }
    if (parts.length == 1) {
      return (genericName: parts[0], form: '', strength: '');
    }
    if (parts.length == 2) {
      return (genericName: parts[0], strength: parts[1], form: '');
    }
    return (
      genericName: parts[0],
      strength: parts[1],
      form: parts.sublist(2).join(' · '),
    );
  }

  static String _expiryDateOnly(Object? value) {
    if (value == null) return '';
    final text = value.toString().trim();
    if (text.isEmpty) return '';
    return text.split('T').first;
  }

  /// Prefer the pharmacist-facing label when form/strength are supplied.
  static String _displayName(
    String name, {
    required String genericName,
    required String form,
    required String strength,
  }) {
    // If the spreadsheet already embeds strength/form, keep it.
    final lower = name.toLowerCase();
    final strengthInName =
        strength.isNotEmpty && lower.contains(strength.toLowerCase());
    final formInName = form.isNotEmpty && lower.contains(form.toLowerCase());
    if ((strength.isEmpty || strengthInName) &&
        (form.isEmpty || formInName)) {
      return name;
    }
    return [
      name,
      if (strength.isNotEmpty && !strengthInName) strength,
      if (form.isNotEmpty && !formInName) form,
    ].join(' ');
  }

  static String _referenceHash(Map<String, Object?> row) {
    // Expiry is hashed as a calendar date so a template export (date-only)
    // round-trips as an unchanged protected reference row.
    final canonical = [
      row['id'],
      row['name'],
      row['category'],
      row['retail_price'],
      row['limit_price'],
      row['buying_cost'],
      row['low_stock_threshold'],
      row['barcode'],
      row['batch_no'],
      _expiryDateOnly(row['expiry_date']),
      row['reorder_qty'],
      row['supplier'],
      row['stock_count'],
    ].join('|');
    return sha256.convert(canonical.codeUnits).toString();
  }

  static DateTime? _parseDate(String text) {
    final t = text.trim();
    final iso = DateTime.tryParse(t);
    if (iso != null) return DateTime(iso.year, iso.month, iso.day);
    final slash = RegExp(r'^(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})$');
    final m = slash.firstMatch(t);
    if (m != null) {
      final a = int.parse(m.group(1)!);
      final b = int.parse(m.group(2)!);
      var y = int.parse(m.group(3)!);
      if (y < 100) y += 2000;
      // Prefer day/month/year (Uganda/common pharmacy lists); fall back to
      // month/day when the first number cannot be a day.
      if (a > 12) return DateTime(y, b, a);
      if (b > 12) return DateTime(y, a, b);
      return DateTime(y, b, a); // dd/MM/yyyy
    }
    return null;
  }

  static String _key(String name) =>
      name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static String _normalise(String header) {
    final h = header.trim().toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');
    return _synonyms[h] ?? h;
  }

  static List<String> _splitCsvLine(String line) => CsvCodec.decodeRow(line);
}

enum ItemImportAction { add, update, skip }

class ItemImportRow {
  final int line;
  final String name;
  final ItemImportAction action;
  final Map<String, Object?> values;
  final int? productId;
  final String? reason;
  final double initialStock;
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

class ItemImportResult {
  final int added;
  final int updated;
  final int skipped;
  const ItemImportResult(this.added, this.updated, this.skipped);

  String get summary =>
      '$added new medicines added, $skipped protected/invalid rows skipped; '
      'initial stock was posted to the books';
}
