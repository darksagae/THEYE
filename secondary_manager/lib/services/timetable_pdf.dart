import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:theye_pos/theye_pos.dart';

/// The timetable, printed as a table.
///
/// A timetable that lives only on a screen is not a timetable. It goes on a
/// staffroom wall, in a class file, and into a teacher's hand — so it prints
/// landscape, one sheet, with the same shape it has on screen: **a time column
/// down the left, a column per day, and break and lunch drawn as bands across
/// the full width**. That last part is not decoration. It is how anyone reads
/// a timetable: you find break, then count outwards.
///
/// Two documents from one builder, because they answer different questions
/// from the same rows:
///
///  * **A class timetable** names the teacher in each cell — the class knows
///    what it is doing, and wants to know who with.
///  * **A teacher timetable** names the class instead. It is the sheet a
///    teacher is handed at the start of term.
///
/// Same ASCII-only rule as the result slip: the built-in Helvetica has no
/// glyph for an em dash and renders a tofu box that nobody notices until
/// somebody is holding the paper.
class TimetablePdf {
  TimetablePdf._();

  static Future<String> saveClass({
    required String className,
    required List<Map<String, Object?>> periods,
    required Map<(int, int), Map<String, Object?>> slots,
    required List<String> days,
  }) => _save(
    title: 'Class timetable',
    subject: className,
    periods: periods,
    slots: slots,
    days: days,
    byTeacher: false,
  );

  static Future<String> saveTeacher({
    required String teacherName,
    required List<Map<String, Object?>> periods,
    required Map<(int, int), Map<String, Object?>> slots,
    required List<String> days,
  }) => _save(
    title: 'Teacher timetable',
    subject: teacherName,
    periods: periods,
    slots: slots,
    days: days,
    byTeacher: true,
  );

  static Future<String> _save({
    required String title,
    required String subject,
    required List<Map<String, Object?>> periods,
    required Map<(int, int), Map<String, Object?>> slots,
    required List<String> days,
    required bool byTeacher,
  }) async {
    final bytes = await build(
      title: title,
      subject: subject,
      periods: periods,
      slots: slots,
      days: days,
      byTeacher: byTeacher,
    );
    final dir = await TheyeStorage.reportsDir();
    final safe = '$title-$subject'.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-');
    final file = File(p.join(dir.path, '$safe.pdf'));
    await file.writeAsBytes(bytes);
    return file.path;
  }

