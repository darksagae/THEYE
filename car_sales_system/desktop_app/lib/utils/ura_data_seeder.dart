import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import '../database/database_helper.dart';
import '../services/ura_lookup_service.dart';

/// Seeds the local, indexed `ura_cif_database` table from the URA "Used
/// Motor Vehicle Database" PDF the user supplied, pre-parsed into JSON once
/// at build time (see the record shape below).
///
/// Why this exists: the vehicle lookup panel used to run `pdftotext` on the
/// full 392-page/8MB PDF and regex-scan every line on every search -- slow,
/// and it had to happen again on every fresh app launch. This turns that
/// into one indexed SQL query against a table that's already populated, so
/// searching stays instant no matter how large the source PDF is. The
/// search-then-select-to-autofill UX in [DynamicPdfSearch] is unchanged --
/// this only replaces where the data comes from.
class UraDataSeeder {
  static const String assetPath = 'assets/ura_database/mv_database_2026_06.json';
  static const String databaseMonth = 'June 2026';

  /// Imports the bundled database once. Cheap to call on every app start:
  /// it checks the row count for [databaseMonth] first and returns
  /// immediately once that month has already been seeded.
  static Future<void> seedIfNeeded() async {
    try {
      final db = await DatabaseHelper.instance.database;
      final existing = await db.rawQuery(
        'SELECT COUNT(*) as count FROM ura_cif_database '
        'WHERE database_month = ? AND is_active = 1',
        [databaseMonth],
      );
      final alreadySeeded = ((existing.first['count'] as int?) ?? 0) > 0;
      if (alreadySeeded) return;

      final raw = await rootBundle.loadString(assetPath);
      final List<dynamic> records = jsonDecode(raw) as List<dynamic>;
      if (records.isEmpty) return;

      final entries = records.map((r) {
        final map = r as Map<String, dynamic>;
        final description = map['description'] as String? ?? '';
        final capacityLabel = map['capacity_label'] as String?;
        // Fold the capacity column back into the searchable description
        // (e.g. "...1500 cc") since free-text search only looks at
        // description/make/model/serial_number, not engine_cc directly.
        final searchableDescription = (capacityLabel != null && capacityLabel.isNotEmpty)
            ? '$description, $capacityLabel'
            : description;

        return {
          'serial_number': map['serial_number'],
          'hsc_code': map['hsc_code'],
          'country_origin': map['country_origin'],
          'make': (map['make'] as String?)?.isNotEmpty == true ? map['make'] : 'Unknown',
          'model': (map['model'] as String?)?.isNotEmpty == true ? map['model'] : 'Unknown',
          'year': (map['year'] as num?)?.toInt() ?? 0,
          'engine_cc': (map['engine_cc'] as num?)?.toInt(),
          'description': searchableDescription,
          'cif_usd': (map['cif_usd'] as num?)?.toDouble() ?? 0.0,
        };
      }).toList();

      final imported = await UraLookupService().importUraDatabaseEntries(
        entries: entries,
        databaseMonth: databaseMonth,
      );

      // ignore: avoid_print
      print('✅ URA MV Database ($databaseMonth) seeded: $imported records');
    } catch (e) {
      // Never block app startup on this -- the manual "Select PDF" flow in
      // DynamicPdfSearch still works as a fallback if seeding fails.
      // ignore: avoid_print
      print('⚠️ URA database seed skipped: $e');
    }
  }
}
