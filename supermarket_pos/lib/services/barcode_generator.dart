import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// In-store EAN-13 barcodes for grocery SKUs that arrive without a manufacturer
/// code. Prefix `2902608` is the shop's internal range (GS1 "2…" restricted /
/// store-assigned). Serial is five digits; the 13th digit is the EAN check.
///
/// Allocation walks existing product barcodes so each new code is unique in the
/// database. Callers that already have a non-blank barcode keep it unchanged.
class BarcodeGenerator {
  BarcodeGenerator._();

  static const prefix = '2902608';

  /// Build a valid EAN-13 for [serial] (1…99999).
  static String ean13(int serial) {
    if (serial < 1 || serial > 99999) {
      throw ArgumentError.value(serial, 'serial', 'Must be 1..99999');
    }
    final body = '$prefix${serial.toString().padLeft(5, '0')}';
    var sum = 0;
    for (var i = 0; i < body.length; i++) {
      sum += int.parse(body[i]) * (i.isEven ? 1 : 3);
    }
    return '$body${(10 - sum % 10) % 10}';
  }

  /// Return [barcode] when non-blank; otherwise the next free internal EAN-13.
  static Future<String> ensure(
    DatabaseExecutor db,
    String? barcode,
  ) async {
    final trimmed = barcode?.trim() ?? '';
    if (trimmed.isNotEmpty) return trimmed;
    return nextAvailable(db);
  }

  /// Next unused internal EAN-13, preferring serials after the highest already
  /// assigned under [prefix].
  static Future<String> nextAvailable(DatabaseExecutor db) async {
    final rows = await db.query('products', columns: ['barcode']);
    final used = <String>{};
    var maxSerial = 0;
    for (final r in rows) {
      final code = (r['barcode'] as String?)?.trim() ?? '';
      if (code.isEmpty) continue;
      used.add(code);
      if (code.length == 13 && code.startsWith(prefix)) {
        final serial = int.tryParse(code.substring(7, 12));
        if (serial != null && serial > maxSerial) maxSerial = serial;
      }
    }
    var serial = maxSerial + 1;
    if (serial > 99999) serial = 1;
    for (var i = 0; i < 99999; i++) {
      final candidate = ean13(serial);
      if (!used.contains(candidate)) return candidate;
      serial++;
      if (serial > 99999) serial = 1;
    }
    throw StateError('No free internal barcode serials remain');
  }
}
