import 'dart:async';
import 'dart:io';

import 'package:excel/excel.dart' hide Border;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theye_pos/cloud.dart' show GuestSession;

import '../database/database_helper.dart';
import 'company/company_config.dart';

/// Off-machine backup for offline installs.
///
/// Hybrid companies already have a real copy of their data in the cloud --
/// that's what the sync is. Offline-only ones have exactly one copy of
/// everything, on one machine, and nothing has ever protected it. This
/// writes two files a day to a local folder: an exact copy of the live
/// SQLite database (the thing that actually restores a dead machine) and a
/// multi-sheet Excel workbook of every table (the thing a person can open
/// and read). Point that folder at a synced OneDrive location and both ride
/// along automatically -- nothing here talks to OneDrive directly, it only
/// ever writes to a plain local folder.
///
/// Deliberately unconditional: hybrid companies get the same local safety
/// net for free, and there's no reason a working backup should depend on
/// correctly guessing which mode a company is in.
class BackupService {
  BackupService._();

  static const String _prefsLastRunKey = 'backup_last_run_at';
  static const String _prefsFolderKey = 'backup_folder_override';
  static const String _prefsEnabledKey = 'backup_enabled';

  static const Duration _minInterval = Duration(hours: 24);
  static const Duration _checkEvery = Duration(hours: 6);
  static const int _keepCount = 14; // ~2 weeks of dailies, per file type

  /// The tables that matter -- the same list `cloudTables` (db/cloud_tables.dart)
  /// treats as the company's actual data, not reference material shared by
  /// every dealership (URA rates, exchange-rate cache) or already reproducible
  /// from the others.
  static const List<String> _tables = [
    'vehicles',
    'customers',
    'invoices',
    'invoice_items',
    'payments',
    'demand_letters',
    'payment_reminders',
  ];

  static Timer? _timer;

  /// Call once at startup, after the database factory is set up. Runs a
  /// backup immediately if one is overdue, then checks again periodically so
  /// a session left open for days doesn't just wait for a restart.
  static Future<void> start() async {
    unawaited(runIfDue());
    _timer?.cancel();
    _timer = Timer.periodic(_checkEvery, (_) => runIfDue());
  }

