import 'dart:io';

import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:theye_pos/theye_pos.dart';

import '../db/campus_manager_database.dart';

/// Turns a [Transcript] into the document a graduate actually needs.
///
/// Same shape and the same rules as School's report card: plain black on
/// white, because it is printed and sealed rather than read on a screen, and
/// **ASCII only** — the built-in Helvetica the `pdf` package uses has no glyph
/// for an em dash and renders a tofu box, which nobody notices until somebody
/// is holding the paper.
///
/// It differs from a report card in the way that matters: it spans every
/// semester rather than one term, and it carries a credit-weighted CGPA rather
/// than an average. A retaken course appears **twice in the listing and once
/// in the CGPA**, and the footer says which attempt counted, because a
/// transcript that cannot be reconciled against the regulation is worse than
/// no transcript.
class TranscriptPdf {
  TranscriptPdf._();

  static Future<String> save(Transcript transcript) async {
    final bytes = await build(transcript);
    final dir = await TheyeStorage.reportsDir();
    final file = File(p.join(dir.path, _filename(transcript)));
    await file.writeAsBytes(bytes);
    return file.path;
  }

  static String _filename(Transcript t) {
    String safe(String raw) =>
        raw.trim().replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-');
    return 'Transcript-${safe(t.registrationNo)}-${safe(t.studentName)}.pdf';
  }

  static Future<List<int>> build(Transcript t) async {
    final profile = PosConfig.instance.profile;
    final document = pw.Document();
    final score = NumberFormat('#,##0.0');
    final gpa = NumberFormat('0.00');

    // Semesters in the order they were sat. The map is built in sort_key
    // order by the query, and Dart's LinkedHashMap keeps insertion order.
    final semesterNames = t.semesters.keys.toList();

    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (context) => [
          pw.Text(
            profile.companyName.isEmpty
                ? 'Academic transcript'
                : profile.companyName,
            style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
          ),
          if (profile.address.trim().isNotEmpty)
            pw.Text(profile.address, style: const pw.TextStyle(fontSize: 10)),
          pw.SizedBox(height: 4),
          pw.Divider(thickness: 1.4),
          pw.SizedBox(height: 12),

          pw.Text(
            'Academic transcript',
            style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 10),
          _facts([
            ('Student', t.studentName),
            ('Registration no', t.registrationNo),
            if (t.programme.isNotEmpty)
              ('Programme', t.programme.replaceAll('—', '-')),
            if (t.faculty.isNotEmpty) ('Faculty', t.faculty),
            ('Award', CampusDatabase.awardLabel(t.awardLevel)),
            ('Year of study', '${t.yearOfStudy}'),
            if (t.intake.isNotEmpty) ('Intake', t.intake),
            ('Study mode', t.studyMode),
          ]),
          pw.SizedBox(height: 16),

          for (final semester in semesterNames) ...[
            pw.Text(
              semester,
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headers: const [
                'Code',
                'Course',
                'CU',
                'Score',
                'Grade',
                'Points',
              ],
              cellAlignments: const {
                2: pw.Alignment.center,
                3: pw.Alignment.centerRight,
                4: pw.Alignment.center,
                5: pw.Alignment.centerRight,
              },
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.grey300,
              ),
              cellStyle: const pw.TextStyle(fontSize: 10),
              cellHeight: 18,
              data: [
                for (final line in t.semesters[semester]!)
                  [
                    line.code,
                    // The attempt is on the line rather than in a footnote,
                    // because a reader comparing two rows for the same course
                    // needs to know which is which without counting.
                    line.attempt > 1
                        ? '${line.name} (retake ${line.attempt})'
                        : line.category == 'audited'
                        ? '${line.name} (audited)'
                        : line.name,
                    // An audited course carries no credit unit, and printing
                    // one would suggest it counted toward the GPA.
                    line.category == 'audited' ? '-' : '${line.creditUnits}',
                    line.score == null ? '-' : score.format(line.score),
                    line.grade.isEmpty ? '-' : line.grade,
                    line.points == null ? '-' : gpa.format(line.points),
                  ],
              ],
            ),
            pw.SizedBox(height: 4),
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Text(
                'Semester GPA  ${gpa.format(t.gpaFor(semester))}',
                style: pw.TextStyle(
                  fontSize: 10,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
            pw.SizedBox(height: 14),
          ],

          pw.Divider(),
          pw.SizedBox(height: 6),
          _facts([
            ('Credits earned', '${t.creditsEarned}'),
            ('Cumulative GPA', gpa.format(t.cgpa)),
            (
              t.isClassified ? 'Classification' : 'Award',
              t.classificationLine,
            ),
          ], bold: true),

          pw.SizedBox(height: 24),
          pw.Text(
            'CGPA is weighted by credit units. Retaken courses are listed for '
            'every attempt and counted once, on the '
            '${t.retakeRule == CampusDatabase.retakeLast ? 'last' : 'best'} '
            'attempt. Audited courses carry no credit unit and are excluded '
            'from the GPA.',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
          ),
          if (!t.isClassified) ...[
            pw.SizedBox(height: 4),
            pw.Text(
              // Stated rather than left as a gap, so a reader does not take a
              // blank for an omission and go asking for the class.
              '${CampusDatabase.awardLabel(t.awardLevel)} awards are not '
              'classified. No class of award is conferred.',
              style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
            ),
          ],
          pw.SizedBox(height: 4),
          pw.Text(
            'Issued ${DateFormat('d MMMM yyyy').format(DateTime.now())}',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 24),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [_signature('Registrar'), _signature('Date')],
          ),
        ],
      ),
    );

    return document.save();
  }

  static pw.Widget _facts(List<(String, String)> rows, {bool bold = false}) =>
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          for (final (label, value) in rows)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 3),
              child: pw.Row(
                children: [
                  pw.SizedBox(
                    width: 130,
                    child: pw.Text(
                      label,
                      style: pw.TextStyle(
                        fontSize: bold ? 11 : 10,
                        fontWeight: bold
                            ? pw.FontWeight.bold
                            : pw.FontWeight.normal,
                        color: bold ? PdfColors.black : PdfColors.grey700,
                      ),
                    ),
                  ),
                  pw.Text(
                    value,
                    style: pw.TextStyle(
                      fontSize: bold ? 12 : 11,
                      fontWeight: bold
                          ? pw.FontWeight.bold
                          : pw.FontWeight.normal,
                    ),
                  ),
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
