import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'package:theye_receipts/theye_receipts.dart';

import '../config/pos_config.dart';
import '../models/models.dart';
import 'receipt_doc_builder.dart';

/// Simple, REAL receipt format — 80 mm thermal-roll style, nothing like the
/// car-sales invoice. Header carries the company profile from the wizard.
class ReceiptService {
  static final _money = NumberFormat('#,##0');

  /// The sale receipt, in whichever of the twenty designs the shop chose.
  ///
  /// The choice lives in `profile.receiptFormat` and is set under Settings.
  /// Everything below this method is the original single layout, kept because
  /// it is what the shop gets if its stored choice is one this release does
  /// not have — a design removed in an upgrade must not stop a till printing.
  static Future<Uint8List> build({
    required String receiptNo,
    required DateTime at,
    required String operator,
    required String channel,
    required List<CartItem> items,
    required double total,
    required double cashReceived,
    required double changeDue,
    double? subtotal,
    double discount = 0,
    String payMethod = '',
    List<({String channel, double amount})> splitLines = const [],
    String? loanCustomer,
    double loanBalance = 0,
    String pharmacist = '',
    String prescriptionNo = '',
    bool reprint = false,
  }) async {
    final doc = await ReceiptDocBuilder.sale(
      receiptNo: receiptNo,
      at: at,
      operator: operator,
      channel: channel,
      items: items,
      total: total,
      cashReceived: cashReceived,
      changeDue: changeDue,
      subtotal: subtotal,
      discount: discount,
      splitLines: splitLines,
      loanCustomer: loanCustomer,
      loanBalance: loanBalance,
      pharmacist: pharmacist,
      prescriptionNo: prescriptionNo,
      reprint: reprint,
    );
    return ReceiptPdfs.render(
      ReceiptFormatCatalog.byName(PosConfig.instance.profile.receiptFormat),
      doc,
    );
  }

