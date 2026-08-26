import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'parts.dart';
import 'receipt_doc.dart';
import 'receipt_format.dart';

/// The twenty designs.
///
/// Every one is a composition of [Parts]. That is deliberate and it is the
/// whole point: a design chooses arrangement, emphasis and paper — it does not
/// choose whether the customer is told what they paid or what their change
/// was. A design that free-handed its own item table would eventually be a
/// design missing a line, and nobody would notice until a customer did.
class ReceiptPdfs {
  ReceiptPdfs._();

  static Future<Uint8List> render(ReceiptFormatId format, ReceiptDoc doc) async {
    final info = ReceiptFormatCatalog.infoFor(format);
    final pdf = pw.Document();

    // A roll gets a Page and a sheet gets a MultiPage, and the difference is
    // not stylistic.
    //
    // A roll format has no height — `PdfPageFormat.roll80` is 80 mm wide by
    // infinity — and it is `Page` that measures the content and resolves that
    // into a real page box. `MultiPage` leaves it unresolved, and the file
    // then carries `/MediaBox [0 0 226.77 Infinity]`, which Ghostscript
    // refuses to open and a thermal driver will not print. Found by rendering
    // one and trying to look at it.
    //
    // A5 and A4 are the opposite case: they have a fixed height, so a long
    // basket needs MultiPage or the last few items are silently clipped.
    if (info.paper == ReceiptPaper.roll80 || info.paper == ReceiptPaper.roll58) {
      pdf.addPage(
        pw.Page(
          pageFormat: _paper(info.paper),
          margin: _margin(info.paper),
          build: (_) => _build(format, doc),
        ),
      );
    } else {
      pdf.addPage(
        pw.MultiPage(
          pageFormat: _paper(info.paper),
          margin: _margin(info.paper),
          build: (_) => [_build(format, doc)],
        ),
      );
    }
    return pdf.save();
  }

  static PdfPageFormat _paper(ReceiptPaper p) => switch (p) {
        // roll80/roll58 are the pdf package's own roll formats: fixed width,
        // and as tall as the content needs.
        ReceiptPaper.roll80 => PdfPageFormat.roll80,
        ReceiptPaper.roll58 => PdfPageFormat.roll57,
        ReceiptPaper.a5 => PdfPageFormat.a5,
        ReceiptPaper.a4 => PdfPageFormat.a4,
      };

  static pw.EdgeInsets _margin(ReceiptPaper p) => switch (p) {
        ReceiptPaper.roll80 => const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        ReceiptPaper.roll58 => const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        ReceiptPaper.a5 => const pw.EdgeInsets.all(24),
        ReceiptPaper.a4 => const pw.EdgeInsets.all(36),
      };

  static pw.Widget _build(ReceiptFormatId f, ReceiptDoc d) => switch (f) {
        ReceiptFormatId.classicRoll => _classicRoll(d),
        ReceiptFormatId.compactRoll => _compactRoll(d),
        ReceiptFormatId.boldTotal => _boldTotal(d),
        ReceiptFormatId.ruledSections => _ruledSections(d),
        ReceiptFormatId.minimalRoll => _minimalRoll(d),
        ReceiptFormatId.starBorder => _starBorder(d),
        ReceiptFormatId.indentedItems => _indentedItems(d),
        ReceiptFormatId.taxForward => _taxForward(d),
        ReceiptFormatId.merchantCopy => _merchantCopy(d),
        ReceiptFormatId.qrFooter => _qrFooter(d),
        ReceiptFormatId.narrowClassic => _narrow(d, stacked: false, qr: false),
        ReceiptFormatId.narrowCompact => _narrowCompact(d),
        ReceiptFormatId.narrowStacked => _narrow(d, stacked: true, qr: false),
        ReceiptFormatId.narrowQr => _narrow(d, stacked: false, qr: true),
        ReceiptFormatId.halfSheet => _halfSheet(d, boxed: false),
        ReceiptFormatId.halfSheetBoxed => _halfSheet(d, boxed: true),
        ReceiptFormatId.halfSheetLetterhead => _halfSheetLetterhead(d),
        ReceiptFormatId.halfSheetTable => _halfSheetTable(d),
        ReceiptFormatId.fullTaxInvoice => _fullTaxInvoice(d),
        ReceiptFormatId.fullLetterhead => _fullLetterhead(d),
      };

