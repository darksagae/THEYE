import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../config/produce_config.dart';
import '../models/models.dart';

/// Prints a truck's weighing table exactly as recorded: blocks of 5 lines,
/// each with its balance, then the money summary for that seller and buyer.
class TruckSheetService {
  static final _money = NumberFormat('#,##0');

  static Future<Uint8List> build({
    required Map<String, dynamic> truck,
    required TruckTotals totals,
  }) async {
    final p = ProduceConfig.instance.profile;
    final logo = await ProduceConfig.instance.logoBytes();
    final doc = pw.Document();

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(24),
      build: (_) => [
        pw.Row(children: [
          if (logo.isNotEmpty)
            pw.Container(
                width: 46,
                height: 46,
                margin: const pw.EdgeInsets.only(right: 12),
                child: pw.Image(pw.MemoryImage(logo), fit: pw.BoxFit.contain)),
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(p.companyName,
                style: pw.TextStyle(
                    fontSize: 16, fontWeight: pw.FontWeight.bold)),
            if (p.addressLine.isNotEmpty)
              pw.Text(p.addressLine, style: const pw.TextStyle(fontSize: 9)),
            if (p.phone1.isNotEmpty)
              pw.Text('Tel: ${p.phone1}', style: const pw.TextStyle(fontSize: 9)),
          ]),
          pw.Spacer(),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: pw.BoxDecoration(border: pw.Border.all()),
            child: pw.Text(
                (truck['kind'] as String).toUpperCase(),
                style: pw.TextStyle(
                    fontSize: 13, fontWeight: pw.FontWeight.bold)),
          ),
        ]),
        pw.SizedBox(height: 10),
        pw.Table(border: pw.TableBorder.all(width: 0.6), children: [
          pw.TableRow(children: [
            _cell('Truck plate', bold: true),
            _cell(truck['truck_plate'] as String),
            _cell('Date', bold: true),
            _cell(DateFormat('dd MMM yyyy HH:mm')
                .format(DateTime.parse(truck['started_at'] as String))),
          ]),
          pw.TableRow(children: [
            _cell('Seller (farmer)', bold: true),
            _cell(truck['seller'] as String),
            _cell('Buyer', bold: true),
            _cell(truck['buyer'] as String),
          ]),
          pw.TableRow(children: [
            _cell('Commodity', bold: true),
            _cell(truck['commodity'] as String),
            _cell('Recorded by', bold: true),
            _cell(truck['operator'] as String),
          ]),
        ]),
        pw.SizedBox(height: 12),
        // The weighing blocks: 5 lines, then "=  balance", side by side.
        pw.Wrap(spacing: 10, runSpacing: 10, children: [
          for (var b = 0; b < totals.blocks.length; b++)
            pw.Container(
              width: 90,
              decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.6)),
              child: pw.Column(children: [
                for (final w in totals.blocks[b])
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(
                        horizontal: 6, vertical: 2),
                    decoration: const pw.BoxDecoration(
                        border: pw.Border(
                            bottom: pw.BorderSide(width: 0.3))),
                    alignment: pw.Alignment.centerRight,
                    child: pw.Text(_money.format(w),
                        style: const pw.TextStyle(fontSize: 10)),
                  ),
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                      horizontal: 6, vertical: 3),
                  color: PdfColors.grey300,
                  alignment: pw.Alignment.centerRight,
                  child: pw.Text(
                      '= ${_money.format(totals.blocks[b].fold(0.0, (a, w) => a + w))}',
                      style: pw.TextStyle(
                          fontSize: 10, fontWeight: pw.FontWeight.bold)),
                ),
              ]),
            ),
        ]),
        pw.SizedBox(height: 14),
        pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(border: pw.Border.all()),
          child: pw.Column(children: [
            _sumRow('Total bags', '${totals.bags}'),
            _sumRow('Total weight', '${_money.format(totals.totalKg)} kg'),
            _sumRow('Buying price per kg',
                '${p.currency} ${_money.format(totals.pricePerKg)}'),
            pw.Divider(),
            _sumRow('Amount payable to seller',
                '${p.currency} ${_money.format(totals.farmerAmount)}',
                bold: true),
            _sumRow(
                'Workers pay (bags < ${_money.format(p.bagThresholdKg)} kg @ ${_money.format(p.payBelowThreshold)}, '
                '≥ @ ${_money.format(p.payAtOrAboveThreshold)})',
                '${p.currency} ${_money.format(totals.workersPay)}',
                bold: true),
          ]),
        ),
        pw.SizedBox(height: 18),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text('Seller signature: ____________________',
              style: const pw.TextStyle(fontSize: 10)),
          pw.Text('Buyer signature: ____________________',
              style: const pw.TextStyle(fontSize: 10)),
        ]),
      ],
    ));
    return doc.save();
  }

  static pw.Widget _cell(String t, {bool bold = false}) => pw.Padding(
        padding: const pw.EdgeInsets.all(5),
        child: pw.Text(t,
            style: pw.TextStyle(
                fontSize: 9,
                fontWeight: bold ? pw.FontWeight.bold : null)),
      );

  static pw.Widget _sumRow(String k, String v, {bool bold = false}) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Flexible(
              child: pw.Text(k, style: const pw.TextStyle(fontSize: 10))),
          pw.Text(v,
              style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: bold ? pw.FontWeight.bold : null)),
        ],
      );

  static Future<void> print(Uint8List bytes) =>
      Printing.layoutPdf(onLayout: (_) => bytes);
}