  /// The original single layout. Unused while a shop's chosen design resolves,
  /// and deliberately kept rather than deleted: a credit note and a purchase
  /// order in this file still share its helpers.
  // ignore: unused_element
  static Future<Uint8List> _legacyBuild({
    required String receiptNo,
    required DateTime at,
    required String operator,
    required String channel,
    required List<CartItem> items,
    required double total,
    required double cashReceived,
    required double changeDue,
    double? subtotal,
    double discount = 0,
    String payMethod = '',
    List<({String channel, double amount})> splitLines = const [],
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
          if ([p.city, p.country].any((s) => s.isNotEmpty))
            pw.Center(
                child: pw.Text(
                    [p.city, p.country].where((s) => s.isNotEmpty).join(', '),
                    style: const pw.TextStyle(fontSize: 7))),
          if (p.phone1.isNotEmpty || p.phone2.isNotEmpty)
            pw.Center(
                child: pw.Text(
                    'Tel: ${[p.phone1, p.phone2].where((s) => s.isNotEmpty).join(' / ')}',
                    style: const pw.TextStyle(fontSize: 7))),
          if (p.taxEnabled && p.tin.isNotEmpty)
            pw.Center(
                child: pw.Text(
                    'TIN: ${p.tin}${p.trn.isNotEmpty ? '   TRN: ${p.trn}' : ''}',
                    style: const pw.TextStyle(fontSize: 7))),
          line(),
          kv('Receipt No.', receiptNo, bold: true),
          kv('Date', DateFormat('dd/MM/yyyy HH:mm').format(at)),
          kv('Served by', operator),
          kv(
              'Payment',
              payMethod.isEmpty
                  ? channel.toUpperCase()
                  : '${channel.toUpperCase()} · $payMethod'),
          line(),
          // Items: name on one line, qty x price = total under it.
          for (final it in items) ...[
            pw.Text(it.product.name,
                style: pw.TextStyle(
                    fontSize: 8, fontWeight: pw.FontWeight.bold)),
            // Batch and expiry print under every medicine — a pharmacy must
            // be able to trace a sold pack back to its batch.
            if (it.product.batchNo.isNotEmpty ||
                it.product.expiryDate != null)
              pw.Text(
                  '  ${[
                    if (it.product.batchNo.isNotEmpty)
                      'Batch ${it.product.batchNo}',
                    if (it.product.expiryDate != null)
                      'Exp ${DateFormat('MM/yyyy').format(it.product.expiryDate!)}',
                  ].join('   ')}',
                  style: const pw.TextStyle(
                      fontSize: 7, color: PdfColors.grey700)),
            kv('  ${_money.format(it.qty)} x ${_money.format(it.product.retailPrice)}',
                _money.format(it.total)),
          ],
          line(),
          if (discount > 0) ...[
            kv('Subtotal', _money.format(subtotal ?? (total + discount))),
            kv('Discount', '-${_money.format(discount)}'),
          ],
          kv('TOTAL (${p.currency})', _money.format(total), bold: true),
          if (channel == 'cash') ...[
            kv('Cash received', _money.format(cashReceived)),
            kv('Change due', _money.format(changeDue), bold: true),
          ] else if (channel == 'card' || channel == 'mobile') ...[
            kv('Paid (${channel.toUpperCase()})', _money.format(cashReceived),
                bold: true),
          ] else if (channel == 'split') ...[
            for (final leg in splitLines)
              kv('Paid ${leg.channel.toUpperCase()}',
                  _money.format(leg.amount)),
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

  /// A credit note for a return — same 80 mm roll as a receipt, but it clearly
  /// says REFUND and points back at the original receipt.
  static Future<Uint8List> buildCreditNote({
    required String creditNo,
    required String receiptNo,
    required DateTime at,
    required String operator,
    required String channel,
    required List<({String name, double qty, double unitPrice, double total})>
        items,
    required double refundTotal,
    String reason = '',
  }) async {
    final p = PosConfig.instance.profile;
    final logo = await PosConfig.instance.logoBytes();
    final doc = pw.Document();

    pw.Widget lineRule() => pw.Container(
        margin: const pw.EdgeInsets.symmetric(vertical: 3),
        height: 0.7,
        color: PdfColors.grey700);

    pw.Widget kv(String k, String v, {bool bold = false}) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(k,
                style: pw.TextStyle(
                    fontSize: 8, fontWeight: bold ? pw.FontWeight.bold : null)),
            pw.Text(v,
                style: pw.TextStyle(
                    fontSize: 8, fontWeight: bold ? pw.FontWeight.bold : null)),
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
          pw.Center(
              child: pw.Text('CREDIT NOTE — REFUND',
                  style: pw.TextStyle(
                      fontSize: 9, fontWeight: pw.FontWeight.bold))),
          lineRule(),
          kv('Credit No.', creditNo, bold: true),
          kv('Against receipt', receiptNo),
          kv('Date', DateFormat('dd/MM/yyyy HH:mm').format(at)),
          kv('Refunded by', operator),
          kv('Refund to', channel.toUpperCase()),
          lineRule(),
          for (final it in items) ...[
            pw.Text(it.name,
                style: pw.TextStyle(
                    fontSize: 8, fontWeight: pw.FontWeight.bold)),
            kv('  ${_money.format(it.qty)} x ${_money.format(it.unitPrice)}',
                _money.format(it.total)),
          ],
          lineRule(),
          kv('REFUND (${p.currency})', _money.format(refundTotal), bold: true),
          if (reason.trim().isNotEmpty) ...[
            pw.SizedBox(height: 2),
            pw.Text('Reason: ${reason.trim()}',
                style: const pw.TextStyle(fontSize: 7)),
          ],
          lineRule(),
          pw.Center(
              child: pw.Text('Powered by THEYE · software.7void.uk',
                  style: const pw.TextStyle(
                      fontSize: 6, color: PdfColors.grey600))),
        ],
      ),
    ));
    return doc.save();
  }

  /// A purchase order to a supplier — a full A4 document (not a till roll),
  /// with the company as buyer and a table of what is being ordered.
  static Future<Uint8List> buildPurchaseOrder({
    required String poNo,
    required String supplier,
    required DateTime at,
    required String operator,
    required List<({String name, double qty, double unitCost, double total})>
        items,
    required double totalCost,
    String note = '',
  }) async {
    final p = PosConfig.instance.profile;
    final logo = await PosConfig.instance.logoBytes();
    final doc = pw.Document();

    pw.Widget cell(String t, {bool bold = false, pw.TextAlign? align}) =>
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: pw.Text(t,
              textAlign: align,
              style: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: bold ? pw.FontWeight.bold : null)),
        );

    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text(p.companyName,
                    style: pw.TextStyle(
                        fontSize: 16, fontWeight: pw.FontWeight.bold)),
                if (p.addressLine.isNotEmpty)
                  pw.Text(p.addressLine, style: const pw.TextStyle(fontSize: 9)),
                if ([p.city, p.country].any((s) => s.isNotEmpty))
                  pw.Text(
                      [p.city, p.country].where((s) => s.isNotEmpty).join(', '),
                      style: const pw.TextStyle(fontSize: 9)),
                if (p.phone1.isNotEmpty || p.phone2.isNotEmpty)
                  pw.Text(
                      'Tel: ${[p.phone1, p.phone2].where((s) => s.isNotEmpty).join(' / ')}',
                      style: const pw.TextStyle(fontSize: 9)),
              ]),
              if (logo.isNotEmpty)
                pw.SizedBox(
                    height: 48,
                    child: pw.Image(pw.MemoryImage(logo),
                        fit: pw.BoxFit.contain)),
            ],
          ),
          pw.SizedBox(height: 16),
          pw.Text('PURCHASE ORDER',
              style:
                  pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text('PO No.: $poNo',
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
              pw.Text('Date: ${DateFormat('dd/MM/yyyy HH:mm').format(at)}',
                  style: const pw.TextStyle(fontSize: 9)),
              pw.Text('Raised by: $operator',
                  style: const pw.TextStyle(fontSize: 9)),
            ]),
            pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
              pw.Text('Supplier',
                  style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
              pw.Text(supplier.isEmpty ? '—' : supplier,
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
            ]),
          ]),
          pw.SizedBox(height: 14),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            columnWidths: const {
              0: pw.FlexColumnWidth(5),
              1: pw.FlexColumnWidth(1.5),
              2: pw.FlexColumnWidth(2),
              3: pw.FlexColumnWidth(2),
            },
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                children: [
                  cell('Item', bold: true),
                  cell('Qty', bold: true, align: pw.TextAlign.right),
                  cell('Unit cost', bold: true, align: pw.TextAlign.right),
                  cell('Total', bold: true, align: pw.TextAlign.right),
                ],
              ),
              for (final it in items)
                pw.TableRow(children: [
                  cell(it.name),
                  cell(_money.format(it.qty), align: pw.TextAlign.right),
                  cell(_money.format(it.unitCost), align: pw.TextAlign.right),
                  cell(_money.format(it.total), align: pw.TextAlign.right),
                ]),
              pw.TableRow(children: [
                cell(''),
                cell(''),
                cell('TOTAL (${p.currency})', bold: true, align: pw.TextAlign.right),
                cell(_money.format(totalCost), bold: true, align: pw.TextAlign.right),
              ]),
            ],
          ),
          if (note.trim().isNotEmpty) ...[
            pw.SizedBox(height: 12),
            pw.Text('Note: ${note.trim()}', style: const pw.TextStyle(fontSize: 9)),
          ],
          pw.SizedBox(height: 30),
          pw.Text('Authorised by: ______________________',
              style: const pw.TextStyle(fontSize: 10)),
          pw.Spacer(),
          pw.Center(
              child: pw.Text('Powered by THEYE · software.7void.uk',
                  style: const pw.TextStyle(
                      fontSize: 7, color: PdfColors.grey600))),
        ],
      ),
    ));
    return doc.save();
  }

  /// Barcode label for a product (used when the company answered YES to
  /// having a barcode label printer).
  static Future<Uint8List> productLabel(Product product) async {
    final doc = pw.Document();
    final data = product.barcode?.isNotEmpty == true
        ? product.barcode!
        : 'PHR${product.id.toString().padLeft(6, '0')}';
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