  static Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefsEnabledKey) ?? true;
  }

  static Future<void> setEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefsEnabledKey, value);
  }

  /// Empty/unset means auto-detect (OneDrive if signed in, else a local
  /// Backups folder next to the database).
  static Future<String> folderOverride() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefsFolderKey) ?? '';
  }

  static Future<void> setFolderOverride(String path) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsFolderKey, path.trim());
  }

  static Future<DateTime?> lastRunAt() async {
    final prefs = await SharedPreferences.getInstance();
    final iso = prefs.getString(_prefsLastRunKey);
    return iso == null ? null : DateTime.tryParse(iso);
  }

  /// Runs a backup now if enough time has passed since the last one (or none
  /// has ever run). Safe to call as often as you like -- it's a no-op most
  /// of the time.
  static Future<void> runIfDue() async {
    try {
      if (!await isEnabled()) return;
      // A guest's borrowed records must never become "today's backup" for
      // this machine -- DatabaseHelper.resolvePaths() points at the guest's
      // scratch database for as long as GuestSession.isActive, and writing
      // that to the host's backup folder under the host's own file names
      // would both leak a visitor's data onto this machine and mark the
      // real backup as done for a day it never ran. The periodic timer
      // calls this every few hours regardless of who is signed in, so this
      // has to be checked here, not just at startup.
      if (GuestSession.isActive) return;
      final last = await lastRunAt();
      if (last != null && DateTime.now().difference(last) < _minInterval) {
        return;
      }
      await runNow();
    } catch (e) {
      // A failed backup should never take the app down with it.
      // ignore: avoid_print
      print('⚠️ Backup check failed: $e');
    }
  }

  /// Runs a backup unconditionally. Exposed for a manual "Backup now" button.
  static Future<BackupResult> runNow() async {
    if (GuestSession.isActive) {
      // The manual button reaches the same guest-database redirection
      // `runIfDue` is guarded against; refusing here is what stops a visitor
      // (or anyone who reaches Data Management while one is signed in) from
      // writing a borrowed database into the host's own backup folder.
      throw StateError(
        'Cannot back up while a visitor is signed in -- this would save '
        "their borrowed records instead of this machine's own.",
      );
    }
    final folder = await _resolveFolder();
    await Directory(folder).create(recursive: true);

    final stamp = _timestamp(DateTime.now());
    final slug = CompanyConfig.instance.fileSlug;

    final dbFile = await _copyDatabase(folder, slug, stamp);
    final xlsxFile = await _writeWorkbook(folder, slug, stamp);

    await _applyRetention(folder, '${slug}_', '.db');
    await _applyRetention(folder, '${slug}_', '.xlsx');

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsLastRunKey, DateTime.now().toIso8601String());

    // ignore: avoid_print
    print('✅ Backup written to $folder ($stamp)');
    return BackupResult(folder: folder, databaseFile: dbFile, workbookFile: xlsxFile);
  }

  // -------------------------------------------------------------- folder

  static Future<String> _resolveFolder() async {
    final override = await folderOverride();
    if (override.isNotEmpty) return override;

    final oneDrive = Platform.environment['OneDrive'] ??
        Platform.environment['OneDriveConsumer'] ??
        Platform.environment['OneDriveCommercial'];

    final base = (oneDrive != null && oneDrive.isNotEmpty)
        ? oneDrive
        : (await DatabaseHelper.resolvePaths()).dir;

    return '$base${Platform.pathSeparator}Car Sales System Backups';
  }

  // -------------------------------------------------------------- database

  static Future<File> _copyDatabase(String folder, String slug, String stamp) async {
    final source = File((await DatabaseHelper.resolvePaths()).path);
    final dest = File('$folder${Platform.pathSeparator}${slug}_$stamp.db');
    // A plain file copy, not a hot backup -- fine for a nightly snapshot of
    // a single-writer desktop database, and simple enough that what gets
    // restored is exactly what was on disk, nothing translated.
    return source.copy(dest.path);
  }

  // -------------------------------------------------------------- workbook

  static Future<File> _writeWorkbook(String folder, String slug, String stamp) async {
    final db = await DatabaseHelper.instance.database;
    final workbook = Excel.createExcel();

    for (final table in _tables) {
      final sheet = workbook[table];

      final columnInfo = await db.rawQuery('PRAGMA table_info($table)');
      final columns = columnInfo.map((c) => c['name'] as String).toList();
      for (var c = 0; c < columns.length; c++) {
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0))
            .value = TextCellValue(columns[c]);
      }

      final rows = await db.rawQuery('SELECT * FROM $table');
      for (var r = 0; r < rows.length; r++) {
        for (var c = 0; c < columns.length; c++) {
          sheet
              .cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r + 1))
              .value = _cellValue(rows[r][columns[c]]);
        }
      }
    }

    // Only safe once a real sheet already exists -- the excel package won't
    // delete a workbook's last remaining sheet, so doing this before the
    // loop (as the createExcel()/delete('Sheet1') idiom elsewhere in this
    // app does) silently leaves the stray default sheet behind.
    if (workbook.sheets.containsKey('Sheet1')) {
      workbook.delete('Sheet1');
    }

    final bytes = workbook.save();
    final file = File('$folder${Platform.pathSeparator}${slug}_$stamp.xlsx');
    await file.writeAsBytes(bytes!);
    return file;
  }

  static CellValue? _cellValue(Object? value) {
    if (value == null) return null;
    if (value is int) return IntCellValue(value);
    if (value is double) return DoubleCellValue(value);
    if (value is bool) return BoolCellValue(value);
    return TextCellValue(value.toString());
  }

  // -------------------------------------------------------------- retention

  static Future<void> _applyRetention(String folder, String prefix, String suffix) async {
    final dir = Directory(folder);
    if (!await dir.exists()) return;

    final matches = await dir
        .list()
        .where((e) => e is File)
        .cast<File>()
        .where((f) {
          final name = f.uri.pathSegments.last;
          return name.startsWith(prefix) && name.endsWith(suffix);
        })
        .toList();

    if (matches.length <= _keepCount) return;

    matches.sort((a, b) => a.path.compareTo(b.path)); // stamp sorts lexically
    final toDelete = matches.take(matches.length - _keepCount);
    for (final f in toDelete) {
      try {
        await f.delete();
      } catch (_) {
        // Not worth failing the whole backup over a leftover old file.
      }
    }
  }

  static String _timestamp(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}';
  }
}

class BackupResult {
  final String folder;
  final File databaseFile;
  final File workbookFile;

  const BackupResult({
    required this.folder,
    required this.databaseFile,
    required this.workbookFile,
  });
}