  static pw.Widget _col(List<pw.Widget> children) =>
      pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: children);

  // ============================================================ 80 mm roll

  static pw.Widget _classicRoll(ReceiptDoc d) => _col([
        ...Parts.letterhead(d),
        Parts.rule(heavy: true),
        Parts.centre(d.title, size: 8.6, bold: true),
        Parts.rule(),
        ...Parts.meta(d),
        Parts.rule(heavy: true),
        ...Parts.itemTable(d),
        Parts.rule(),
        ...Parts.totals(d),
        Parts.rule(heavy: true),
        ...Parts.payment(d),
        ...Parts.sections(d),
        Parts.rule(),
        Parts.qr(d),
        pw.SizedBox(height: 4),
        ...Parts.footer(d),
      ]);

  /// Everything the classic says on roughly a third less roll: no logo, one
  /// rule instead of two, tighter type, and the QR dropped.
  static pw.Widget _compactRoll(ReceiptDoc d) => _col([
        ...Parts.letterhead(d, nameSize: 9, showLogo: false),
        Parts.rule(),
        ...Parts.meta(d, size: 6.2),
        Parts.rule(),
        ...Parts.itemTable(d, size: 7),
        Parts.rule(),
        ...Parts.totals(d, size: 7, totalSize: 9.5),
        ...Parts.payment(d, size: 7),
        ...Parts.sections(d, size: 6.4),
        pw.SizedBox(height: 3),
        ...Parts.footer(d),
      ]);

  static pw.Widget _boldTotal(ReceiptDoc d) => _col([
        ...Parts.letterhead(d),
        Parts.rule(heavy: true),
        Parts.centre(d.title, size: 8.6, bold: true),
        ...Parts.meta(d),
        Parts.rule(),
        ...Parts.itemTable(d),
        Parts.rule(),
        ...Parts.totals(d, totalSize: 14, reversed: true),
        pw.SizedBox(height: 3),
        ...Parts.payment(d, size: 8.4),
        ...Parts.sections(d),
        Parts.rule(),
        ...Parts.footer(d),
      ]);

  static pw.Widget _ruledSections(ReceiptDoc d) {
    pw.Widget box(String title, List<pw.Widget> children) => pw.Container(
          margin: const pw.EdgeInsets.only(bottom: 4),
          decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.4)),
          padding: const pw.EdgeInsets.all(4),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            pw.Text(title, style: Parts.st(size: 6.4, bold: true)),
            pw.SizedBox(height: 2),
            ...children,
          ]),
        );

    return _col([
      ...Parts.letterhead(d),
      pw.SizedBox(height: 4),
      box('SALE', Parts.meta(d)),
      box('ITEMS', Parts.itemTable(d)),
      box('TOTALS', Parts.totals(d)),
      box('PAYMENT', Parts.payment(d)),
      if (d.sections.isNotEmpty) box('DETAILS', Parts.sections(d)),
      Parts.qr(d, size: 56),
      pw.SizedBox(height: 3),
      ...Parts.footer(d),
    ]);
  }

  static pw.Widget _minimalRoll(ReceiptDoc d) => _col([
        Parts.centre(d.company.name.toUpperCase(), size: 10, bold: true),
        if (d.company.addressLine.isNotEmpty) Parts.centre(d.company.addressLine, size: 6.4),
        pw.SizedBox(height: 10),
        ...Parts.meta(d),
        pw.SizedBox(height: 10),
        ...Parts.itemStack(d),
        pw.SizedBox(height: 10),
        ...Parts.totals(d),
        pw.SizedBox(height: 6),
        ...Parts.payment(d),
        ...Parts.sections(d),
        pw.SizedBox(height: 12),
        ...Parts.footer(d),
      ]);

  static pw.Widget _starBorder(ReceiptDoc d) => _col([
        Parts.charRule('*', 46),
        ...Parts.letterhead(d, showLogo: false),
        Parts.charRule('*', 46),
        Parts.centre(d.title, size: 8.6, bold: true),
        Parts.charRule('-', 46),
        ...Parts.meta(d),
        Parts.charRule('-', 46),
        ...Parts.itemTable(d),
        Parts.charRule('-', 46),
        ...Parts.totals(d),
        Parts.charRule('=', 46),
        ...Parts.payment(d),
        ...Parts.sections(d),
        Parts.charRule('*', 46),
        ...Parts.footer(d),
      ]);

  static pw.Widget _indentedItems(ReceiptDoc d) => _col([
        ...Parts.letterhead(d),
        Parts.rule(heavy: true),
        Parts.centre(d.title, size: 8.6, bold: true),
        ...Parts.meta(d),
        Parts.rule(heavy: true),
        ...Parts.itemStack(d),
        Parts.rule(),
        ...Parts.totals(d),
        Parts.rule(heavy: true),
        ...Parts.payment(d),
        ...Parts.sections(d),
        Parts.rule(),
        Parts.qr(d, size: 56),
        ...Parts.footer(d),
      ]);

  /// For a shop whose customers claim the tax back: the TIN sits in the
  /// header and the VAT split is shown before the total rather than after it.
  static pw.Widget _taxForward(ReceiptDoc d) => _col([
        ...Parts.letterhead(d),
        Parts.rule(heavy: true),
        Parts.centre(d.showsTax ? 'TAX INVOICE' : d.title, size: 9, bold: true),
        if (!d.showsTax)
          Parts.centre('This shop is not VAT registered', size: 6.2, italic: true),
        Parts.rule(),
        ...Parts.meta(d),
        Parts.rule(heavy: true),
        ...Parts.itemTable(d),
        Parts.rule(),
        if (d.showsTax) ...[
          Parts.kv('Taxable amount', Parts.money.format(d.total - d.vat)),
          Parts.kv('VAT ${Parts.qty.format(d.company.vatRate)}%', Parts.money.format(d.vat)),
          Parts.rule(),
        ],
        ...Parts.totals(d),
        Parts.rule(heavy: true),
        ...Parts.payment(d),
        ...Parts.sections(d),
        Parts.rule(),
        Parts.qr(d),
        ...Parts.footer(d),
      ]);

  /// Two copies on one length of roll with a tear line between them.
  static pw.Widget _merchantCopy(ReceiptDoc d) {
    pw.Widget copy(String mark) => _col([
          ...Parts.letterhead(d, showLogo: false),
          Parts.rule(heavy: true),
          Parts.centre(mark, size: 8.6, bold: true),
          ...Parts.meta(d),
          Parts.rule(),
          ...Parts.itemTable(d, size: 7),
          Parts.rule(),
          ...Parts.totals(d, size: 7, totalSize: 10),
          ...Parts.payment(d, size: 7),
          ...Parts.sections(d, size: 6.4),
        ]);

    return _col([
      copy('CUSTOMER COPY'),
      pw.SizedBox(height: 8),
      Parts.charRule('-', 46),
      Parts.centre('tear here', size: 5.8, italic: true),
      Parts.charRule('-', 46),
      pw.SizedBox(height: 8),
      copy('MERCHANT COPY'),
      pw.SizedBox(height: 6),
      Parts.kv('Signature', '________________________', size: 7),
      pw.SizedBox(height: 4),
      ...Parts.footer(d),
    ]);
  }

  static pw.Widget _qrFooter(ReceiptDoc d) => _col([
        ...Parts.letterhead(d),
        Parts.rule(heavy: true),
        Parts.centre(d.title, size: 8.6, bold: true),
        ...Parts.meta(d),
        Parts.rule(),
        ...Parts.itemTable(d),
        Parts.rule(),
        ...Parts.totals(d),
        ...Parts.payment(d),
        ...Parts.sections(d),
        pw.SizedBox(height: 6),
        Parts.qr(d, size: 120, caption: 'Scan for your copy of this receipt'),
        pw.SizedBox(height: 4),
        ...Parts.footer(d),
      ]);

  // ============================================================ 58 mm roll

  static pw.Widget _narrow(ReceiptDoc d, {required bool stacked, required bool qr}) => _col([
        ...Parts.letterhead(d, nameSize: 8.4, showLogo: false),
        Parts.rule(heavy: true),
        Parts.centre(d.title, size: 7.4, bold: true),
        ...Parts.meta(d, size: 5.8),
        Parts.rule(),
        // 32 characters across, so the money columns are narrowed rather than
        // the item name being squeezed out of existence.
        if (stacked)
          ...Parts.itemStack(d, size: 6.6)
        else
          ...Parts.itemTable(d, size: 6.6, qtyW: 18, priceW: 30, amountW: 36),
        Parts.rule(),
        ...Parts.totals(d, size: 6.6, totalSize: 9),
        ...Parts.payment(d, size: 6.6),
        ...Parts.sections(d, size: 6),
        if (qr) ...[Parts.rule(), Parts.qr(d, size: 52)],
        pw.SizedBox(height: 3),
        ...Parts.footer(d),
      ]);

  static pw.Widget _narrowCompact(ReceiptDoc d) => _col([
        Parts.centre(d.company.name.toUpperCase(), size: 8, bold: true),
        Parts.rule(),
        ...Parts.meta(d, size: 5.8),
        Parts.rule(),
        ...Parts.itemTable(d, size: 6.4, qtyW: 30, amountW: 40, showPrice: false),
        Parts.rule(),
        ...Parts.totals(d, size: 6.4, totalSize: 8.6),
        ...Parts.payment(d, size: 6.4),
        ...Parts.sections(d, size: 6),
        ...Parts.footer(d),
      ]);

  // ================================================================== A5

  static pw.Widget _halfSheet(ReceiptDoc d, {required bool boxed}) {
    pw.Widget wrap(List<pw.Widget> children) => boxed
        ? pw.Container(
            margin: const pw.EdgeInsets.only(bottom: 6),
            decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.5)),
            padding: const pw.EdgeInsets.all(6),
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: children),
          )
        : pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            ...children,
            pw.SizedBox(height: 6),
          ]);

    return _col([
      ...Parts.letterhead(d, nameSize: 15, serif: true),
      pw.SizedBox(height: 8),
      Parts.centre(d.title, size: 11, bold: true, serif: true),
      pw.SizedBox(height: 6),
      wrap(Parts.meta(d, size: 8, serif: true)),
      wrap(Parts.itemTable(d, size: 9, qtyW: 40, priceW: 66, amountW: 76)),
      wrap(Parts.totals(d, size: 9, totalSize: 13, serif: true)),
      wrap(Parts.payment(d, size: 9, serif: true)),
      if (d.sections.isNotEmpty) wrap(Parts.sections(d, size: 8.4, serif: true)),
      pw.SizedBox(height: 6),
      Parts.qr(d, size: 64),
      pw.SizedBox(height: 6),
      ...Parts.footer(d, serif: true),
    ]);
  }

  static pw.Widget _halfSheetLetterhead(ReceiptDoc d) => _col([
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          if (d.company.logo != null && d.company.logo!.isNotEmpty)
            pw.Container(
              constraints: const pw.BoxConstraints(maxHeight: 52, maxWidth: 110),
              child: pw.Image(pw.MemoryImage(d.company.logo!), fit: pw.BoxFit.contain),
            )
          else
            pw.Container(
              width: 46,
              height: 46,
              alignment: pw.Alignment.center,
              decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.6)),
              child: pw.Text(d.company.initials, style: Parts.st(size: 15, bold: true, serif: true)),
            ),
          pw.SizedBox(width: 12),
          pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(d.company.name.toUpperCase(),
                  style: Parts.st(size: 15, bold: true, serif: true)),
              if (d.company.addressLine.isNotEmpty)
                pw.Text(d.company.addressLine, style: Parts.st(size: 8, serif: true)),
              if (d.company.phone.isNotEmpty)
                pw.Text('Tel: ${d.company.phone}', style: Parts.st(size: 8, serif: true)),
              if (d.company.taxEnabled && d.company.tin.isNotEmpty)
                pw.Text('TIN: ${d.company.tin}', style: Parts.st(size: 8, bold: true, serif: true)),
            ]),
          ),
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
            pw.Text(d.title, style: Parts.st(size: 12, bold: true, serif: true)),
            pw.Text(d.number, style: Parts.st(size: 9, serif: true)),
          ]),
        ]),
        pw.SizedBox(height: 6),
        Parts.rule(heavy: true),
        ...Parts.meta(d, size: 8, serif: true),
        Parts.rule(),
        ...Parts.itemTable(d, size: 9, qtyW: 40, priceW: 66, amountW: 76),
        Parts.rule(),
        ...Parts.totals(d, size: 9, totalSize: 13, serif: true),
        pw.SizedBox(height: 4),
        ...Parts.payment(d, size: 9, serif: true),
        ...Parts.sections(d, size: 8.4, serif: true),
        pw.SizedBox(height: 10),
        ...Parts.footer(d, serif: true),
      ]);

  static pw.Widget _halfSheetTable(ReceiptDoc d) => _col([
        ...Parts.letterhead(d, nameSize: 14, serif: true),
        pw.SizedBox(height: 8),
        Parts.centre(d.title, size: 11, bold: true, serif: true),
        pw.SizedBox(height: 6),
        ...Parts.meta(d, size: 8, serif: true),
        pw.SizedBox(height: 6),
        _table(d),
        pw.SizedBox(height: 6),
        ...Parts.totals(d, size: 9, totalSize: 13, serif: true),
        pw.SizedBox(height: 4),
        ...Parts.payment(d, size: 9, serif: true),
        ...Parts.sections(d, size: 8.4, serif: true),
        pw.SizedBox(height: 10),
        ...Parts.footer(d, serif: true),
      ]);

  /// A ruled table with a header band — the closest of the twenty to a small
  /// invoice, for a shop that wants the receipt to read as a document.
  static pw.Widget _table(ReceiptDoc d) => pw.Table(
        border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.4),
        columnWidths: const {
          0: pw.FlexColumnWidth(3.4),
          1: pw.FlexColumnWidth(1),
          2: pw.FlexColumnWidth(1.3),
          3: pw.FlexColumnWidth(1.5),
        },
        children: [
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: PdfColors.grey800),
            children: [
              for (final h in ['Item', 'Qty', 'Price', 'Amount'])
                pw.Padding(
                  padding: const pw.EdgeInsets.all(4),
                  child: pw.Text(h,
                      textAlign: h == 'Item' ? pw.TextAlign.left : pw.TextAlign.right,
                      style: Parts.st(size: 8, bold: true, serif: true, color: PdfColors.white)),
                ),
            ],
          ),
          for (final l in d.lines)
            pw.TableRow(children: [
              pw.Padding(
                padding: const pw.EdgeInsets.all(4),
                child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  pw.Text(l.name, style: Parts.st(size: 8, serif: true)),
                  if (l.note.isNotEmpty)
                    pw.Text(l.note,
                        style: Parts.st(size: 7, serif: true, color: PdfColors.grey700)),
                ]),
              ),
              for (final v in [
                Parts.qty.format(l.qty) + (l.unit.isEmpty ? '' : l.unit),
                Parts.money.format(l.unitPrice),
                Parts.money.format(l.total),
              ])
                pw.Padding(
                  padding: const pw.EdgeInsets.all(4),
                  child: pw.Text(v,
                      textAlign: pw.TextAlign.right, style: Parts.st(size: 8, serif: true)),
                ),
            ]),
        ],
      );

  // ================================================================== A4

  static pw.Widget _fullTaxInvoice(ReceiptDoc d) => _col([
        ...Parts.letterhead(d, nameSize: 18, serif: true),
        pw.SizedBox(height: 12),
        Parts.centre(d.showsTax ? 'TAX INVOICE' : d.title, size: 14, bold: true, serif: true),
        if (!d.showsTax)
          Parts.centre('This shop is not VAT registered', size: 8, italic: true, serif: true),
        pw.SizedBox(height: 10),
        ...Parts.meta(d, size: 9, serif: true),
        pw.SizedBox(height: 10),
        _table(d),
        pw.SizedBox(height: 10),
        if (d.showsTax) ...[
          Parts.kv('Taxable amount', Parts.money.format(d.total - d.vat), size: 10, serif: true),
          Parts.kv('VAT ${Parts.qty.format(d.company.vatRate)}%', Parts.money.format(d.vat),
              size: 10, serif: true),
          Parts.rule(),
        ],
        ...Parts.totals(d, size: 10, totalSize: 15, serif: true),
        pw.SizedBox(height: 8),
        ...Parts.payment(d, size: 10, serif: true),
        ...Parts.sections(d, size: 9, serif: true),
        pw.SizedBox(height: 24),
        pw.Row(children: [
          pw.Expanded(child: _signLine('Received by')),
          pw.SizedBox(width: 30),
          pw.Expanded(child: _signLine('For ${d.company.name}')),
        ]),
        pw.SizedBox(height: 16),
        ...Parts.footer(d, serif: true),
      ]);

  static pw.Widget _fullLetterhead(ReceiptDoc d) => _col([
        _halfSheetLetterhead(d),
        pw.SizedBox(height: 24),
        pw.Row(children: [
          pw.Expanded(child: _signLine('Received by')),
          pw.SizedBox(width: 30),
          pw.Expanded(child: _signLine('For ${d.company.name}')),
        ]),
      ]);

  static pw.Widget _signLine(String label) =>
      pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.SizedBox(height: 18),
        pw.Container(height: 0.6, color: PdfColors.grey700),
        pw.SizedBox(height: 2),
        pw.Text(label, style: Parts.st(size: 8, serif: true, color: PdfColors.grey700)),
      ]);
}
