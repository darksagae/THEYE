import 'dart:io';

import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:theye_pos/theye_pos.dart';

import '../db/secondary_manager_database.dart';

/// Turns a [ResultSlip] into the document a parent receives.
///
/// One builder, two documents, because the two levels report differently and
/// pretending otherwise is what makes school software look foreign:
///
///  * **O-level** shows the component breakdown (continuous assessment and
///    examination), the achievement level with its descriptor, Project Work as
///    its own line, and **Result 1 or Result 2 with the reason spelled out**.
///  * **A-level** shows the paper count, the principal grade with its points,
///    subsidiaries separately, and a **total** — with no aggregate and no
///    division, because A-level never had them.
///
/// Neither prints an aggregate or a division. Both were removed from UCE with
/// the competency-based curriculum, and putting a number the ministry deleted
/// onto a document a parent receives would be worse than leaving a gap.
///
/// Plain black on white, and **ASCII only** — the built-in Helvetica the `pdf`
/// package uses has no glyph for an em dash and renders a tofu box, which
/// nobody notices until somebody is holding the paper.
class ResultSlipPdf {
  ResultSlipPdf._();

  static Future<String> save(ResultSlip slip) async {
    final bytes = await build(slip);
    final dir = await TheyeStorage.reportsDir();
    final file = File(p.join(dir.path, _filename(slip)));
    await file.writeAsBytes(bytes);
    return file.path;
  }

  static String _filename(ResultSlip slip) {
    String safe(String raw) =>
        raw.trim().replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-');
    return 'Result-${safe(slip.termName)}-${safe(slip.admissionNo)}'
        '-${safe(slip.studentName)}.pdf';
  }

