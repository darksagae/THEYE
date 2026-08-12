import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../config/theye_storage.dart';
import '../db/pos_database.dart';

/// One line of the agro/vet product list — the commodities available in Uganda,
/// loaded from the client's own CSV (their supplier's price list). It exists
/// purely to make adding a commodity to stock fast; prices, stock and expiry
/// are always entered by the manager.
class CommodityEntry {
  final String name;
  final String activeIngredient;
  final String type;
  final String packSize;
  final String category;

  const CommodityEntry({
    required this.name,
    this.activeIngredient = '',
    this.type = '',
    this.packSize = '',
    this.category = '',
  });

  /// "Roundup 360 SL 1 L" — what the manager sees in the picker.
  String get label => [name, if (packSize.isNotEmpty) packSize].join(' ');

  factory CommodityEntry.fromRow(Map<String, dynamic> r) => CommodityEntry(
    name: r['name'] as String,
    activeIngredient: (r['active_ingredient'] ?? '') as String,
    type: (r['type'] ?? '') as String,
    packSize: (r['pack_size'] ?? '') as String,
    category: (r['category'] ?? '') as String,
  );
}

/// Result of importing a CSV, so the screen can report honestly.
class CommodityImportResult {
  final int imported;
  final int skipped;
  final String? error;
  const CommodityImportResult(this.imported, this.skipped, {this.error});
  bool get ok => error == null;
}

class CommodityCatalog {
  CommodityCatalog._();

  /// Header names accepted in the CSV, in the order the columns are read.
  /// Anything unrecognised is ignored, and a headerless file is read as
  /// name, active_ingredient, type, pack_size, category.
  static const List<String> template = [
    'name',
    'active_ingredient',
    'type',
    'pack_size',
    'category',
  ];

  static Future<int> count() async {
    final d = await PosDatabase.instance.db;
    final r = await d.rawQuery('SELECT COUNT(*) c FROM commodity_catalog');
    return (r.first['c'] as int?) ?? 0;
  }

  /// The distinct categories present, so the screen can offer a filter.
  static Future<List<String>> categories() async {
    final d = await PosDatabase.instance.db;
    final rows = await d.rawQuery(
      "SELECT DISTINCT category FROM commodity_catalog "
      "WHERE category != '' ORDER BY category",
    );
    return rows.map((r) => r['category'] as String).toList();
  }

  /// Type-ahead over the catalogue: matches name, active ingredient or type.
  /// An optional [category] narrows the list to one filter group.
  static Future<List<CommodityEntry>> search(
    String text, {
    String? category,
    int? limit = 60,
  }) async {
    final t = text.trim();
    final d = await PosDatabase.instance.db;
    final where = <String>[];
    final args = <Object?>[];
    if (t.isNotEmpty) {
      where.add('(name LIKE ? OR active_ingredient LIKE ? OR type LIKE ?)');
      args.addAll(['%$t%', '%$t%', '%$t%']);
    }
    if (category != null && category.isNotEmpty) {
      where.add('category = ?');
      args.add(category);
    }
    final rows = await d.query(
      'commodity_catalog',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'name',
      limit: limit,
    );
    return rows.map(CommodityEntry.fromRow).toList();
  }

  static Future<void> clear() async {
    final d = await PosDatabase.instance.db;
    await d.delete('commodity_catalog');
  }

  /// Import a CSV of commodities from a file on disk. Existing rows are kept —
  /// re-importing the same file simply skips the duplicates.
  static Future<CommodityImportResult> importCsv(String path) async {
    final file = File(path);
    if (!await file.exists()) {
      return const CommodityImportResult(0, 0, error: 'File not found');
    }
    List<String> lines;
    try {
      lines = await file.readAsLines();
    } catch (e) {
      return CommodityImportResult(0, 0, error: 'Could not read the file: $e');
    }
    final result = await importLines(lines);
    // Keep a copy next to the app data so the client can see which list is
    // loaded. Copying is a convenience, not a requirement.
    if (result.ok) {
      try {
        final dir = await TheyeStorage.catalogue();
        await file.copy(p.join(dir.path, p.basename(path)));
      } catch (_) {}
    }
    return result;
  }

  /// Import already-read CSV lines. Used both by [importCsv] and by the
  /// bundled-asset loader on the catalog screen.
  static Future<CommodityImportResult> importLines(List<String> raw) async {
    final lines = raw.where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) {
      return const CommodityImportResult(0, 0, error: 'File is empty');
    }

    // A header row is optional; detect it by looking for our column names.
    var index = template;
    var start = 0;
    final firstCells = _splitCsvLine(lines.first).map(_normalise).toList();
    if (firstCells.any(template.contains)) {
      index = firstCells;
      start = 1;
    }

    final d = await PosDatabase.instance.db;
    final before = await count();
    var attempted = 0;
    var skipped = 0;
    final batch = d.batch();
    for (var i = start; i < lines.length; i++) {
      final cells = _splitCsvLine(lines[i]);
      String field(String column) {
        final at = index.indexOf(column);
        return at >= 0 && at < cells.length ? cells[at].trim() : '';
      }

      final name = field('name');
      if (name.isEmpty) {
        skipped++;
        continue;
      }
      batch.insert('commodity_catalog', {
        'name': name,
        'active_ingredient': field('active_ingredient'),
        'type': field('type'),
        'pack_size': field('pack_size'),
        'category': field('category'),
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      attempted++;
    }
    await batch.commit(noResult: true, continueOnError: true);
    // Rows the UNIQUE constraint rejected never landed, so compare the table
    // size rather than trusting per-insert return values.
    final imported = await count() - before;
    return CommodityImportResult(imported, skipped + (attempted - imported));
  }

  static String _normalise(String header) =>
      header.trim().toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');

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