  static Future<List<int>> build({
    required String title,
    required String subject,
    required List<Map<String, Object?>> periods,
    required Map<(int, int), Map<String, Object?>> slots,
    required List<String> days,
    required bool byTeacher,
  }) async {
    final profile = PosConfig.instance.profile;
    final document = pw.Document();

    const border = pw.TableBorder(
      left: pw.BorderSide(color: PdfColors.grey600, width: 0.6),
      right: pw.BorderSide(color: PdfColors.grey600, width: 0.6),
      top: pw.BorderSide(color: PdfColors.grey600, width: 0.6),
      bottom: pw.BorderSide(color: PdfColors.grey600, width: 0.6),
      horizontalInside: pw.BorderSide(color: PdfColors.grey500, width: 0.4),
      verticalInside: pw.BorderSide(color: PdfColors.grey500, width: 0.4),
    );

    // **MultiPage, not Page.** A fixed `pw.Page` whose table is one row too
    // tall renders *nothing at all* -- no header, no rows, just a letterhead
    // -- and a school would only find out when the sheet came off the
    // printer. A week of long subject names does overflow. MultiPage splits
    // instead, and the header row repeats onto the second sheet.
    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(28),
        footer: (context) => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 8),
          child: pw.Text(
            'Generated ${DateTime.now().toIso8601String().substring(0, 16)}'
            '  -  ${byTeacher ? 'cells show the class' : 'cells show the teacher'}',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
          ),
        ),
        build: (context) => [
          pw.Text(
            profile.companyName.isEmpty ? title : profile.companyName,
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          if (profile.address.trim().isNotEmpty)
            pw.Text(profile.address, style: const pw.TextStyle(fontSize: 9)),
          pw.SizedBox(height: 3),
          pw.Divider(thickness: 1.2),
          pw.SizedBox(height: 6),
          pw.Text(
            '$title - $subject',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          pw.Table(
            border: border,
            columnWidths: {
              0: const pw.FixedColumnWidth(60),
              for (var i = 1; i <= days.length; i++)
                i: const pw.FlexColumnWidth(),
            },
            children: [
              _headerRow(days),
              for (final period in periods)
                _periodRow(
                  period: period,
                  slots: slots,
                  days: days,
                  byTeacher: byTeacher,
                ),
            ],
          ),
        ],
      ),
    );

    return document.save();
  }

  static pw.TableRow _headerRow(List<String> days) => pw.TableRow(
    // Repeated on a continuation sheet: a column of times with no day names
    // over it is unreadable.
    repeat: true,
    decoration: const pw.BoxDecoration(color: PdfColors.grey300),
    children: [
      _cell('Time', bold: true, align: pw.TextAlign.center),
      for (final day in days)
        _cell(day, bold: true, align: pw.TextAlign.center),
    ],
  );

  static pw.TableRow _periodRow({
    required Map<String, Object?> period,
    required Map<(int, int), Map<String, Object?>> slots,
    required List<String> days,
    required bool byTeacher,
  }) {
    final kind = (period['kind'] ?? 'lesson') as String;
    final time = '${period['starts_at']}\n${period['ends_at']}';

    // Break and lunch read as one stripe across the whole width. `pw.Table`
    // has no column span, so the row is shaded end to end and the word is put
    // in the middle column rather than repeated in every one -- which is what
    // a printed timetable looks like, and how anyone finds their place on it.
    if (kind != 'lesson') {
      final middle = (days.length - 1) ~/ 2;
      return pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfColors.grey200),
        children: [
          _cell(time, align: pw.TextAlign.center),
          for (var i = 0; i < days.length; i++)
            if (i == middle)
              pw.Container(
                alignment: pw.Alignment.center,
                padding: const pw.EdgeInsets.symmetric(vertical: 6),
                child: pw.Text(
                  kind.toUpperCase(),
                  style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                    letterSpacing: 2,
                  ),
                ),
              )
            else
              pw.SizedBox(height: 18),
        ],
      );
    }

    final periodId = period['id'] as int;
    return pw.TableRow(
      children: [
        _cell(time, align: pw.TextAlign.center),
        for (var day = 1; day <= days.length; day++)
          _slotCell(slots[(day, periodId)], byTeacher: byTeacher),
      ],
    );
  }

  static pw.Widget _slotCell(
    Map<String, Object?>? slot, {
    required bool byTeacher,
  }) {
    if (slot == null) {
      return pw.Container(
        height: 30,
        alignment: pw.Alignment.center,
        child: pw.Text(
          '-',
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
        ),
      );
    }

    final second = byTeacher
        ? (slot['class_name'] ?? '') as String
        : (slot['teacher_name'] ?? 'unassigned') as String;
    final room = (slot['room'] ?? '') as String;

    return pw.Container(
      constraints: const pw.BoxConstraints(minHeight: 30),
      padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        mainAxisAlignment: pw.MainAxisAlignment.center,
        children: [
          pw.Text(
            _ascii((slot['subject_name'] ?? '') as String),
            style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
          ),
          pw.Text(
            _ascii(second),
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey800),
          ),
          if (room.isNotEmpty)
            pw.Text(
              _ascii(room),
              style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700),
            ),
        ],
      ),
    );
  }

  static pw.Widget _cell(
    String text, {
    bool bold = false,
    pw.TextAlign align = pw.TextAlign.left,
  }) => pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
    child: pw.Text(
      _ascii(text),
      textAlign: align,
      style: pw.TextStyle(
        fontSize: 8,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      ),
    ),
  );

  /// The built-in Helvetica has no glyph beyond Latin-1 and draws a tofu box
  /// instead. A school's subject names come from a keyboard, so this is cheap
  /// insurance rather than a real transformation.
  static String _ascii(String raw) =>
      raw.replaceAll('—', '-').replaceAll('–', '-').replaceAll('·', '-');
}
