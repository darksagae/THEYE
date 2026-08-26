import 'dart:convert';
import 'dart:typed_data';

import 'dart:io';

import 'package:test/test.dart';
import 'package:theye_receipts/theye_receipts.dart';

/// Read back so the ASCII guard below checks what actually ships, rather than
/// a copy of it that can drift.
final partsSource = File('lib/src/parts.dart').readAsStringSync();
final pdfsSource = File('lib/src/receipt_pdfs.dart').readAsStringSync();

ReceiptDoc doc({
  bool taxEnabled = true,
  double vatRate = 18,
  List<ReceiptSection> sections = const [],
  bool reprint = false,
}) =>
    ReceiptDoc(
      company: ReceiptCompany(
        name: 'Nakawa Family Pharmacy',
        addressLine: 'Shop 4, Nakawa Market',
        phone: '+256 772 445 189',
        tin: '1002345678',
        taxEnabled: taxEnabled,
        vatRate: vatRate,
      ),
      title: 'SALES RECEIPT',
      number: 'RCP-0041782',
      at: DateTime(2026, 8, 26, 14, 32),
      operator: 'Achen G.',
      station: 'counter 2',
      lines: const [
        ReceiptLine(name: 'Amoxicillin 500mg', qty: 21, unitPrice: 850, total: 17850, note: 'Batch AMX-2291'),
        ReceiptLine(name: 'Paracetamol 500mg', qty: 20, unitPrice: 200, total: 4000),
      ],
      total: 21850,
      cashReceived: 25000,
      changeDue: 3150,
      payments: const [(method: 'cash', amount: 25000)],
      sections: sections,
      reprint: reprint,
    );

/// A PDF's declared page box, so a test can tell a real page from an
/// unresolved one.
({double width, double height})? mediaBox(Uint8List bytes) {
  final text = latin1.decode(bytes, allowInvalid: true);
  final m = RegExp(r'/MediaBox\s*\[\s*([\d.]+)\s+([\d.]+)\s+([\d.]+)\s+(\S+?)\s*\]').firstMatch(text);
  if (m == null) return null;
  final h = double.tryParse(m.group(4)!);
  if (h == null) return null;
  return (width: double.parse(m.group(3)!), height: h);
}

