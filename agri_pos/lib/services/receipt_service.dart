import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../config/pos_config.dart';
import '../models/models.dart';

/// A real 80 mm thermal receipt, laid out the way tills actually print.
///
/// Two things drive every decision in here:
///   * 80 mm of roll is 48 monospaced characters wide, so the money columns
///     are fixed-width and set in Courier — the PDF's own monospaced face.
///     Nothing to bundle, nothing to download, identical on every machine.
///   * Rules are hairlines. Solid black bars dither badly on a thermal head
///     and eat the roll.
///
/// The tax block only exists when the shop said it charges VAT during setup
/// and gave a TIN. A non-VAT shop's receipt never mentions tax.
class ReceiptService {
  static final _money = NumberFormat('#,##0');

  // Courier is one of the PDF base-14 fonts: always present, always
  // monospaced. 0.6 em per character, so 7.6pt type gives ~47 columns across
  // the printable width of an 80 mm roll.
  static final _mono = pw.Font.courier();
  static final _monoBold = pw.Font.courierBold();

  static const _body = 7.6;
  static const _small = 6.6;

  static pw.TextStyle _st({
    double size = _body,
    bool bold = false,
    PdfColor? color,
  }) => pw.TextStyle(
    font: bold ? _monoBold : _mono,
    fontSize: size,
    color: color,
  );

  // ---- shared building blocks ---------------------------------------------

  /// Hairline separator. `heavy` doubles it up for a section break — two thin
  /// rules print far more cleanly than one thick one.
  static pw.Widget _rule({bool heavy = false}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
    child: heavy
        ? pw.Column(
            children: [
              pw.Container(height: 0.5, color: PdfColors.black),
              pw.SizedBox(height: 1.2),
              pw.Container(height: 0.5, color: PdfColors.black),
            ],
          )
        : pw.Container(height: 0.4, color: PdfColors.grey600),
  );

  static pw.Widget _centre(
    String text, {
    double size = _body,
    bool bold = false,
    bool italic = false,
  }) => pw.Center(
    child: pw.Text(
      text,
      textAlign: pw.TextAlign.center,
      style: italic
          ? _st(size: size, bold: bold).copyWith(fontStyle: pw.FontStyle.italic)
          : _st(size: size, bold: bold),
    ),
  );

