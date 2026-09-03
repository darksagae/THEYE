import 'dart:io';

import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:theye_pos/theye_pos.dart';

import '../db/school_manager_database.dart';

/// Turns a [ReportCard] into a document the school can hand to a parent.
///
/// Deliberately plain — black on white, no glass, no gradient. The app's theme
/// is for a screen in an office; this is printed on whatever is in the tray of
/// a school's laser printer, and a dark background would empty the toner
/// cartridge in a term.
///
/// The school's own name and address come from [PosConfig], the same profile
/// that heads their receipts. Nothing here is branded THEYE: a parent should
/// see their child's school on it and no one else.
class ReportCardPdf {
  ReportCardPdf._();

  /// Writes the card to the company's `reports/` folder and returns the path.
  ///
  /// Saved rather than only sent to a printer, because a school that reprints
  /// a lost card in March should not have to re-enter the marks — and because
  /// a printer is the one piece of hardware that is never working on the day
  /// reports go out.
  static Future<String> save(ReportCard card) async {
    final bytes = await build(card);
    final dir = await TheyeStorage.reportsDir();
    final file = File(p.join(dir.path, _filename(card)));
    await file.writeAsBytes(bytes);
    return file.path;
  }

  /// `Report-2026T2-ADM001-Grace-Nakato.pdf` — sorts by term, then by
  /// admission number, and is still recognisable in a folder of four hundred.
  static String _filename(ReportCard card) {
    String safe(String raw) =>
        raw.trim().replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-');
    return 'Report-${safe(card.term)}-${safe(card.admissionNo)}'
        '-${safe(card.studentName)}.pdf';
  }

  static Future<List<int>> build(ReportCard card) async {
    final profile = PosConfig.instance.profile;
    final document = pw.Document();
    final money = NumberFormat('#,##0.0');

    document.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              profile.companyName.isEmpty ? 'Report card' : profile.companyName,
              style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
            ),
            if (profile.address.trim().isNotEmpty)
              pw.Text(profile.address, style: const pw.TextStyle(fontSize: 10)),
            pw.SizedBox(height: 4),
            pw.Divider(thickness: 1.4),
            pw.SizedBox(height: 12),

            pw.Text(
              // ASCII only in this file. The built-in Helvetica the pdf
              // package uses has no glyph for an em dash and renders a tofu
              // box in its place — which is exactly the sort of thing nobody
              // sees until a parent is holding the paper.
              'Report card - ${card.term}',
              style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 10),
            _facts([
              ('Student', card.studentName),
              ('Admission no', card.admissionNo),
              (
                card.school.classNoun,
                card.className.isEmpty ? '-' : card.className,
              ),
            ]),
            pw.SizedBox(height: 18),

            pw.TableHelper.fromTextArray(
              headers: const ['Subject', 'Score', 'Grade'],
              cellAlignments: const {
                1: pw.Alignment.centerRight,
                2: pw.Alignment.center,
              },
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
              cellHeight: 22,
              data: [
                for (final line in card.lines)
                  [
                    line.subject,
                    money.format(line.score),
                    card.gradeFor(line.score),
                  ],
              ],
            ),
            pw.SizedBox(height: 18),

            _facts([
              ('Average', '${money.format(card.average)}  (${card.grade})'),
              // The word follows the school: a secondary school says stream.
              ('Position in ${card.school.classNoun.toLowerCase()}',
                  card.positionText),
              ('Subjects marked', '${card.lines.length}'),
              // Aggregate and division are printed only where they still
              // exist. UNEB removed both from UCE with the competency-based
              // curriculum, and printing them on a secondary card would be
              // inventing a number the ministry deleted.
              if (card.aggregate case final aggregate?)
                (
                  'Aggregate (best ${card.school.aggregateSubjects})',
                  '$aggregate',
                ),
              if (card.division case final division?) ('Division', division),
            ]),

            pw.Spacer(),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                _signature('Class teacher'),
                _signature('Head teacher'),
              ],
            ),
            pw.SizedBox(height: 10),
            pw.Text(
              'Issued ${DateFormat('d MMMM yyyy').format(DateTime.now())}',
              style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
            ),
          ],
        ),
      ),
    );

    return document.save();
  }

  static pw.Widget _facts(List<(String, String)> rows) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      for (final (label, value) in rows)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 3),
          child: pw.Row(
            children: [
              pw.SizedBox(
                width: 120,
                child: pw.Text(
                  label,
                  style: const pw.TextStyle(
                    fontSize: 10,
                    color: PdfColors.grey700,
                  ),
                ),
              ),
              pw.Text(value, style: const pw.TextStyle(fontSize: 11)),
            ],
          ),
        ),
    ],
  );

  static pw.Widget _signature(String label) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Container(width: 180, height: 0.8, color: PdfColors.grey600),
      pw.SizedBox(height: 3),
      pw.Text(
        label,
        style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
      ),
    ],
  );
}
