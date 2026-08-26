/// The facts an invoice carries, parsed out of where they are actually stored.
///
/// A car sale's money does not live in `invoice.items` — that list is empty on
/// almost every one. It lives partly in typed columns on [Invoice] and partly
/// in a `notes` blob written as `Key: value` lines. Anything rendering an
/// invoice has to read both, and there must be exactly **one** parser for the
/// blob: two copies drift, and then two invoice formats disagree about what a
/// customer owes.
///
/// This is that parser. It was private to `pdf_service.dart` until the twenty
/// selectable formats needed it too.
library;

class InvoiceNotes {
  /// Parses the money out of an invoice's `notes` blob.
  static InvoiceNotes parse(String notes) {
    final parsed = InvoiceNotes();
    if (notes.isEmpty) return parsed;
    final lines = notes.split('\n').map((e) => e.trim()).toList();

    for (final line in lines) {
      final normalizedLine = line.toLowerCase();
      if (line.startsWith('Description:')) {
        final sn = RegExp(r'S/N:\s*([^\]]+)').firstMatch(line)?.group(1);
        if (sn != null) parsed.serialNumber = sn.trim();
      } else if (line.startsWith('Make:')) {
        parsed.make = line.substring(5).trim();
      } else if (line.startsWith('Model:')) {
        parsed.model = line.substring(6).trim();
      } else if (line.startsWith('Year:')) {
        parsed.year = int.tryParse(line.substring(5).trim());
      } else if (line.startsWith('Engine:')) {
        final cc = RegExp(r'(\d+)').firstMatch(line)?.group(1);
        parsed.engineCc = int.tryParse(cc ?? '');
      } else if (line.startsWith('Tonnage:')) {
        parsed.tonnage = double.tryParse(line.substring(8).trim());
      } else if (line.startsWith('TT Charges:')) {
        parsed.ttUsd = double.tryParse(line.substring(11).trim());
      } else if (line.startsWith('Phase 1 Total:')) {
        parsed.phase1TotalUgx = _tryParseMoney(line.substring(14));
      } else if (line.startsWith('C&F Mombasa:')) {
        if (!line.contains('Not selected')) {
          parsed.cfMombasaUsd = _tryParseMoney(line.substring(13));
          parsed.phase1Mode = 'C&F Mombasa'; // Legacy support
        }
      } else if (line.startsWith('C&F Kampala:')) {
        if (!line.contains('Not selected')) {
          parsed.cfKampalaUsd = _tryParseMoney(line.substring(13));
          parsed.phase1Mode = 'C&F Kampala'; // Legacy support
        }
      } else if (line.startsWith('Clearance Msa→Kla:')) {
        if (!line.contains('Not selected')) {
          parsed.clearanceUsd = _tryParseMoney(line.substring(19));
          parsed.phase1Mode = 'Clearance'; // Legacy support
        }
      } else if (line.startsWith('Phase 1 Selected Options:')) {
        // Parse the selected options string (e.g., "C&F Mombasa, Clearance")
        final optionsStr = line.substring(26).trim();
        if (optionsStr.isNotEmpty && optionsStr != 'None') {
          // The individual values are already parsed from the individual lines above
          // This is just for reference
          parsed.phase1Mode = optionsStr; // Store all options
        }
      } else if (line.startsWith('Phase 1 Mode:')) {
        parsed.phase1Mode = line.substring(14).trim();
      } else if (line.startsWith('Phase 1 Rate:')) {
        parsed.phase1Rate = _tryParseMoney(line.substring(13));
      } else if (line.startsWith('Phase 2 Included:')) {
        parsed.includePhase2 = line.substring(17).trim().toLowerCase() == 'yes';
      } else if (line.startsWith('Duty Free:')) {
        parsed.dutyFree = line.substring(10).trim().toLowerCase() == 'yes';
      } else if (line.startsWith('URA Taxes:')) {
        parsed.taxesUra = _tryParseMoney(line.substring(10));
      } else if (line.startsWith('Number Plates:')) {
        parsed.plates = _tryParseMoney(line.substring(14));
      } else if (line.startsWith('3rd Party Insurance:')) {
        parsed.insurance = _tryParseMoney(line.substring(20));
      } else if (line.startsWith('Agency Fees:')) {
        parsed.agent = _tryParseMoney(line.substring(12));
      } else if (line.startsWith('Registration Process:')) {
        parsed.registrationProcess = _tryParseMoney(line.substring(21));
      } else if (normalizedLine.startsWith('customs value')) {
        parsed.cv = _tryParseMoney(line.split(':').last);
      } else if (normalizedLine.startsWith('import declaration')) {
        parsed.idf = _tryParseMoney(line.split(':').last);
      } else if (normalizedLine.startsWith('import duty')) {
        parsed.importDuty = _tryParseMoney(line.split(':').last);
      } else if (normalizedLine.startsWith('vat')) {
        parsed.vat = _tryParseMoney(line.split(':').last);
      } else if (normalizedLine.startsWith('withholding tax') || normalizedLine.startsWith('wht')) {
        parsed.wht = _tryParseMoney(line.split(':').last);
      } else if (normalizedLine.startsWith('environmental levy')) {
        parsed.envLevy = _tryParseMoney(line.split(':').last);
      } else if (normalizedLine.startsWith('infrastructure levy')) {
        parsed.infra = _tryParseMoney(line.split(':').last);
      } else if (normalizedLine.startsWith('registration fee')) {
        parsed.regFee = _tryParseMoney(line.split(':').last);
      } else if (normalizedLine.startsWith('stamp duty')) {
        parsed.stamp = _tryParseMoney(line.split(':').last);
      } else if (normalizedLine.startsWith('reg form')) {
        parsed.regForm = _tryParseMoney(line.split(':').last);
      } else if (normalizedLine.startsWith('sheet used:')) {
        parsed.sheetUsed = line.substring(11).trim();
      } else if (normalizedLine.startsWith('vehicle category:')) {
        parsed.vehicleCategory = line.substring(17).trim();
      }
    }

    if (parsed.secondInstallment == null && parsed.taxesUra != null) {
      // Align with new definition: Registration Process = URA + Plates + Insurance + Agent
      parsed.registrationProcess = (parsed.taxesUra ?? 0) + (parsed.plates ?? 0) + (parsed.insurance ?? 0) + (parsed.agent ?? 0);
      parsed.secondInstallment = parsed.registrationProcess;
    }

    // Override sheetUsed based on actual environmental levy: if > 0, "with surcharge", else "without surcharge"
    if (parsed.envLevy != null && parsed.envLevy! > 0) {
      parsed.sheetUsed = 'with surcharge';
    } else if (parsed.envLevy != null && parsed.envLevy! == 0) {
      parsed.sheetUsed = 'without surcharge';
    }
    // If envLevy is null, keep the parsed sheetUsed value as-is

    return parsed;
  }