  /// Label left, figure hard right — the shape every money line on a receipt
  /// takes, so subtotals, tenders and change all land on one edge.
  static pw.Widget _kv(
    String k,
    String v, {
    bool bold = false,
    double size = _body,
  }) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 0.6),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          child: pw.Text(
            k,
            style: _st(size: size, bold: bold),
          ),
        ),
        pw.Text(
          v,
          style: _st(size: size, bold: bold),
        ),
      ],
    ),
  );

  /// The company block: logo, name, address, contacts and — only when the
  /// shop is VAT-registered — its tax numbers. Standard branding placement:
  /// mark centred at the very top, trading name directly beneath it.
  static Future<List<pw.Widget>> _letterhead(PosProfile p) async {
    final logo = await PosConfig.instance.logoBytes();
    return [
      if (logo.isNotEmpty) ...[
        pw.Center(
          child: pw.Container(
            constraints: const pw.BoxConstraints(maxHeight: 46, maxWidth: 130),
            child: pw.Image(pw.MemoryImage(logo), fit: pw.BoxFit.contain),
          ),
        ),
        pw.SizedBox(height: 5),
      ],
      _centre(p.companyName.toUpperCase(), size: 10.5, bold: true),
      if (p.tagline.trim().isNotEmpty)
        _centre(p.tagline, size: _small, italic: true),
      if (p.addressLine.trim().isNotEmpty) _centre(p.addressLine, size: _small),
      if (p.phone1.trim().isNotEmpty)
        _centre(
          'Tel: ${p.phone1}${p.phone2.trim().isNotEmpty ? ' / ${p.phone2}' : ''}',
          size: _small,
        ),
      if (p.email.trim().isNotEmpty) _centre(p.email, size: _small),
      // Tax identity appears only for a shop that said it charges VAT.
      if (p.taxEnabled && p.tin.trim().isNotEmpty)
        _centre(
          'TIN: ${p.tin}${p.trn.trim().isNotEmpty ? '   TRN: ${p.trn}' : ''}',
          size: _small,
          bold: true,
        ),
    ];
  }

  /// Plain product names as printed for the customer — never override labels.
  @visibleForTesting
  static List<String> customerItemNames(List<CartItem> items) => [
    for (final it in items) it.product.name,
  ];

  /// One receipt line: fixed columns so QTY / PRICE / AMOUNT stay aligned.
  static pw.Widget _itemRow(
    String name,
    String qty,
    String price,
    String amount, {
    bool header = false,
  }) {
    final size = header ? _small : _body;
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1.2),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Text(name, style: _st(size: size, bold: header)),
          ),
          pw.SizedBox(
            width: 26,
            child: pw.Text(
              qty,
              textAlign: pw.TextAlign.right,
              style: _st(size: size, bold: header),
            ),
          ),
          pw.SizedBox(
            width: 44,
            child: pw.Text(
              price,
              textAlign: pw.TextAlign.right,
              style: _st(size: size, bold: header),
            ),
          ),
          pw.SizedBox(
            width: 50,
            child: pw.Text(
              amount,
              textAlign: pw.TextAlign.right,
              style: _st(size: size, bold: header),
            ),
          ),
        ],
      ),
    );
  }

  /// Item table: fixed columns so QTY, PRICE and AMOUNT read straight down.
  /// Long names wrap inside the ITEM column rather than pushing the money out
  /// of alignment.
  ///
  /// Customer receipts stay clean: override / expiry warnings are internal
  /// (till orange marking, sales ledger, audit) and are never printed here.
  static List<pw.Widget> _itemTable(List<CartItem> items) {
    pw.Widget row(
      String name,
      String qty,
      String price,
      String amount, {
      bool header = false,
    }) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1.2),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Text(
              name,
              style: _st(size: header ? _small : _body, bold: header),
            ),
          ),
          pw.SizedBox(
            width: 26,
            child: pw.Text(
              qty,
              textAlign: pw.TextAlign.right,
              style: _st(size: header ? _small : _body, bold: header),
            ),
          ),
          pw.SizedBox(
            width: 44,
            child: pw.Text(
              price,
              textAlign: pw.TextAlign.right,
              style: _st(size: header ? _small : _body, bold: header),
            ),
          ),
          pw.SizedBox(
            width: 50,
            child: pw.Text(
              amount,
              textAlign: pw.TextAlign.right,
              style: _st(size: header ? _small : _body, bold: header),
            ),
          ),
        ],
      ),
    );

    final names = customerItemNames(items);
    return [
      row('ITEM', 'QTY', 'PRICE', 'AMOUNT', header: true),
      _rule(),
      for (var i = 0; i < items.length; i++)
        row(
          names[i],
          _money.format(items[i].qty),
          _money.format(items[i].unitPrice),
          _money.format(items[i].total),
        ),
    ];
  }

  /// The verification block. The QR carries who sold, what receipt, when and
  /// for how much — enough to look a sale up or check it against the books,
  /// and the slot a URA verification URL drops into when EFRIS is wired up.
  static pw.Widget _verification(
    PosProfile p,
    String receiptNo,
    DateTime at,
    double total,
  ) {
    final payload = [
      p.companyName,
      if (p.taxEnabled && p.tin.trim().isNotEmpty) 'TIN:${p.tin}',
      'RCP:$receiptNo',
      at.toIso8601String(),
      '${p.currency} ${_money.format(total)}',
    ].join('|');
    return pw.Column(
      children: [
        pw.Center(
          child: pw.BarcodeWidget(
            barcode: pw.Barcode.qrCode(),
            data: payload,
            width: 66,
            height: 66,
            drawText: false,
          ),
        ),
        pw.SizedBox(height: 3),
        _centre('Scan to verify this receipt', size: _small),
      ],
    );
  }

  static pw.Page _page(List<pw.Widget> children) => pw.Page(
    pageFormat: PdfPageFormat.roll80,
    margin: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 10),
    build: (_) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  // ---- the receipt --------------------------------------------------------

  static Future<Uint8List> build({
    required String receiptNo,
    required DateTime at,
    required String operator,
    required String channel,
    required List<CartItem> items,
    required double total,
    required double cashReceived,
    required double changeDue,
    String payMethod = '',
    List<({String channel, double amount})> splitLines = const [],
    String? loanCustomer,
    double loanBalance = 0,
  }) async {
    final p = PosConfig.instance.profile;
    final doc = pw.Document();
    final head = await _letterhead(p);

    final units = items.fold(0.0, (a, c) => a + c.qty);
    // VAT here is inclusive: the price on the shelf already carries it, so the
    // tax is backed out of the total rather than added to it.
    final vat = p.taxEnabled && p.vatRate > 0
        ? total * p.vatRate / (100 + p.vatRate)
        : 0.0;

    doc.addPage(
      _page([
        ...head,
        _rule(heavy: true),
        _centre('SALES RECEIPT', size: 8.6, bold: true),
        _rule(),
        _kv(
          'RECEIPT  $receiptNo',
          DateFormat('dd/MM/yy HH:mm').format(at),
          size: _small,
        ),
        _kv(
          'CASHIER  $operator',
          payMethod.isEmpty
              ? channel.toUpperCase()
              : '${channel.toUpperCase()} · $payMethod',
          size: _small,
        ),
        _rule(heavy: true),
        ..._itemTable(items),
        _rule(),
        _kv('Items: ${_money.format(units)}', ''),
        _rule(heavy: true),
        _kv('TOTAL  ${p.currency}', _money.format(total), bold: true, size: 11),
        _rule(heavy: true),
        if (channel == 'cash') ...[
          _kv('Cash tendered', _money.format(cashReceived)),
          _kv('CHANGE', _money.format(changeDue), bold: true),
        ] else if (channel == 'card' || channel == 'mobile') ...[
          _kv(
            'PAID ${channel.toUpperCase()}',
            _money.format(cashReceived),
            bold: true,
          ),
        ] else if (channel == 'split') ...[
          for (final leg in splitLines)
            _kv(
              'Paid ${leg.channel.toUpperCase()}',
              _money.format(leg.amount),
            ),
        ] else ...[
          if (loanCustomer != null && loanCustomer.trim().isNotEmpty)
            _kv('Customer', loanCustomer),
          _kv('Cash paid now', _money.format(cashReceived)),
          _kv('BALANCE ON LOAN', _money.format(loanBalance), bold: true),
        ],
        // No VAT switched on in setup means no tax line, ever.
        if (vat > 0) ...[
          _rule(),
          _kv(
            'VAT ${_money.format(p.vatRate)}% included',
            _money.format(vat),
            size: _small,
          ),
          _kv('Taxable amount', _money.format(total - vat), size: _small),
        ],
        _rule(heavy: true),
        _verification(p, receiptNo, at, total),
        pw.SizedBox(height: 4),
        _centre('*** CUSTOMER COPY ***', size: _small, bold: true),
        pw.SizedBox(height: 4),
        if (p.receiptFooter.trim().isNotEmpty)
          _centre(p.receiptFooter, size: _small, italic: true),
        pw.SizedBox(height: 5),
        _centre('Powered by THEYE · software.7void.uk', size: 5.8),
      ]),
    );
    return doc.save();
  }

  static Future<void> print(Uint8List bytes) =>
      Printing.layoutPdf(onLayout: (_) => bytes);

  /// A credit note for a return — same 80 mm roll as a receipt.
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
    final doc = pw.Document();
    final head = await _letterhead(p);

    doc.addPage(
      _page([
        ...head,
        _rule(heavy: true),
        _centre('CREDIT NOTE - REFUND', size: 8.6, bold: true),
        _rule(),
        _kv(
          'CREDIT   $creditNo',
          DateFormat('dd/MM/yy HH:mm').format(at),
          size: _small,
        ),
        _kv(
          'AGAINST  $receiptNo',
          'REFUND TO ${channel.toUpperCase()}',
          size: _small,
        ),
        _kv('BY       $operator', '', size: _small),
        _rule(heavy: true),
        _itemRow('ITEM', 'QTY', 'PRICE', 'AMOUNT', header: true),
        _rule(),
        for (final it in items)
          _itemRow(
            it.name,
            _money.format(it.qty),
            _money.format(it.unitPrice),
            _money.format(it.total),
          ),
        _rule(heavy: true),
        _kv(
          'REFUND  ${p.currency}',
          _money.format(refundTotal),
          bold: true,
          size: 11,
        ),
        _rule(heavy: true),
        if (reason.trim().isNotEmpty) ...[
          pw.Text('Reason: ${reason.trim()}', style: _st(size: _small)),
          _rule(),
        ],
        _verification(p, creditNo, at, refundTotal),
        pw.SizedBox(height: 4),
        _centre('*** CUSTOMER COPY ***', size: _small, bold: true),
        pw.SizedBox(height: 5),
        _centre('Powered by THEYE · software.7void.uk', size: 5.8),
      ]),
    );
    return doc.save();
  }

  /// A purchase order to a supplier — A4, not a till roll.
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
          child: pw.Text(
            t,
            textAlign: align,
            style: pw.TextStyle(
              fontSize: 9,
              fontWeight: bold ? pw.FontWeight.bold : null,
            ),
          ),
        );

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      p.companyName,
                      style: pw.TextStyle(
                        fontSize: 16,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    if (p.addressLine.isNotEmpty)
                      pw.Text(
                        p.addressLine,
                        style: const pw.TextStyle(fontSize: 9),
                      ),
                    if (p.phone1.isNotEmpty || p.phone2.isNotEmpty)
                      pw.Text(
                        'Tel: ${[
                          p.phone1,
                          p.phone2,
                        ].where((s) => s.isNotEmpty).join(' / ')}',
                        style: const pw.TextStyle(fontSize: 9),
                      ),
                  ],
                ),
                if (logo.isNotEmpty)
                  pw.SizedBox(
                    height: 48,
                    child: pw.Image(
                      pw.MemoryImage(logo),
                      fit: pw.BoxFit.contain,
                    ),
                  ),
              ],
            ),
            pw.SizedBox(height: 16),
            pw.Text(
              'PURCHASE ORDER',
              style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'PO No.: $poNo',
                      style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                    ),
                    pw.Text(
                      'Date: ${DateFormat('dd/MM/yyyy HH:mm').format(at)}',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                    pw.Text(
                      'Raised by: $operator',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'Supplier',
                      style: const pw.TextStyle(
                        fontSize: 9,
                        color: PdfColors.grey700,
                      ),
                    ),
                    pw.Text(
                      supplier.isEmpty ? '—' : supplier,
                      style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                    ),
                  ],
                ),
              ],
            ),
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
                  pw.TableRow(
                    children: [
                      cell(it.name),
                      cell(_money.format(it.qty), align: pw.TextAlign.right),
                      cell(
                        _money.format(it.unitCost),
                        align: pw.TextAlign.right,
                      ),
                      cell(_money.format(it.total), align: pw.TextAlign.right),
                    ],
                  ),
                pw.TableRow(
                  children: [
                    cell(''),
                    cell(''),
                    cell(
                      'TOTAL (${p.currency})',
                      bold: true,
                      align: pw.TextAlign.right,
                    ),
                    cell(
                      _money.format(totalCost),
                      bold: true,
                      align: pw.TextAlign.right,
                    ),
                  ],
                ),
              ],
            ),
            if (note.trim().isNotEmpty) ...[
              pw.SizedBox(height: 12),
              pw.Text(
                'Note: ${note.trim()}',
                style: const pw.TextStyle(fontSize: 9),
              ),
            ],
            pw.SizedBox(height: 30),
            pw.Text(
              'Authorised by: ______________________',
              style: const pw.TextStyle(fontSize: 10),
            ),
            pw.Spacer(),
            pw.Center(
              child: pw.Text(
                'Powered by THEYE · software.7void.uk',
                style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey600),
              ),
            ),
          ],
        ),
      ),
    );
    return doc.save();
  }

  /// Barcode label for a product (used when the company answered YES to
  /// having a barcode label printer).
  static Future<Uint8List> productLabel(Product product) async {
    final doc = pw.Document();
    final data = product.barcode?.isNotEmpty == true
        ? product.barcode!
        : 'AGRI${product.id.toString().padLeft(6, '0')}';
    doc.addPage(
      pw.Page(
        pageFormat: const PdfPageFormat(
          50 * PdfPageFormat.mm,
          30 * PdfPageFormat.mm,
          marginAll: 2 * PdfPageFormat.mm,
        ),
        build: (_) => pw.Column(
          mainAxisAlignment: pw.MainAxisAlignment.center,
          children: [
            pw.Text(product.name, style: _st(size: 7, bold: true), maxLines: 1),
            pw.SizedBox(height: 2),
            pw.BarcodeWidget(
              barcode: pw.Barcode.code128(),
              data: data,
              width: 120,
              height: 35,
              drawText: true,
              textStyle: _st(size: 6),
            ),
            pw.SizedBox(height: 2),
            pw.Text(
              '${PosConfig.instance.profile.currency} ${_money.format(product.retailPrice)}',
              style: _st(size: 8, bold: true),
            ),
          ],
        ),
      ),
    );
    return doc.save();
  }
}