void main() {
  group('the catalogue', () {
    test('offers twenty designs, each named once', () {
      expect(ReceiptFormatCatalog.all, hasLength(20));
      expect(ReceiptFormatCatalog.all.map((f) => f.id).toSet(), hasLength(20));
      expect(ReceiptFormatCatalog.all.map((f) => f.title).toSet(), hasLength(20));
    });

    test('covers every id in the enum', () {
      // A design in the enum with no catalogue entry would be selectable in
      // settings and unnamed on screen.
      expect(
        ReceiptFormatCatalog.all.map((f) => f.id).toSet(),
        ReceiptFormatId.values.toSet(),
      );
    });

    test('spreads across four paper sizes', () {
      // The reason twenty is achievable: eighty millimetres of roll does not
      // hold twenty distinct layouts.
      expect(ReceiptFormatCatalog.onPaper(ReceiptPaper.roll80), hasLength(10));
      expect(ReceiptFormatCatalog.onPaper(ReceiptPaper.roll58), hasLength(4));
      expect(ReceiptFormatCatalog.onPaper(ReceiptPaper.a5), hasLength(4));
      expect(ReceiptFormatCatalog.onPaper(ReceiptPaper.a4), hasLength(2));
    });

    test('an unknown stored name falls back rather than throwing', () {
      // A design removed in a later release must not stop a till printing.
      expect(ReceiptFormatCatalog.byName('nonesuch'), ReceiptFormatId.classicRoll);
      expect(ReceiptFormatCatalog.byName('boldTotal'), ReceiptFormatId.boldTotal);
    });
  });

  group('every design renders a real receipt', () {
    for (final f in ReceiptFormatCatalog.all) {
      test('${f.id.name} produces a page with a finite height', () async {
        final bytes = await ReceiptPdfs.render(f.id, doc());
        final box = mediaBox(bytes);

        expect(box, isNotNull, reason: 'no page box at all');
        // The bug this catches: a roll format is 80mm by infinity, and only
        // `Page` resolves that into a real height. Left unresolved the file
        // carries `/MediaBox [0 0 226.77 Infinity]`, which Ghostscript will
        // not open and a thermal driver will not print.
        expect(box!.height.isFinite, isTrue,
            reason: '${f.id.name} has an unresolved page height');
        expect(box.height, greaterThan(50));
        expect(box.width, greaterThan(50));
      });

      test('${f.id.name} is not a shell', () async {
        // The failure worth guarding: a design that renders a header and then
        // forgets the sale. Twenty designs is twenty chances at it.
        final full = await ReceiptPdfs.render(f.id, doc());
        final empty = await ReceiptPdfs.render(
          f.id,
          ReceiptDoc(
            company: const ReceiptCompany(name: 'Nakawa Family Pharmacy'),
            title: 'SALES RECEIPT',
            number: 'RCP-1',
            at: DateTime(2026, 8, 26),
            operator: 'A',
            lines: const [],
            total: 0,
          ),
        );
        expect(full.length, greaterThan(empty.length),
            reason: '${f.id.name} renders the same with a sale and without one');
      });
    }
  });

  group('what the receipt works out for itself', () {
    test('backs VAT out of the total rather than adding it on', () {
      // The price on a Ugandan shelf already carries the tax.
      final d = doc();
      expect(d.vat, closeTo(21850 * 18 / 118, 0.01));
      expect(d.vat, lessThan(d.total));
    });

    test('a shop that is not VAT registered never mentions tax', () {
      final d = doc(taxEnabled: false);
      expect(d.showsTax, isFalse);
      expect(d.vat, 0);
    });

    test('a zero rate is not a tax line either', () {
      expect(doc(vatRate: 0).showsTax, isFalse);
    });

    test('counts units, not lines', () {
      expect(doc().itemCount, 41);
    });

    test('subtotals from the lines when none was given', () {
      expect(doc().lineSubtotal, 21850);
    });

    test('the verification payload carries enough to find the sale', () {
      final p = doc().verificationPayload;
      expect(p, contains('RCP-0041782'));
      expect(p, contains('TIN:1002345678'));
      expect(p, contains('2026-08-26'));
    });

    test('an unregistered shop puts no TIN in the QR', () {
      expect(doc(taxEnabled: false).verificationPayload, isNot(contains('TIN:')));
    });

    test('initials fall back to two letters, and to CO for nothing', () {
      expect(const ReceiptCompany(name: 'Nakawa Family Pharmacy').initials, 'NF');
      expect(const ReceiptCompany(name: '').initials, 'CO');
    });
  });

  group('what a till adds for itself reaches every design', () {
    final withSection = doc(sections: const [
      ReceiptSection(
        title: 'Dispensed by',
        rows: [(label: 'Pharmacist', value: 'Achen Grace, PSU/4471')],
      ),
    ]);

    for (final f in ReceiptFormatCatalog.all) {
      test('${f.id.name} grows when a till adds a block', () async {
        // A pharmacy's dispenser, an agrovet's loan balance, a restaurant's
        // table number. A design cannot opt out of carrying them.
        final without = await ReceiptPdfs.render(f.id, doc());
        final with_ = await ReceiptPdfs.render(f.id, withSection);
        expect(with_.length, greaterThan(without.length),
            reason: '${f.id.name} ignored a till section');
      });
    }

    test('nothing printable falls outside ASCII', () {
      // Courier and Helvetica are PDF base-14 faces: always present, nothing
      // to bundle, nothing to fetch — and no Unicode at all. A character
      // outside ASCII draws as nothing, silently, so "REPRINT — NOT A SECOND
      // SALE" would print as "REPRINT  NOT A SECOND SALE". The car sales
      // invoices had exactly this fault; this is the guard against these
      // twenty acquiring it.
      for (final source in [partsSource, pdfsSource]) {
        // Comments are stripped first. Prose above the code is allowed its em
        // dashes; only what reaches a PDF has to stay in ASCII.
        final code = source
            .split('\n')
            .where((l) => !l.trimLeft().startsWith('//'))
            .join('\n');
        for (final match in RegExp("'([^'\n]*)'").allMatches(code)) {
          final literal = match.group(1)!;
          final outside = literal.runes.where((r) => r > 127).toList();
          expect(outside, isEmpty,
              reason: 'unprintable character in "$literal"');
        }
      }
    });

    test('a reprint says so on its face', () async {
      final plain = await ReceiptPdfs.render(ReceiptFormatId.classicRoll, doc());
      final again = await ReceiptPdfs.render(ReceiptFormatId.classicRoll, doc(reprint: true));
      expect(again.length, greaterThan(plain.length));
    });
  });
}
