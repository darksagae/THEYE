import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'receipt_doc.dart';

/// The pieces every design is built from.
///
/// The point of putting them here rather than in each design: a receipt has to
/// say certain things — what was bought, what it cost, what was paid, what the
/// change was — and a design should be choosing how those look, never whether
/// they appear. Twenty designs each free-handing their own item table is
/// twenty chances to leave the change off.
class Parts {
  Parts._();

  static final money = NumberFormat('#,##0');
  static final qty = NumberFormat('#,##0.##');

  /// Courier, and not a downloaded face.
  ///
  /// It is one of the PDF base-14 fonts, so it is present in every reader with
  /// nothing to bundle and nothing to fetch. A till that had to reach the
  /// internet to print a receipt would stop printing the first time the line
  /// went down, which on a Ugandan high street is most afternoons.
  static final mono = pw.Font.courier();
  static final monoBold = pw.Font.courierBold();
  static final sans = pw.Font.helvetica();
  static final sansBold = pw.Font.helveticaBold();

  static pw.TextStyle st({
    double size = 7.6,
    bool bold = false,
    bool italic = false,
    bool serif = false,
    PdfColor? color,
  }) =>
      pw.TextStyle(
        font: serif
            ? (bold ? sansBold : sans)
            : (bold ? monoBold : mono),
        fontSize: size,
        color: color,
        fontStyle: italic ? pw.FontStyle.italic : null,
      );

  static pw.Widget centre(String text,
          {double size = 7.6, bool bold = false, bool italic = false, bool serif = false}) =>
      pw.Center(
        child: pw.Text(text,
            textAlign: pw.TextAlign.center,
            style: st(size: size, bold: bold, italic: italic, serif: serif)),
      );

  /// A hairline. Never a solid bar: a thick rule dithers badly on a thermal
  /// head, comes out grey, and eats roll.
  static pw.Widget rule({bool heavy = false, PdfColor? color}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
        child: heavy
            ? pw.Column(children: [
                pw.Container(height: 0.5, color: color ?? PdfColors.black),
                pw.SizedBox(height: 1.2),
                pw.Container(height: 0.5, color: color ?? PdfColors.black),
              ])
            : pw.Container(height: 0.4, color: color ?? PdfColors.grey600),
      );

  /// A rule made of characters, for a worn print head that renders a drawn
  /// line as a grey smear but still strikes a glyph cleanly.
  static pw.Widget charRule(String ch, int width) => pw.Text(ch * width,
      style: st(size: 7.2), maxLines: 1, overflow: pw.TextOverflow.clip);

