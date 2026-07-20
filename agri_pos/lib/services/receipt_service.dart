import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../config/pos_config.dart';
import '../models/models.dart';

/// Simple, REAL receipt format — 80 mm thermal-roll style, nothing like the
/// car-sales invoice. Header carries the company profile from the wizard.
class ReceiptService {
  static final _money = NumberFormat('#,##0');

  static Future<Uint8List> build({
    required String receiptNo,
    required DateTime at,
    required String operator,
    required String channel,
    required List<CartItem> items,
    required double total,
    required double cashReceived,
    required double changeDue,
    String? loanCustomer,
    double loanBalance = 0,
  }) async {
    final p = PosConfig.instance.profile;
    final logo = await PosConfig.instance.logoBytes();
    final doc = pw.Document();

    pw.Widget line() => pw.Container(
        margin: const pw.EdgeInsets.symmetric(vertical: 3),
        height: 0.7,
        color: PdfColors.grey700);

    pw.Widget kv(String k, String v, {bool bold = false}) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(k,
                style: pw.TextStyle(
                    fontSize: 8,
                    fontWeight: bold ? pw.FontWeight.bold : null)),
            pw.Text(v,
                style: pw.TextStyle(
                    fontSize: 8,
                    fontWeight: bold ? pw.FontWeight.bold : null)),
          ],
        );

    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.roll80,
      margin: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          if (logo.isNotEmpty)
            pw.Center(
                child: pw.SizedBox(
                    height: 40,
                    child: pw.Image(pw.MemoryImage(logo),
                        fit: pw.BoxFit.contain))),
          pw.SizedBox(height: 4),
          pw.Center(
              child: pw.Text(p.companyName,
                  style: pw.TextStyle(
                      fontSize: 11, fontWeight: pw.FontWeight.bold))),
          if (p.addressLine.isNotEmpty)
            pw.Center(
                child: pw.Text(p.addressLine,
                    style: const pw.TextStyle(fontSize: 7),
                    textAlign: pw.TextAlign.center)),
          if (p.phone1.isNotEmpty)
            pw.Center(
                child: pw.Text('Tel: ${p.phone1}',
                    style: const pw.TextStyle(fontSize: 7))),
          line(),
          kv('Receipt', receiptNo),
          kv('Date', DateFormat('dd/MM/yyyy HH:mm').format(at)),
          kv('Served by', operator),
          kv('Payment', channel.toUpperCase()),
          line(),
          // Items: name on one line, qty x price = total under it.
          for (final it in items) ...[
            pw.Text(it.product.name,
                style: pw.TextStyle(
                    fontSize: 8, fontWeight: pw.FontWeight.bold)),
            kv('  ${_money.format(it.qty)} x ${_money.format(it.product.retailPrice)}',
                _money.format(it.total)),
          ],
          line(),
          kv('TOTAL (${p.currency})', _money.format(total), bold: true),
          if (channel != 'loan') ...[
            kv('Cash received', _money.format(cashReceived)),
            kv('Change due', _money.format(changeDue), bold: true),
          ] else ...[
            kv('Cash paid now', _money.format(cashReceived)),
            kv('Balance on loan', _money.format(loanBalance), bold: true),
            if (loanCustomer != null) kv('Customer', loanCustomer),
          ],
          line(),
          pw.Center(
              child: pw.Text(p.receiptFooter,
                  style: pw.TextStyle(
                      fontSize: 7, fontStyle: pw.FontStyle.italic),
                  textAlign: pw.TextAlign.center)),
          pw.SizedBox(height: 4),
          pw.Center(
              child: pw.Text('Powered by THEYE · software.7void.uk',
                  style: const pw.TextStyle(
                      fontSize: 6, color: PdfColors.grey600))),
        ],
      ),
    ));
    return doc.save();
  }

  static Future<void> print(Uint8List bytes) =>
      Printing.layoutPdf(onLayout: (_) => bytes);

  /// Barcode label for a product (used when the company answered YES to
  /// having a barcode label printer).
  static Future<Uint8List> productLabel(Product product) async {
    final doc = pw.Document();
    final data = product.barcode?.isNotEmpty == true
        ? product.barcode!
        : 'AGRI${product.id.toString().padLeft(6, '0')}';
    doc.addPage(pw.Page(
      pageFormat: const PdfPageFormat(
          50 * PdfPageFormat.mm, 30 * PdfPageFormat.mm,
          marginAll: 2 * PdfPageFormat.mm),
      build: (_) => pw.Column(
        mainAxisAlignment: pw.MainAxisAlignment.center,
        children: [
          pw.Text(product.name,
              style:
                  pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold),
              maxLines: 1),
          pw.SizedBox(height: 2),
          pw.BarcodeWidget(
              barcode: pw.Barcode.code128(),
              data: data,
              width: 120,
              height: 35,
              drawText: true,
              textStyle: const pw.TextStyle(fontSize: 6)),
          pw.SizedBox(height: 2),
          pw.Text(
              '${PosConfig.instance.profile.currency} ${_money.format(product.retailPrice)}',
              style:
                  pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
        ],
      ),
    ));
    return doc.save();
  }
}