  static double? _tryParseMoney(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^0-9\.-]'), '');
    return double.tryParse(cleaned);
  }

  String? make;
  String? model;
  int? year;
  int? engineCc;
  String? fuelType;
  String? color;
  String? serialNumber;
  double? tonnage;

  // Phase 1
  String? phase1Mode; // Legacy - kept for backward compatibility
  double? cfMombasaUsd;
  double? clearanceUsd;
  double? cfKampalaUsd;
  double? ttUsd;
  double? phase1Rate;
  double? phase1TotalUgx;

  // Phase 2
  bool? includePhase2;
  bool? dutyFree;
  double? taxesUra;
  double? plates;
  double? insurance;
  double? agent;
  double? registrationProcess;
  double? secondInstallment;

  // Tax breakdown
  double? cv;
  double? idf;
  double? importDuty;
  double? vat;
  double? wht;
  double? envLevy;
  double? infra;
  double? regFee;
  double? stamp;
  double? regForm;
  String? sheetUsed;
  String? vehicleCategory;
}
/// An amount written the way a Ugandan invoice writes it, in words.
///
/// On the page for the same reason every printed invoice has carried it for a
/// century: the figure can be altered after signing and the words cannot.
class AmountWords {
  AmountWords._();

  static String ugx(num amount) => '${_numberToWords(amount.round())} only';

  static String _numberToWords(num amount) {
    const ones = [
      '', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine',
      'ten', 'eleven', 'twelve', 'thirteen', 'fourteen', 'fifteen', 'sixteen',
      'seventeen', 'eighteen', 'nineteen',
    ];
    const tens = [
      '', '', 'twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', 'eighty', 'ninety',
    ];
    int n = amount.round().abs();
    if (n == 0) return 'zero';
    String word(int v) {
      if (v == 0) return '';
      if (v < 20) return ones[v];
      if (v < 100) return '${tens[v ~/ 10]}${v % 10 != 0 ? ' ${ones[v % 10]}' : ''}';
      if (v < 1000) {
        final h = v ~/ 100;
        final r = v % 100;
        return '${ones[h]} hundred${r != 0 ? ' ${word(r)}' : ''}';
      }
      if (v < 1000000) {
        final th = v ~/ 1000;
        final r = v % 1000;
        return '${word(th)} thousand${r != 0 ? ' ${word(r)}' : ''}';
      }
      if (v < 1000000000) {
        final m = v ~/ 1000000;
        final r = v % 1000000;
        return '${word(m)} million${r != 0 ? ' ${word(r)}' : ''}';
      }
      final b = v ~/ 1000000000;
      final r = v % 1000000000;
      return '${word(b)} billion${r != 0 ? ' ${word(r)}' : ''}';
    }
    final s = word(n);
    return s.isEmpty ? 'zero' : '${s[0].toUpperCase()}${s.substring(1)}';
  }
}