  static pw.Widget kv(String k, String v,
          {double size = 7.6, bool bold = false, bool serif = false}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 0.6),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Expanded(child: pw.Text(k, style: st(size: size, bold: bold, serif: serif))),
          pw.Text(v, style: st(size: size, bold: bold, serif: serif)),
        ]),
      );

  // ------------------------------------------------------------- the blocks

  /// Logo or initials, trading name, address, contacts, and — only for a shop
  /// that said it charges VAT — its tax numbers.
  static List<pw.Widget> letterhead(ReceiptDoc d,
      {double nameSize = 10.5, bool serif = false, bool showLogo = true}) {
    final c = d.company;
    return [
      if (showLogo && c.logo != null && c.logo!.isNotEmpty) ...[
        pw.Center(
          child: pw.Container(
            constraints: const pw.BoxConstraints(maxHeight: 46, maxWidth: 130),
            child: pw.Image(pw.MemoryImage(c.logo!), fit: pw.BoxFit.contain),
          ),
        ),
        pw.SizedBox(height: 5),
      ],
      centre(c.name.toUpperCase(), size: nameSize, bold: true, serif: serif),
      if (c.tagline.trim().isNotEmpty)
        centre(c.tagline, size: 6.6, italic: true, serif: serif),
      if (c.addressLine.trim().isNotEmpty) centre(c.addressLine, size: 6.6, serif: serif),
      if (c.phone.trim().isNotEmpty) centre('Tel: ${c.phone}', size: 6.6, serif: serif),
      if (c.email.trim().isNotEmpty) centre(c.email, size: 6.6, serif: serif),
      if (c.taxEnabled && c.tin.trim().isNotEmpty)
        centre('TIN: ${c.tin}${c.trn.trim().isNotEmpty ? '   TRN: ${c.trn}' : ''}',
            size: 6.6, bold: true, serif: serif),
    ];
  }

  /// Receipt number, when, who served, which till.
  static List<pw.Widget> meta(ReceiptDoc d, {double size = 6.6, bool serif = false}) => [
        kv('RECEIPT  ${d.number}', DateFormat('dd/MM/yy HH:mm').format(d.at),
            size: size, serif: serif),
        kv('SERVED BY  ${d.operator}', d.station.toUpperCase(), size: size, serif: serif),
        if (d.customer.trim().isNotEmpty)
          kv('CUSTOMER', d.customer, size: size, serif: serif),
        if (d.reprint)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 2),
            child: centre('*** REPRINT - NOT A SECOND SALE ***',
                size: size, bold: true, serif: serif),
          ),
      ];

  /// Four columns: item, quantity, unit price, amount.
  /// Set [showPrice] false to drop the unit-price column entirely.
  ///
  /// Dropping it, not setting its width to zero: a zero-width column still
  /// lays its text out and it spills across the two beside it, which on the
  /// narrow roll turned "21 x 850" and "17,850" into "218 5 17,850".
  static List<pw.Widget> itemTable(ReceiptDoc d,
      {double qtyW = 26,
      double priceW = 44,
      double amountW = 50,
      double size = 7.6,
      bool showPrice = true}) {
    pw.Widget row(String n, String q, String p, String a, {bool header = false}) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 1.2),
          child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Expanded(child: pw.Text(n, style: st(size: header ? size - 1 : size, bold: header))),
            pw.SizedBox(
                width: qtyW,
                child: pw.Text(q,
                    textAlign: pw.TextAlign.right,
                    style: st(size: header ? size - 1 : size, bold: header))),
            if (showPrice)
              pw.SizedBox(
                  width: priceW,
                  child: pw.Text(p,
                      textAlign: pw.TextAlign.right,
                      style: st(size: header ? size - 1 : size, bold: header))),
            pw.SizedBox(
                width: amountW,
                child: pw.Text(a,
                    textAlign: pw.TextAlign.right,
                    style: st(size: header ? size - 1 : size, bold: header))),
          ]),
        );

    return [
      row('ITEM', 'QTY', 'PRICE', 'AMOUNT', header: true),
      rule(),
      for (final l in d.lines) ...[
        row(l.name, qty.format(l.qty) + (l.unit.isEmpty ? '' : l.unit),
            money.format(l.unitPrice), money.format(l.total)),
        // Whatever only this till knows — a batch and expiry, a weight, a job
        // number. Printed under the line it belongs to.
        if (l.note.isNotEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(left: 6, bottom: 1),
            child: pw.Text(l.note, style: st(size: size - 1.2, color: PdfColors.grey700)),
          ),
      ],
    ];
  }

  /// Each item over two lines, so a long product name never wraps into the
  /// money column.
  static List<pw.Widget> itemStack(ReceiptDoc d, {double size = 7.6}) => [
        for (final l in d.lines) ...[
          pw.Text(l.name, style: st(size: size)),
          if (l.note.isNotEmpty)
            pw.Text(l.note, style: st(size: size - 1.2, color: PdfColors.grey700)),
          pw.Padding(
            padding: const pw.EdgeInsets.only(left: 8, bottom: 1.5),
            child: kv(
              '${qty.format(l.qty)}${l.unit.isEmpty ? '' : l.unit} x ${money.format(l.unitPrice)}',
              money.format(l.total),
              size: size,
            ),
          ),
        ],
      ];

  /// Subtotal, discount, VAT where the shop charges it, and the total.
  ///
  /// [totalSize] and [reversed] are how a design makes the amount due loud;
  /// what the block contains does not change.
  static List<pw.Widget> totals(ReceiptDoc d,
      {double size = 7.6, double totalSize = 11, bool reversed = false, bool serif = false}) {
    final rows = <pw.Widget>[
      kv('Items: ${qty.format(d.itemCount)}', '', size: size - 1, serif: serif),
      if (d.discount > 0 || d.lineSubtotal != d.total)
        kv('Subtotal', money.format(d.lineSubtotal), size: size, serif: serif),
      if (d.discount > 0) kv('Discount', '-${money.format(d.discount)}', size: size, serif: serif),
      if (d.showsTax)
        kv('VAT ${qty.format(d.company.vatRate)}% (incl.)', money.format(d.vat),
            size: size, serif: serif),
    ];

    final total = reversed
        ? pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            color: PdfColors.black,
            child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
              pw.Text('TOTAL ${d.company.currency}',
                  style: st(size: totalSize, bold: true, color: PdfColors.white, serif: serif)),
              pw.Text(money.format(d.total),
                  style: st(size: totalSize, bold: true, color: PdfColors.white, serif: serif)),
            ]),
          )
        : kv('TOTAL  ${d.company.currency}', money.format(d.total),
            size: totalSize, bold: true, serif: serif);

    return [...rows, rule(heavy: true), total];
  }

  /// How it was paid, and the change. A split payment lists every part.
  static List<pw.Widget> payment(ReceiptDoc d, {double size = 7.6, bool serif = false}) => [
        for (final p in d.payments)
          kv(p.method.toUpperCase(), money.format(p.amount), size: size, serif: serif),
        if (d.cashReceived > 0)
          kv('Cash tendered', money.format(d.cashReceived), size: size, serif: serif),
        if (d.changeDue > 0)
          kv('CHANGE', money.format(d.changeDue), size: size, bold: true, serif: serif),
      ];

  /// The blocks a particular till adds — a loan balance, a table number, a
  /// pharmacist's name. Rendered by every design without any design knowing
  /// what they are.
  static List<pw.Widget> sections(ReceiptDoc d, {double size = 7.0, bool serif = false}) => [
        for (final s in d.sections) ...[
          rule(heavy: s.emphasise),
          pw.Text(s.title.toUpperCase(), style: st(size: size - 0.6, bold: true, serif: serif)),
          pw.SizedBox(height: 1),
          for (final r in s.rows) kv(r.label, r.value, size: size, serif: serif),
        ],
      ];

  static pw.Widget qr(ReceiptDoc d, {double size = 66, String caption = 'Scan to verify this receipt'}) =>
      pw.Column(children: [
        pw.Center(
          child: pw.BarcodeWidget(
            barcode: pw.Barcode.qrCode(),
            data: d.verificationPayload,
            width: size,
            height: size,
            drawText: false,
          ),
        ),
        if (caption.isNotEmpty) ...[
          pw.SizedBox(height: 3),
          centre(caption, size: 6.2),
        ],
      ]);

  /// The shop's own words, then ours. Kept small and last.
  static List<pw.Widget> footer(ReceiptDoc d, {bool serif = false}) => [
        for (final n in d.notes) centre(n, size: 6.4, serif: serif),
        if (d.company.footerNote.trim().isNotEmpty)
          centre(d.company.footerNote, size: 6.4, italic: true, serif: serif),
        pw.SizedBox(height: 3),
        centre('Powered by THEYE | software.7void.uk', size: 5.8, serif: serif),
      ];
}
