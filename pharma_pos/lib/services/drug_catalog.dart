import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../config/theye_storage.dart';
import '../db/pos_database.dart';

/// One line of the pharmacy's drug list — the medicines available in Uganda,
/// loaded from the client's own CSV (the NDA register or their supplier's
/// price list). It exists purely to make selecting a medicine fast; batch,
/// expiry and prices are always entered by the pharmacist.
class DrugCatalogEntry {
  final String name;
  final String genericName;
  final String form;
  final String strength;
  final String category;

  const DrugCatalogEntry({
    required this.name,
    this.genericName = '',
    this.form = '',
    this.strength = '',
    this.category = '',
  });

  /// "Amoxicillin 500 mg capsule" — what the pharmacist sees in the picker.
  String get label => [
        name,
        if (strength.isNotEmpty) strength,
        if (form.isNotEmpty) form,
      ].join(' ');

  factory DrugCatalogEntry.fromRow(Map<String, dynamic> r) => DrugCatalogEntry(
        name: r['name'] as String,
        genericName: (r['generic_name'] ?? '') as String,
        form: (r['form'] ?? '') as String,
        strength: (r['strength'] ?? '') as String,
        category: (r['category'] ?? '') as String,
      );
}

/// Result of importing a CSV, so the screen can report honestly.
class DrugImportResult {
  final int imported;
  final int skipped;
  final String? error;
  const DrugImportResult(this.imported, this.skipped, {this.error});
  bool get ok => error == null;
}

class DrugCatalog {
  DrugCatalog._();

  /// Header names accepted in the CSV, in the order the columns are read.
  /// Anything unrecognised is ignored, and a headerless file is read as
  /// name, generic, form, strength, category.
  static const List<String> template = [
    'name',
    'generic_name',
    'form',
    'strength',
    'category',
  ];

  static Future<int> count() async {
    final d = await PosDatabase.instance.db;
    final r = await d.rawQuery('SELECT COUNT(*) c FROM drug_catalog');
    return (r.first['c'] as int?) ?? 0;
  }

  /// Type-ahead over the catalogue: matches brand name or generic name.
  static Future<List<DrugCatalogEntry>> search(String text,
      {int limit = 25}) async {
    final t = text.trim();
    if (t.isEmpty) return const [];
    final d = await PosDatabase.instance.db;
    final rows = await d.query(
      'drug_catalog',
      where: 'name LIKE ? OR generic_name LIKE ?',
      whereArgs: ['%$t%', '%$t%'],
      orderBy: 'name',
      limit: limit,
    );
    return rows.map(DrugCatalogEntry.fromRow).toList();
  }

  static Future<void> clear() async {
    final d = await PosDatabase.instance.db;
    await d.delete('drug_catalog');
  }

  /// Import a CSV of medicines. Existing rows are kept — re-importing the
  /// same file simply skips the duplicates.
  static Future<DrugImportResult> importCsv(String path) async {
    final file = File(path);
    if (!await file.exists()) {
      return const DrugImportResult(0, 0, error: 'File not found');
    }
    List<String> lines;
    try {
      lines = await file.readAsLines();
    } catch (e) {
      return DrugImportResult(0, 0, error: 'Could not read the file: $e');
    }
    lines.removeWhere((l) => l.trim().isEmpty);
    if (lines.isEmpty) return const DrugImportResult(0, 0, error: 'File is empty');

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
      batch.insert(
        'drug_catalog',
        {
          'name': name,
          'generic_name': field('generic_name'),
          'form': field('form'),
          'strength': field('strength'),
          'category': field('category'),
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      attempted++;
    }
    await batch.commit(noResult: true, continueOnError: true);
    // Rows the UNIQUE constraint rejected never landed, so compare the table
    // size rather than trusting per-insert return values.
    final imported = await count() - before;

    // Keep a copy of the source file next to the data so the client can see
    // which list is loaded.
    try {
      final dir = await TheyeStorage.catalogue();
      await file.copy(p.join(dir.path, p.basename(path)));
    } catch (_) {
      // Copying is a convenience, not a requirement.
    }

    return DrugImportResult(imported, skipped + (attempted - imported));
  }

  /// Write a blank CSV the client can fill in with the Uganda drug list.
  static Future<String> writeTemplate() async {
    final dir = await TheyeStorage.catalogue();
    final file = File(p.join(dir.path, 'drug_list_template.csv'));
    await file.writeAsString(
      '${template.join(',')}\n'
      'Panadol,Paracetamol,Tablet,500 mg,Analgesic\n',
    );
    return file.path;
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
