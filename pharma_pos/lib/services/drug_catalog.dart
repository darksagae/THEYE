import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../config/theye_storage.dart';
import '../db/pos_database.dart';
import 'csv_codec.dart';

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

  /// Unique key matching the table UNIQUE(name, strength, form).
  String get matchKey =>
      '${_k(name)}|${_k(strength)}|${_k(form)}';

  static String _k(String s) =>
      s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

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

enum DrugImportAction { add, skip }

/// What a dry-run would do with one CSV line.
class DrugImportRow {
  final int line;
  final String name;
  final DrugImportAction action;
  final DrugCatalogEntry? entry;
  final String? reason;

  const DrugImportRow._({
    required this.line,
    required this.name,
    required this.action,
    this.entry,
    this.reason,
  });

  factory DrugImportRow.added(int line, DrugCatalogEntry entry) =>
      DrugImportRow._(
        line: line,
        name: entry.label,
        action: DrugImportAction.add,
        entry: entry,
      );

  factory DrugImportRow.skipped(int line, String name, String reason) =>
      DrugImportRow._(
        line: line,
        name: name,
        action: DrugImportAction.skip,
        reason: reason,
      );
}

/// Dry run for the reference drug list — nothing written yet.
class DrugImportPlan {
  final List<DrugImportRow> rows;
  final String? sourcePath;
  final String? error;

  const DrugImportPlan({required this.rows, this.sourcePath, this.error});

  const DrugImportPlan.failed(String this.error)
      : rows = const [],
        sourcePath = null;

  bool get ok => error == null;
  int get toAdd => rows.where((r) => r.action == DrugImportAction.add).length;
  Iterable<DrugImportRow> get problems =>
      rows.where((r) => r.action == DrugImportAction.skip);
  int get skipped => problems.length;
  bool get hasWork => toAdd > 0;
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
    'description': 'name',
    'generic': 'generic_name',
    'inn': 'generic_name',
    'active_ingredient': 'generic_name',
    'dosage_form': 'form',
    'dosage': 'form',
    'pharmaceutical_form': 'form',
    'concentration': 'strength',
    'potency': 'strength',
    'therapeutic_class': 'category',
    'class': 'category',
  };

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

  /// Work out what a CSV would do without writing anything.
  static Future<DrugImportPlan> preview(String path) async {
    final file = File(path);
    if (!await file.exists()) {
      return const DrugImportPlan.failed('File not found');
    }
    List<String> lines;
    try {
      lines = await file.readAsLines();
    } catch (e) {
      return DrugImportPlan.failed('Could not read the file: $e');
    }
    return previewLines(lines, sourcePath: path);
  }

  static Future<DrugImportPlan> previewLines(
    List<String> raw, {
    String? sourcePath,
  }) async {
    final lines = raw.where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) {
      return const DrugImportPlan.failed('File is empty');
    }

    var index = template;
    var start = 0;
    final firstCells = _splitCsvLine(lines.first).map(_normalise).toList();
    if (firstCells.any(template.contains)) {
      index = firstCells;
      start = 1;
    }
    if (!index.contains('name')) {
      return DrugImportPlan.failed(
        'No "name" column. Add a header row: ${template.join(',')}',
      );
    }

    final d = await PosDatabase.instance.db;
    final existingRows = await d.query('drug_catalog');
    final existing = <String>{
      for (final r in existingRows) DrugCatalogEntry.fromRow(r).matchKey,
    };
    final seen = <String>{};
    final rows = <DrugImportRow>[];

    for (var i = start; i < lines.length; i++) {
      final cells = _splitCsvLine(lines[i]);
      final lineNo = i + 1;
      String field(String column) {
        final at = index.indexOf(column);
        return at >= 0 && at < cells.length ? cells[at].trim() : '';
      }

      final name = field('name');
      if (name.isEmpty) {
        rows.add(DrugImportRow.skipped(lineNo, '(blank)', 'No medicine name'));
        continue;
      }

      final entry = DrugCatalogEntry(
        name: name,
        genericName: field('generic_name'),
        form: field('form'),
        strength: field('strength'),
        category: field('category'),
      );
      final key = entry.matchKey;
      if (existing.contains(key)) {
        rows.add(
          DrugImportRow.skipped(
            lineNo,
            entry.label,
            'Already in the drug list',
          ),
        );
        continue;
      }
      if (!seen.add(key)) {
        rows.add(
          DrugImportRow.skipped(
            lineNo,
            entry.label,
            'Repeated in this file — first row wins',
          ),
        );
        continue;
      }
      rows.add(DrugImportRow.added(lineNo, entry));
    }

    return DrugImportPlan(rows: rows, sourcePath: sourcePath);
  }

  /// Commit a previously previewed plan.
  static Future<DrugImportResult> apply(DrugImportPlan plan) async {
    if (!plan.ok) {
      return DrugImportResult(0, 0, error: plan.error);
    }
    final d = await PosDatabase.instance.db;
    final before = await count();
    final batch = d.batch();
    for (final row in plan.rows) {
      if (row.action != DrugImportAction.add || row.entry == null) continue;
      final e = row.entry!;
      batch.insert(
        'drug_catalog',
        {
          'name': e.name,
          'generic_name': e.genericName,
          'form': e.form,
          'strength': e.strength,
          'category': e.category,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    await batch.commit(noResult: true, continueOnError: true);
    final imported = await count() - before;

    final source = plan.sourcePath;
    if (source != null) {
      try {
        final dir = await TheyeStorage.catalogue();
        await File(source).copy(p.join(dir.path, p.basename(source)));
      } catch (_) {}
    }

    return DrugImportResult(imported, plan.skipped);
  }

  /// Import a CSV of medicines. Existing rows are kept — re-importing the
  /// same file simply skips the duplicates. Prefer [preview] + [apply] in the
  /// UI so the manager sees the dry run first.
  static Future<DrugImportResult> importCsv(String path) async {
    final plan = await preview(path);
    if (!plan.ok) {
      return DrugImportResult(0, 0, error: plan.error);
    }
    return apply(plan);
  }

  /// Import already-read lines (tests / bundled sample CSVs).
  static Future<DrugImportResult> importLines(
    List<String> lines, {
    String? sourcePath,
  }) async {
    final plan = await previewLines(lines, sourcePath: sourcePath);
    if (!plan.ok) {
      return DrugImportResult(0, 0, error: plan.error);
    }
    return apply(plan);
  }

  /// Write a blank CSV the client can fill in with the Uganda drug list.
  static Future<String> writeTemplate({String? destination}) async {
    final dir = await TheyeStorage.catalogue();
    final file = File(
      destination ?? p.join(dir.path, 'drug_list_template.csv'),
    );
    final out = StringBuffer()
      ..writeln(CsvCodec.encodeRow(template))
      ..writeln(
        CsvCodec.encodeRow([
          'Panadol',
          'Paracetamol',
          'Tablet',
          '500 mg',
          'Analgesic',
        ]),
      )
      ..writeln(
        CsvCodec.encodeRow([
          'Amoxil',
          'Amoxicillin',
          'Capsule',
          '500 mg',
          'Antibiotics',
        ]),
      );
    for (var i = 0; i < 20; i++) {
      out.writeln(CsvCodec.encodeRow(List.filled(template.length, '')));
    }
    await file.writeAsString(out.toString());
    return file.path;
  }

  static String _normalise(String header) {
    final h = header.trim().toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');
    return _synonyms[h] ?? h;
  }

  static List<String> _splitCsvLine(String line) => CsvCodec.decodeRow(line);
}
