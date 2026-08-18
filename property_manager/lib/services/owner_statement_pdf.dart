import 'dart:io';

import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:theye_pos/theye_pos.dart';

import '../db/property_manager_database.dart';

/// The document a managing agent hands the landlord every month.
///
/// This is the one output that decides whether an agent buys the software at
/// all: rent and repairs they can do in a notebook, but a statement per owner
/// per month is the job. It carries the **agent's** name and address off their
/// own profile — the same one that heads their receipts — because the agent is
/// the one presenting it.
///
/// Plain black on white, like the school's report card and for the same
/// reason: it is printed and posted, not read on a screen.
class OwnerStatementPdf {
  OwnerStatementPdf._();

  static Future<String> save(OwnerStatement statement) async {
    final bytes = await build(statement);
    final dir = await TheyeStorage.reportsDir();
    final file = File(p.join(dir.path, _filename(statement)));
    await file.writeAsBytes(bytes);
    return file.path;
  }

  static String _filename(OwnerStatement s) {
    String safe(String raw) =>
        raw.trim().replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-');
    final month = DateFormat('yyyy-MM').format(s.from);
    return 'Statement-$month-${safe(s.propertyName)}.pdf';
  }

  static Future<List<int>> build(OwnerStatement s) async {
    final profile = PosConfig.instance.profile;
    final currency = profile.currency;
    final money = NumberFormat('#,##0');
    final date = DateFormat('d MMM yyyy');
    final document = pw.Document();

    String amount(double v) => '$currency ${money.format(v)}';

    document.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              profile.companyName.isEmpty
                  ? 'Owner statement'
                  : profile.companyName,
              style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
            ),
            if (profile.address.trim().isNotEmpty)
              pw.Text(profile.address, style: const pw.TextStyle(fontSize: 10)),
            pw.SizedBox(height: 4),
            pw.Divider(thickness: 1.4),
            pw.SizedBox(height: 12),

            pw.Text(
              // ASCII only: the pdf package's built-in Helvetica has no em
              // dash glyph and renders a tofu box in its place.
              'Owner statement - ${s.propertyName}',
              style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 10),
            _facts([
              if (s.ownerName.trim().isNotEmpty) ('Owner', s.ownerName),
              ('Period', '${date.format(s.from)} to ${date.format(s.to)}'),
            ]),
            pw.SizedBox(height: 18),

            pw.TableHelper.fromTextArray(
              headers: const ['Unit', 'Tenant', 'Rent collected'],
              cellAlignments: const {2: pw.Alignment.centerRight},
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
              cellHeight: 20,
              data: [
                for (final line in s.lines)
                  [
                    line.unit,
                    line.tenant.isEmpty ? 'Vacant' : line.tenant,
                    amount(line.collected),
                  ],
              ],
            ),
            pw.SizedBox(height: 18),

            _facts([
              ('Rent collected', amount(s.rentCollected)),
              ('Maintenance', '- ${amount(s.maintenance)}'),
              (
                'Management fee (${s.managementFeePercent.toStringAsFixed(1)}%)',
                '- ${amount(s.managementFee)}',
              ),
            ]),
            pw.SizedBox(height: 6),
            pw.Container(width: 300, height: 0.8, color: PdfColors.grey600),
            pw.SizedBox(height: 6),
            _facts([('Net due to owner', amount(s.netToOwner))], bold: true),

            pw.Spacer(),
            pw.Text(
              'Cash basis: rent collected in the period, not rent charged. '
              'Maintenance covers jobs closed in the period.',
              style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
            ),
            pw.SizedBox(height: 4),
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
                    width: 190,
                    child: pw.Text(
                      label,
                      style: pw.TextStyle(
                        fontSize: bold ? 11 : 10,
                        fontWeight:
                            bold ? pw.FontWeight.bold : pw.FontWeight.normal,
                        color: bold ? PdfColors.black : PdfColors.grey700,
                      ),
                    ),
                  ),
                  pw.Text(
                    value,
                    style: pw.TextStyle(
                      fontSize: bold ? 12 : 11,
                      fontWeight:
                          bold ? pw.FontWeight.bold : pw.FontWeight.normal,
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
}