  static Future<List<int>> build(ResultSlip slip) async {
    final profile = PosConfig.instance.profile;
    final document = pw.Document();
    final score = NumberFormat('#,##0.0');

    // The photograph, if there is one. Optional here as everywhere: a slip
    // without one is a slip, not a broken slip.
    pw.MemoryImage? photo;
    final photoPath = slip.photoPath;
    if (photoPath != null && photoPath.isNotEmpty) {
      final file = File(photoPath);
      if (await file.exists()) {
        photo = pw.MemoryImage(await file.readAsBytes());
      }
    }

    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (context) => [
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      profile.companyName.isEmpty
                          ? 'Result slip'
                          : profile.companyName,
                      style: pw.TextStyle(
                        fontSize: 20,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    if (profile.address.trim().isNotEmpty)
                      pw.Text(
                        profile.address,
                        style: const pw.TextStyle(fontSize: 10),
                      ),
                  ],
                ),
              ),
              if (photo != null)
                pw.Container(
                  width: 64,
                  height: 64,
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey500, width: 0.6),
                    image: pw.DecorationImage(
                      image: photo,
                      fit: pw.BoxFit.cover,
                    ),
                  ),
                ),
            ],
          ),
          pw.SizedBox(height: 4),
          pw.Divider(thickness: 1.4),
          pw.SizedBox(height: 12),

          pw.Text(
            slip.isALevel
                ? 'A-level result slip - ${slip.termName}'
                : 'O-level result slip - ${slip.termName}',
            style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 10),
          _facts([
            ('Student', slip.studentName),
            ('Admission no', slip.admissionNo),
            ('Class', slip.className.isEmpty ? '-' : slip.className),
          ]),
          pw.SizedBox(height: 18),

          if (slip.isALevel)
            _aLevelTable(slip, score)
          else
            _oLevelTable(slip, score),

          pw.SizedBox(height: 16),

          if (slip.isOLevel) ..._oLevelFooter(slip, score),
          if (slip.isALevel) ..._aLevelFooter(slip),

          if (slip.incompleteSubjects.isNotEmpty) ...[
            pw.SizedBox(height: 12),
            pw.Text(
              'Not all papers marked: ${slip.incompleteSubjects.join('; ')}',
              style: const pw.TextStyle(
                fontSize: 9,
                color: PdfColors.grey700,
              ),
            ),
          ],

          pw.SizedBox(height: 24),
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
    );

    return document.save();
  }

  /// O-level: the component split is shown, because a parent asking why a mark
  /// is what it is deserves to see that 20% of it came from school.
  static pw.Widget _oLevelTable(ResultSlip slip, NumberFormat score) {
    final componentNames = <String>{
      for (final line in slip.lines) ...line.components.keys,
    }.toList();

    return pw.TableHelper.fromTextArray(
      headers: ['Subject', ...componentNames, 'Mark', 'Grade', 'Means'],
      cellAlignments: {
        for (var i = 1; i <= componentNames.length + 1; i++)
          i: pw.Alignment.centerRight,
        componentNames.length + 2: pw.Alignment.center,
      },
      headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
      headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
      cellStyle: const pw.TextStyle(fontSize: 10),
      cellHeight: 20,
      data: [
        for (final line in slip.lines)
          [
            line.subject,
            for (final name in componentNames)
              line.components[name] == null
                  ? '-'
                  : score.format(line.components[name]),
            score.format(line.mark),
            line.grade,
            _descriptorFor(line.grade),
          ],
      ],
    );
  }

  /// The achievement-level descriptors, which are half the point of a
  /// competency scale — a bare letter says nothing about competence.
  static String _descriptorFor(String grade) => switch (grade) {
    'A' => 'Exceptional',
    'B' => 'Outstanding',
    'C' => 'Satisfactory',
    'D' => 'Basic',
    'E' => 'Elementary',
    _ => '-',
  };

  static pw.Widget _aLevelTable(ResultSlip slip, NumberFormat score) {
    return pw.TableHelper.fromTextArray(
      headers: const [
        'Subject',
        'Role',
        'Papers',
        'Mark',
        'Grade',
        'Points',
      ],
      cellAlignments: const {
        2: pw.Alignment.center,
        3: pw.Alignment.centerRight,
        4: pw.Alignment.center,
        5: pw.Alignment.centerRight,
      },
      headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
      headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
      cellStyle: const pw.TextStyle(fontSize: 10),
      cellHeight: 20,
      data: [
        for (final line in slip.lines)
          [
            line.subject,
            line.role,
            '${line.papersMarked}/${line.papersExpected}',
            score.format(line.mark),
            line.grade,
            line.points.round().toString(),
          ],
      ],
    );
  }

  static List<pw.Widget> _oLevelFooter(ResultSlip slip, NumberFormat score) {
    final qualified = slip.failedRules.isEmpty;
    return [
      _facts([
        ('Subjects', '${slip.lines.length} of ${slip.minSubjects} required'),
        (
          'Project Work',
          slip.projectWorkScore == null
              ? 'Not submitted'
              : '${score.format(slip.projectWorkScore)}'
                    '${slip.projectWorkTitle.isEmpty ? '' : '  -  ${slip.projectWorkTitle}'}',
        ),
        ('Average', score.format(slip.average)),
      ]),
      pw.SizedBox(height: 8),
      pw.Container(
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: PdfColors.grey600, width: 0.8),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              '${slip.resultCode}  -  ${slip.resultMeaning}',
              style: pw.TextStyle(
                fontSize: 12,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.SizedBox(height: 3),
            if (qualified)
              pw.Text(
                'Result 1 means the candidate qualifies for the certificate. '
                'It is not a division or a first grade.',
                style: const pw.TextStyle(
                  fontSize: 9,
                  color: PdfColors.grey700,
                ),
              )
            else
              // The reason, never just the verdict. A head teacher told
              // "Result 2" and nothing else cannot act on it.
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  for (final reason in slip.failedRules)
                    pw.Text(
                      '- $reason',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                ],
              ),
          ],
        ),
      ),
      pw.SizedBox(height: 8),
      pw.Text(
        'Grades are achievement levels describing competence. There is no '
        'aggregate and no division under this curriculum.',
        style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
      ),
    ];
  }

  static List<pw.Widget> _aLevelFooter(ResultSlip slip) {
    return [
      _facts([
        ('Principal passes', '${slip.principalPasses}'),
        (
          'Total points',
          '${slip.uacePoints}  (best ${slip.principalsCounted} principals '
              'plus subsidiaries)',
        ),
      ], bold: true),
      pw.SizedBox(height: 8),
      pw.Text(
        'Principal subjects are graded A=6 down to F=0, with O worth 1 as a '
        'subsidiary pass. Subsidiaries are worth 1 point from a distinction '
        'to a pass, and 0 for a fail.',
        style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
      ),
    ];
  }

  static pw.Widget _facts(List<(String, String)> rows, {bool bold = false}) =>
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          for (final (label, value) in rows)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 3),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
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
                  pw.Expanded(
                    child: pw.Text(
                      value,
                      style: pw.TextStyle(
                        fontSize: bold ? 12 : 11,
                        fontWeight: bold
                            ? pw.FontWeight.bold
                            : pw.FontWeight.normal,
                      ),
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
