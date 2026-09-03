import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/customer.dart';
import '../../models/invoice.dart';
import '../../models/standard_items.dart';
import '../company/company_config.dart';
import 'invoice_notes.dart';

/// Distinct PDF layouts for the extra invoice formats (5–20).
class InvoiceFormatPdfs {
  InvoiceFormatPdfs._();

  static Future<Uint8List> render(
    InvoiceFormatId format,
    Invoice invoice,
  ) async {
    final snap = await _Snap.from(invoice);
    final pdf = pw.Document();
    // MultiPage, not Page. A complete invoice — vehicle, both installments, the
    // URA breakdown, bank details and a signature block — is taller than one
    // sheet for some of these layouts, and a fixed Page silently clips whatever
    // does not fit. Clipping a tax breakdown off the bottom of an invoice is
    // worse than a second sheet.
    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: _marginFor(format),
        build: (_) => [_page(format, snap)],
      ),
    );
    return pdf.save();
  }

  static pw.EdgeInsets _marginFor(InvoiceFormatId f) {
    switch (f) {
      case InvoiceFormatId.luxuryNoir:
      case InvoiceFormatId.saleCertificate:
        return const pw.EdgeInsets.all(28);
      case InvoiceFormatId.compactSheet:
      case InvoiceFormatId.tellerStrip:
        return const pw.EdgeInsets.all(18);
      case InvoiceFormatId.spineBand:
        return pw.EdgeInsets.zero;
      default:
        return const pw.EdgeInsets.all(24);
    }
  }

  static pw.Widget _page(InvoiceFormatId f, _Snap s) {
    switch (f) {
      case InvoiceFormatId.dealJacket:
        return _dealJacket(s);
      case InvoiceFormatId.franchiseShowroom:
        return _franchise(s);
      case InvoiceFormatId.commercialExport:
        return _commercial(s);
      case InvoiceFormatId.proforma:
        return _proforma(s);
      case InvoiceFormatId.luxuryNoir:
        return _luxury(s);
      case InvoiceFormatId.vatTaxInvoice:
        return _vat(s);
      case InvoiceFormatId.compactSheet:
        return _compact(s);
      case InvoiceFormatId.splitPayment:
        return _split(s);
      case InvoiceFormatId.ledgerGrid:
        return _ledger(s);
      case InvoiceFormatId.letterhead:
        return _letterhead(s);
      case InvoiceFormatId.exportPacking:
        return _packing(s);
      case InvoiceFormatId.workshopBay:
        return _workshop(s);
      case InvoiceFormatId.quoteProposal:
        return _quote(s);
      case InvoiceFormatId.spineBand:
        return _spine(s);
      case InvoiceFormatId.saleCertificate:
        return _certificate(s);
      case InvoiceFormatId.tellerStrip:
        return _teller(s);
      default:
        return _compact(s);
    }
  }

  static pw.Widget _logo( _Snap s, {double h = 42}) {
    if (s.logo == null) {
      return pw.Container(
        height: h,
        width: h,
        alignment: pw.Alignment.center,
        decoration: pw.BoxDecoration(border: pw.Border.all()),
        child: pw.Text(s.initials, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
      );
    }
    return pw.Image(s.logo!, height: h);
  }

  static pw.Widget _kv(String k, String v, {double w = 78}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 3),
      child: pw.Row(children: [
        pw.SizedBox(
          width: w,
          child: pw.Text(k.toUpperCase(),
              style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700)),
        ),
        pw.Expanded(child: pw.Text(v, style: const pw.TextStyle(fontSize: 9))),
      ]),
    );
  }

  static pw.Widget _items( _Snap s, {PdfColor? head}) {
    final h = head ?? PdfColors.grey800;
    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
      columnWidths: {
        0: const pw.FlexColumnWidth(3.2),
        1: const pw.FlexColumnWidth(1),
        2: const pw.FlexColumnWidth(1.4),
      },
      children: [
        pw.TableRow(
          decoration: pw.BoxDecoration(color: h),
          children: [
            _th('Description', light: true),
            _th('Qty', light: true, align: pw.TextAlign.center),
            _th('Amount', light: true, align: pw.TextAlign.right),
          ],
        ),
        ...s.lines.map(
          (e) => pw.TableRow(children: [
            _td(e.$1),
            _td('${e.$2}', align: pw.TextAlign.center),
            _td(s.money(e.$3), align: pw.TextAlign.right),
          ]),
        ),
      ],
    );
  }

  static pw.Widget _th(String t, {bool light = false, pw.TextAlign align = pw.TextAlign.left}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.all(5),
        child: pw.Text(t,
            textAlign: align,
            style: pw.TextStyle(
              fontSize: 8,
              fontWeight: pw.FontWeight.bold,
              color: light ? PdfColors.white : PdfColors.black,
            )),
      );

  static pw.Widget _td(String t, {pw.TextAlign align = pw.TextAlign.left}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.all(5),
        child: pw.Text(t, textAlign: align, style: const pw.TextStyle(fontSize: 8)),
      );

  // ---------------------------------------------------------------- the body
  //
  // Every one of the twenty formats is built from these. A format decides how
  // the invoice *looks*; it does not decide what the customer is told. Before
  // these existed each new design rendered a single row reading "Vehicle
  // charges" over two-thirds of blank page, because the money was never
  // captured — the vehicle, the two payment stages and the URA breakdown were
  // simply absent from the document.

  /// The vehicle, in the particulars a logbook and a customs entry both use.
  static pw.Widget _vehicle(_Snap s, {PdfColor? head, String title = 'Vehicle'}) {
    final rows = <MoneyRow>[
      if ('${s.year} ${s.make} ${s.model}'.trim().isNotEmpty)
        (label: 'Vehicle', amount: '${s.year} ${s.make} ${s.model}'.trim()),
      (label: 'Chassis no', amount: s.chassis),
      if (s.stock.isNotEmpty) (label: 'Stock no', amount: s.stock),
      if (s.engine.isNotEmpty) (label: 'Engine', amount: s.engine),
      if (s.fuel.isNotEmpty) (label: 'Fuel', amount: s.fuel),
      if (s.trans.isNotEmpty) (label: 'Transmission', amount: s.trans),
      if (s.color.isNotEmpty) (label: 'Colour', amount: s.color),
      if (s.origin.isNotEmpty) (label: 'Origin', amount: s.origin),
    ];
    return _panel(title, rows, head: head, columns: 2);
  }

  /// What is paid to land the vehicle, and what is paid to register it.
  ///
  /// Two stages because that is how a Ugandan import is actually paid for, and
  /// an invoice that merges them into one figure cannot be reconciled against
  /// either payment.
  static pw.Widget _stages(_Snap s, {PdfColor? head}) {
    final blocks = <pw.Widget>[];
    if (s.phase1.isNotEmpty || s.phase1Total > 0) {
      blocks.add(pw.Expanded(
        child: _panel('First installment', [
          ...s.phase1,
          if (s.phase1Total > 0)
            (label: 'Total (UGX)', amount: s.money(s.phase1Total)),
        ], head: head, emphasiseLast: s.phase1Total > 0),
      ));
    }
    if (s.phase2.isNotEmpty || s.phase2Total > 0) {
      if (blocks.isNotEmpty) blocks.add(pw.SizedBox(width: 10));
      blocks.add(pw.Expanded(
        child: _panel('Second installment', [
          ...s.phase2,
          if (s.phase2Total > 0)
            (label: 'Total (UGX)', amount: s.money(s.phase2Total)),
        ], head: head, emphasiseLast: s.phase2Total > 0),
      ));
    }
    if (blocks.isEmpty) return pw.SizedBox();
    return pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: blocks);
  }

  /// The URA arithmetic behind "Taxes payable".
  ///
  /// A buyer asked for eighteen million shillings in tax is owed the sum that
  /// produced it. Omitted silently when the invoice was written without one
  /// rather than shown as a row of zeros.
  static pw.Widget _uraBreakdown(_Snap s, {PdfColor? head}) {
    if (s.taxLines.isEmpty) return pw.SizedBox();
    return _panel(
      s.dutyFree ? 'URA breakdown (duty free)' : 'URA tax breakdown',
      s.taxLines,
      head: head,
      columns: 2,
    );
  }

  /// The grand total, and the same figure in words.
  ///
  /// The words are there for the reason printed invoices have carried them for
  /// a century: a figure can be altered after signing and a sentence cannot.
  static pw.Widget _grandTotal(_Snap s, {PdfColor? accent}) {
    final a = accent ?? PdfColors.grey900;
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        color: a,
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text('GRAND TOTAL',
              style: pw.TextStyle(
                  fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
          pw.Text(s.money(s.total),
              style: pw.TextStyle(
                  fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
        ]),
      ),
      pw.SizedBox(height: 3),
      pw.Text(s.inWords,
          style: pw.TextStyle(
              fontSize: 8, fontStyle: pw.FontStyle.italic, color: PdfColors.grey800)),
    ]);
  }

  /// Where to send the money. Omits what the company has not filled in, rather
  /// than printing "Bank Name:" against nothing.
  static pw.Widget _bank(_Snap s, {PdfColor? head}) {
    if (s.bankRows.isEmpty) return pw.SizedBox();
    return _panel('Payment details', s.bankRows, head: head, columns: 2);
  }

  /// Terms, and somewhere to sign.
  static pw.Widget _closing(_Snap s) {
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      if (s.terms.trim().isNotEmpty) ...[
        pw.Text('Terms',
            style: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold, color: PdfColors.grey700)),
        pw.SizedBox(height: 2),
        pw.Text(s.terms, style: const pw.TextStyle(fontSize: 8)),
        pw.SizedBox(height: 10),
      ],
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        _signLine('Buyer'),
        pw.SizedBox(width: 24),
        _signLine('For ${s.company}'),
      ]),
    ]);
  }

  static pw.Widget _signLine(String label) => pw.Expanded(
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.SizedBox(height: 16),
          pw.Container(height: 0.6, color: PdfColors.grey600),
          pw.SizedBox(height: 2),
          pw.Text(label, style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700)),
        ]),
      );

  /// A titled block of label/value rows, in one or two columns.
  ///
  /// One shape for every section so the twenty formats stay recognisably the
  /// same document, and so a new format is a colour and an arrangement rather
  /// than another chance to leave something out.
  static pw.Widget _panel(
    String title,
    List<MoneyRow> rows, {
    PdfColor? head,
    int columns = 1,
    bool emphasiseLast = false,
  }) {
    if (rows.isEmpty) return pw.SizedBox();
    final h = head ?? PdfColors.grey800;

    pw.Widget row(MoneyRow r, bool strong) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
          child: pw.Row(children: [
            pw.Expanded(
              child: pw.Text(r.label,
                  style: pw.TextStyle(
                      fontSize: 8,
                      fontWeight: strong ? pw.FontWeight.bold : pw.FontWeight.normal)),
            ),
            pw.Text(r.amount,
                style: pw.TextStyle(
                    fontSize: 8,
                    fontWeight: strong ? pw.FontWeight.bold : pw.FontWeight.normal)),
          ]),
        );

    final last = rows.length - 1;
    pw.Widget content;
    if (columns == 2 && rows.length > 3) {
      final half = (rows.length / 2).ceil();
      content = pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(
          child: pw.Column(children: [
            for (var i = 0; i < half; i++) row(rows[i], emphasiseLast && i == last),
          ]),
        ),
        pw.Expanded(
          child: pw.Column(children: [
            for (var i = half; i < rows.length; i++) row(rows[i], emphasiseLast && i == last),
          ]),
        ),
      ]);
    } else {
      content = pw.Column(children: [
        for (var i = 0; i < rows.length; i++) row(rows[i], emphasiseLast && i == last),
      ]);
    }

    return pw.Container(
      decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey400, width: 0.4)),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          color: h,
          child: pw.Text(title.toUpperCase(),
              style: pw.TextStyle(
                  fontSize: 7, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
        ),
        pw.SizedBox(height: 3),
        content,
        pw.SizedBox(height: 3),
      ]),
    );
  }

  /// The whole document below the header, in the order an invoice reads.
  ///
  /// Formats that want their own arrangement compose the pieces themselves;
  /// this is what the rest use, and it is why none of them can be blank.
  static pw.Widget _fullBody(
    _Snap s, {
    PdfColor? head,
    PdfColor? accent,
    /// Off where the format already prints its own total in its own style, so
    /// the page does not carry the same figure twice.
    bool includeTotal = true,
  }) {
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      _vehicle(s, head: head),
      pw.SizedBox(height: 8),
      _stages(s, head: head),
      pw.SizedBox(height: 8),
      _uraBreakdown(s, head: head),
      if (s.taxLines.isNotEmpty) pw.SizedBox(height: 8),
      if (includeTotal) ...[
        _grandTotal(s, accent: accent),
        pw.SizedBox(height: 10),
      ] else ...[
        pw.Text(s.inWords,
            style: pw.TextStyle(
                fontSize: 8, fontStyle: pw.FontStyle.italic, color: PdfColors.grey800)),
        pw.SizedBox(height: 10),
      ],
      _bank(s, head: head),
      pw.SizedBox(height: 10),
      _closing(s),
    ]);
  }

  static pw.Widget _dealJacket(_Snap s) {
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Container(
        color: PdfColor.fromHex('F59E0B'),
        padding: const pw.EdgeInsets.all(8),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('VEHICLE DEAL JACKET',
                style: pw.TextStyle(font: pw.Font.courierBold(), fontSize: 16)),
            pw.Text(s.number, style: pw.TextStyle(font: pw.Font.courierBold(), fontSize: 12)),
          ],
        ),
      ),
      pw.SizedBox(height: 10),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(
          child: pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(border: pw.Border.all()),
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text('SOLD TO', style: pw.TextStyle(font: pw.Font.courierBold(), fontSize: 8)),
              pw.Text(s.buyer, style: pw.TextStyle(font: pw.Font.courier(), fontSize: 11)),
              pw.Text(s.buyerContact, style: pw.TextStyle(font: pw.Font.courier(), fontSize: 8)),
            ]),
          ),
        ),
        pw.SizedBox(width: 8),
        pw.Expanded(
          child: pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(border: pw.Border.all()),
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text('DEALER', style: pw.TextStyle(font: pw.Font.courierBold(), fontSize: 8)),
              pw.Text(s.company, style: pw.TextStyle(font: pw.Font.courier(), fontSize: 11)),
              pw.Text(s.companyLine, style: pw.TextStyle(font: pw.Font.courier(), fontSize: 8)),
            ]),
          ),
        ),
      ]),
      pw.SizedBox(height: 8),
      pw.Container(
        padding: const pw.EdgeInsets.all(10),
        color: PdfColors.black,
        child: pw.Text('VIN / CHASSIS  ${s.chassis}',
            style: pw.TextStyle(font: pw.Font.courierBold(), fontSize: 13, color: PdfColors.white)),
      ),
      pw.SizedBox(height: 8),
      _items(s, head: PdfColors.orange800),
      pw.SizedBox(height: 8),
      _fullBody(s, head: PdfColors.orange800, includeTotal: false),
      pw.SizedBox(height: 8),
      pw.Row(children: [
        pw.Expanded(child: _kv('Stock', s.stock)),
        pw.Expanded(child: _kv('Year', s.year)),
        pw.Expanded(child: _kv('Make', s.make)),
        pw.Expanded(child: _kv('Model', s.model)),
      ]),
      pw.SizedBox(height: 12),
      pw.Text('TOTAL DUE  ${s.money(s.total)}',
          textAlign: pw.TextAlign.right,
          style: pw.TextStyle(font: pw.Font.courierBold(), fontSize: 16)),
      pw.SizedBox(height: 16),
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text('Buyer ______________________', style: pw.TextStyle(font: pw.Font.courier(), fontSize: 9)),
        pw.Text('Dealer ______________________', style: pw.TextStyle(font: pw.Font.courier(), fontSize: 9)),
      ]),
    ]);
  }

  static pw.Widget _franchise(_Snap s) {
    return pw.Column(children: [
      pw.Container(
        color: PdfColor.fromHex('1E3A8A'),
        padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: pw.Row(children: [
          _logo(s, h: 36),
          pw.SizedBox(width: 12),
          pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(s.company.toUpperCase(),
                  style: pw.TextStyle(color: PdfColors.white, fontSize: 14, fontWeight: pw.FontWeight.bold)),
              pw.Text("BUYER'S ORDER",
                  style: const pw.TextStyle(color: PdfColors.white, fontSize: 9)),
            ]),
          ),
          pw.Text(s.number, style: const pw.TextStyle(color: PdfColors.white, fontSize: 11)),
        ]),
      ),
      pw.SizedBox(height: 12),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(child: pw.Column(children: [
          _kv('Purchaser', s.buyer),
          _kv('Phone', s.phone),
          _kv('Email', s.email),
        ])),
        pw.Expanded(child: pw.Column(children: [
          _kv('Vehicle', '${s.year} ${s.make} ${s.model}'),
          _kv('Color', s.color),
          _kv('Engine', s.engine),
        ])),
      ]),
      pw.SizedBox(height: 10),
      _items(s, head: PdfColor.fromHex('1E3A8A')),
      pw.SizedBox(height: 8),
      _fullBody(s, head: PdfColor.fromHex('1E3A8A'), includeTotal: false),
      pw.SizedBox(height: 8),
      pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Container(
          width: 200,
          padding: const pw.EdgeInsets.all(8),
          color: PdfColor.fromHex('1E3A8A'),
          child: pw.Text('OTD  ${s.money(s.total)}',
              textAlign: pw.TextAlign.right,
              style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 12)),
        ),
      ),
      pw.SizedBox(height: 12),
      pw.Row(children: [
        pw.Expanded(child: pw.Text('Purchaser signature ____________________\nDate ${s.date}', style: const pw.TextStyle(fontSize: 8))),
        pw.Expanded(child: pw.Text('Authorized dealer ____________________', style: const pw.TextStyle(fontSize: 8))),
      ]),
    ]);
  }

  static pw.Widget _commercial(_Snap s) {
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Text('COMMERCIAL INVOICE',
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(font: pw.Font.timesBold(), fontSize: 18)),
      pw.Container(height: 2, color: PdfColors.black, margin: const pw.EdgeInsets.symmetric(vertical: 6)),
      pw.Row(children: [
        pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text('SHIPPER / EXPORTER', style: pw.TextStyle(font: pw.Font.timesBold(), fontSize: 8)),
          pw.Text(s.company, style: pw.TextStyle(font: pw.Font.times(), fontSize: 11)),
          pw.Text(s.companyLine, style: pw.TextStyle(font: pw.Font.times(), fontSize: 8)),
        ])),
        pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text('CONSIGNEE / BUYER', style: pw.TextStyle(font: pw.Font.timesBold(), fontSize: 8)),
          pw.Text(s.buyer, style: pw.TextStyle(font: pw.Font.times(), fontSize: 11)),
          pw.Text(s.buyerContact, style: pw.TextStyle(font: pw.Font.times(), fontSize: 8)),
        ])),
      ]),
      pw.SizedBox(height: 8),
      pw.Row(children: [
        pw.Expanded(child: _kv('Invoice', s.number, w: 44)),
        pw.Expanded(child: _kv('Date', s.date)),
        pw.Expanded(child: _kv('Incoterms', 'CIF')),
        pw.Expanded(child: _kv('Origin', s.origin)),
      ]),
      pw.SizedBox(height: 8),
      _items(s),
      pw.SizedBox(height: 8),
      _fullBody(s, includeTotal: false),
      pw.SizedBox(height: 8),
      pw.Text('Marks: Chassis ${s.chassis}  |  ${s.year} ${s.make} ${s.model}  |  ${s.fuel}/${s.trans}',
          style: pw.TextStyle(font: pw.Font.timesItalic(), fontSize: 8)),
      pw.SizedBox(height: 12),
      pw.Text('Invoice value ${s.money(s.total)}',
          textAlign: pw.TextAlign.right,
          style: pw.TextStyle(font: pw.Font.timesBold(), fontSize: 14)),
      pw.Text('Bank: ${s.bank}', style: pw.TextStyle(font: pw.Font.times(), fontSize: 8)),
    ]);
  }

  static pw.Widget _proforma(_Snap s) {
    return pw.Stack(children: [
      pw.Center(
        child: pw.Transform.rotate(
          angle: -0.45,
          child: pw.Text('PROFORMA',
              style: pw.TextStyle(
                font: pw.Font.timesBold(),
                fontSize: 64,
                color: PdfColors.orange200,
              )),
        ),
      ),
      pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.Text(s.company, style: pw.TextStyle(font: pw.Font.timesBold(), fontSize: 16)),
        pw.Text('PROFORMA INVOICE  -  Valid 14 days', style: pw.TextStyle(font: pw.Font.timesItalic(), fontSize: 10)),
        pw.SizedBox(height: 12),
        _kv('No.', s.number),
        _kv('Buyer', s.buyer),
        _kv('Unit', '${s.year} ${s.make} ${s.model}  ${s.chassis}'),
        pw.SizedBox(height: 8),
        _items(s, head: PdfColor.fromHex('9A3412')),
      pw.SizedBox(height: 8),
      _fullBody(s, head: PdfColor.fromHex('9A3412'), includeTotal: false),
        pw.SizedBox(height: 8),
        pw.Text('Amount payable by TT: ${s.money(s.total)}',
            style: pw.TextStyle(font: pw.Font.timesBold(), fontSize: 13)),
      pw.SizedBox(height: 12),
        pw.Text('Bank transfer to:\n${s.bank}', style: pw.TextStyle(font: pw.Font.times(), fontSize: 8)),
        pw.Text('This is not a tax invoice. A commercial invoice follows payment.',
            style: pw.TextStyle(font: pw.Font.timesItalic(), fontSize: 8)),
      ]),
    ]);
  }

  static pw.Widget _luxury(_Snap s) {
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Container(
      color: PdfColor.fromHex('0C0A09'),
      padding: const pw.EdgeInsets.all(22),
      child: pw.Column(children: [
        if (s.logo != null) pw.Image(s.logo!, height: 40) else pw.Text(s.initials,
            style: pw.TextStyle(color: PdfColor.fromHex('C6A15B'), fontSize: 18, font: pw.Font.timesBold())),
        pw.SizedBox(height: 6),
        pw.Text(s.company.toUpperCase(),
            style: pw.TextStyle(color: PdfColors.white, font: pw.Font.timesBold(), fontSize: 14, letterSpacing: 2)),
        pw.Container(height: 0.6, color: PdfColor.fromHex('C6A15B'), margin: const pw.EdgeInsets.symmetric(vertical: 10)),
        pw.Text('PRIVATE SALE INVOICE',
            style: pw.TextStyle(color: PdfColor.fromHex('C6A15B'), font: pw.Font.times(), fontSize: 9, letterSpacing: 3)),
        pw.SizedBox(height: 16),
        pw.Text('${s.year}  ${s.make}  ${s.model}',
            style: pw.TextStyle(color: PdfColors.white, font: pw.Font.timesBold(), fontSize: 18)),
        pw.Text(s.chassis, style: pw.TextStyle(color: PdfColors.grey400, font: pw.Font.times(), fontSize: 9)),
        pw.SizedBox(height: 16),
        ...s.lines.map((e) => pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 3),
              child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
                pw.Text(e.$1, style: pw.TextStyle(color: PdfColors.grey300, font: pw.Font.times(), fontSize: 9)),
                pw.Text(s.money(e.$3), style: pw.TextStyle(color: PdfColors.white, font: pw.Font.times(), fontSize: 9)),
              ]),
            )),
        pw.Container(height: 0.6, color: PdfColor.fromHex('C6A15B'), margin: const pw.EdgeInsets.symmetric(vertical: 12)),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text(s.number, style: pw.TextStyle(color: PdfColors.grey500, font: pw.Font.times(), fontSize: 8)),
          pw.Text(s.money(s.total),
              style: pw.TextStyle(color: PdfColor.fromHex('C6A15B'), font: pw.Font.timesBold(), fontSize: 16)),
        ]),
      pw.SizedBox(height: 12),
        pw.Text(s.companyLine, style: pw.TextStyle(color: PdfColors.grey600, font: pw.Font.times(), fontSize: 7)),
      ]),
      ),
      pw.SizedBox(height: 14),
      _fullBody(s, head: PdfColor.fromHex('44403C'), includeTotal: false),
    ]);
  }

  static pw.Widget _vat(_Snap s) {
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(s.company, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
          pw.Text(s.companyLine, style: const pw.TextStyle(fontSize: 8)),
        ]),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.red, width: 1.5)),
          child: pw.Text('TAX INVOICE',
              style: pw.TextStyle(color: PdfColors.red, fontWeight: pw.FontWeight.bold, fontSize: 12)),
        ),
      ]),
      pw.SizedBox(height: 10),
      pw.Row(children: [
        pw.Expanded(child: _kv('Invoice', s.number, w: 44)),
        pw.Expanded(child: _kv('Tax point', s.date)),
        pw.Expanded(child: _kv('Customer', s.buyer)),
      ]),
      pw.SizedBox(height: 8),
      _items(s, head: PdfColors.red800),
      pw.SizedBox(height: 8),
      _fullBody(s, head: PdfColors.red800, includeTotal: false),
      pw.SizedBox(height: 8),
      pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Text('Net    ${s.money(s.netOfVat)}', style: const pw.TextStyle(fontSize: 9)),
          pw.Text('VAT    ${s.money(s.vat)}', style: const pw.TextStyle(fontSize: 9)),
          pw.Text('Gross  ${s.money(s.total)}',
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColors.red800)),
        ]),
      ),
      pw.SizedBox(height: 12),
      pw.Text('This document is a tax invoice for the supply of a motor vehicle.',
          style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700)),
    ]);
  }

  static pw.Widget _compact(_Snap s) {
    return pw.Column(children: [
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text(s.company, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
        pw.Text('${s.number}  ${s.date}', style: const pw.TextStyle(fontSize: 8)),
      ]),
      pw.Divider(),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(child: pw.Column(children: [
          _kv('Buyer', s.buyer, w: 44),
          _kv('Tel', s.phone, w: 44),
        ])),
        pw.Expanded(child: pw.Column(children: [
          _kv('Unit', '${s.make} ${s.model}', w: 44),
          _kv('VIN', s.chassis, w: 44),
        ])),
        pw.Expanded(child: pw.Column(children: [
          _kv('Year', s.year, w: 44),
          _kv('CC', s.engine, w: 44),
        ])),
      ]),
      pw.SizedBox(height: 6),
      _items(s),
      pw.SizedBox(height: 8),
      _fullBody(s, includeTotal: false),
      pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(s.money(s.total), style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold))),
    ]);
  }

  static pw.Widget _split(_Snap s) {
    // Was: halve the line items and call one half "Phase 1". With a single
    // fallback line that put everything in the left column and left the right
    // one empty. The invoice carries two real stages; this format exists to
    // show them.
    final a = [
      ...s.phase1,
      if (s.phase1Total > 0) (label: 'Total', amount: s.money(s.phase1Total)),
    ];
    final b = [
      ...s.phase2,
      if (s.phase2Total > 0) (label: 'Total', amount: s.money(s.phase2Total)),
    ];
    pw.Widget col(String title, PdfColor color, List<MoneyRow> rows) {
      return pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.all(10),
          color: color,
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(title, style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 11)),
            pw.SizedBox(height: 8),
            ...rows.map((e) => pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 6),
                  child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
                    pw.Expanded(child: pw.Text(e.label, style: const pw.TextStyle(color: PdfColors.white, fontSize: 8))),
                    pw.Text(e.amount, style: const pw.TextStyle(color: PdfColors.white, fontSize: 8)),
                  ]),
                )),
          ]),
        ),
      );
    }

    return pw.Column(children: [
      pw.Text(s.company, style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
      pw.Text('SPLIT SETTLEMENT  ${s.number}', style: const pw.TextStyle(fontSize: 9)),
      pw.SizedBox(height: 10),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        col('PHASE 1  -  UPFRONT', PdfColor.fromHex('166534'), a),
        pw.SizedBox(width: 8),
        col('PHASE 2  -  SETTLEMENT', PdfColor.fromHex('14532D'), b),
      ]),
      pw.SizedBox(height: 10),
      pw.Text('Combined due  ${s.money(s.total)}',
          style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('14532D'))),
      pw.SizedBox(height: 4),
      pw.Text(s.inWords,
          style: pw.TextStyle(fontSize: 8, fontStyle: pw.FontStyle.italic, color: PdfColors.grey800)),
      pw.SizedBox(height: 10),
      _vehicle(s, head: PdfColor.fromHex('166534')),
      pw.SizedBox(height: 8),
      _uraBreakdown(s, head: PdfColor.fromHex('166534')),
      if (s.taxLines.isNotEmpty) pw.SizedBox(height: 8),
      _bank(s, head: PdfColor.fromHex('166534')),
      pw.SizedBox(height: 10),
      _closing(s),
    ]);
  }

  static pw.Widget _ledger(_Snap s) {
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Text('SALES LEDGER  /  ${s.company}',
          style: pw.TextStyle(font: pw.Font.courierBold(), fontSize: 12)),
      pw.Text('${s.number}   ${s.date}   A/C ${s.buyer}',
          style: pw.TextStyle(font: pw.Font.courier(), fontSize: 8)),
      pw.SizedBox(height: 8),
      pw.Table(
        border: pw.TableBorder.all(width: 0.5),
        children: [
          pw.TableRow(children: [
            _td('Ref'),
            _td('Particulars'),
            _td('Dr', align: pw.TextAlign.right),
            _td('Cr', align: pw.TextAlign.right),
          ]),
          ...s.lines.asMap().entries.map((e) => pw.TableRow(children: [
                _td('${e.key + 1}'),
                _td(e.value.$1),
                _td(s.money(e.value.$3), align: pw.TextAlign.right),
                _td('-', align: pw.TextAlign.right),
              ])),
          pw.TableRow(children: [
            _td(''),
            _td('BALANCE'),
            _td(s.money(s.total), align: pw.TextAlign.right),
            _td(s.money(s.total), align: pw.TextAlign.right),
          ]),
        ],
      ),
      pw.SizedBox(height: 10),
      _fullBody(s, head: PdfColors.grey700, includeTotal: false),
    ]);
  }

  static pw.Widget _letterhead(_Snap s) {
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.all(12),
        color: PdfColor.fromHex('0F172A'),
        child: pw.Row(children: [
          _logo(s, h: 28),
          pw.SizedBox(width: 10),
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(s.company, style: pw.TextStyle(color: PdfColors.white, fontSize: 13, fontWeight: pw.FontWeight.bold)),
            pw.Text(s.companyLine, style: const pw.TextStyle(color: PdfColors.grey300, fontSize: 7)),
          ]),
        ]),
      ),
      pw.SizedBox(height: 16),
      pw.Text(s.date, style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
      pw.Text(s.buyer, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 10),
      pw.Text(
        'Re: Sale of ${s.year} ${s.make} ${s.model} (chassis ${s.chassis}).\n\n'
        'Please find the statement of charges for the vehicle described above. '
        'Payment is due by ${s.due}.',
        style: const pw.TextStyle(fontSize: 9, lineSpacing: 2),
      ),
      pw.SizedBox(height: 12),
      _items(s, head: PdfColor.fromHex('0F172A')),
      pw.SizedBox(height: 8),
      _fullBody(s, head: PdfColor.fromHex('0F172A'), includeTotal: false),
      pw.SizedBox(height: 8),
      pw.Text('Amount due: ${s.money(s.total)}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11)),
      pw.SizedBox(height: 12),
      pw.Text('Yours faithfully,\n${s.company}', style: const pw.TextStyle(fontSize: 9)),
    ]);
  }

  static pw.Widget _packing(_Snap s) {
    return pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Expanded(
        flex: 4,
        child: pw.Container(
          padding: const pw.EdgeInsets.all(10),
          color: PdfColor.fromHex('FEF3C7'),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text('PACKING LIST', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12)),
            pw.SizedBox(height: 8),
            _kv('Cargo', '1 used motor vehicle'),
            _kv('Make', s.make),
            _kv('Model', s.model),
            _kv('Year', s.year),
            _kv('Chassis', s.chassis),
            _kv('Engine', s.engine),
            _kv('Fuel', s.fuel),
            _kv('Trans.', s.trans),
            _kv('Color', s.color),
            _kv('Origin', s.origin),
            _kv('Weight', 'N/A'),
          ]),
        ),
      ),
      pw.SizedBox(width: 8),
      pw.Expanded(
        flex: 6,
        child: pw.Column(children: [
          pw.Text('INVOICE ${s.number}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 8),
          _items(s, head: PdfColor.fromHex('92400E')),
      pw.SizedBox(height: 8),
      _fullBody(s, head: PdfColor.fromHex('92400E'), includeTotal: false),
          pw.SizedBox(height: 8),
          pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Text(s.money(s.total), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 13))),
        ]),
      ),
    ]);
  }

  static pw.Widget _workshop(_Snap s) {
    return pw.Column(children: [
      pw.Container(
        width: double.infinity,
        color: PdfColor.fromHex('CA8A04'),
        padding: const pw.EdgeInsets.all(10),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text('JOB CARD / SALES RO', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 14)),
          pw.Text(s.number),
        ]),
      ),
      pw.SizedBox(height: 8),
      pw.Text('${s.year} ${s.make} ${s.model}   chassis ${s.chassis}',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11)),
      pw.Text('Customer: ${s.buyer}   ${s.phone}', style: const pw.TextStyle(fontSize: 9)),
      pw.SizedBox(height: 8),
      _items(s, head: PdfColors.grey800),
      pw.SizedBox(height: 8),
      _fullBody(s, head: PdfColors.grey800, includeTotal: false),
      pw.SizedBox(height: 8),
      pw.Text('Amount  ${s.money(s.total)}', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 12),
      pw.Text('Bay tech _____________    QC _____________    Released _____________',
          style: const pw.TextStyle(fontSize: 8)),
    ]);
  }

  static pw.Widget _quote(_Snap s) {
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Row(children: [
        pw.Container(
          color: PdfColor.fromHex('059669'),
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: pw.Text('QUOTATION',
              style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 10)),
        ),
      pw.SizedBox(height: 12),
        pw.Text('Valid until ${s.due}', style: const pw.TextStyle(fontSize: 8)),
      ]),
      pw.SizedBox(height: 10),
      pw.Text(s.company, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
      pw.Text('Prepared for ${s.buyer}', style: const pw.TextStyle(fontSize: 10)),
      pw.SizedBox(height: 12),
      pw.Text('Proposed unit: ${s.year} ${s.make} ${s.model}', style: const pw.TextStyle(fontSize: 11)),
      pw.SizedBox(height: 8),
      _items(s, head: PdfColor.fromHex('059669')),
      pw.SizedBox(height: 8),
      _fullBody(s, head: PdfColor.fromHex('059669'), includeTotal: false),
      pw.SizedBox(height: 10),
      pw.Text('Quoted total  ${s.money(s.total)}',
          style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('064E3B'))),
      pw.SizedBox(height: 12),
      pw.Text('Accept [  ]     Decline [  ]     Date ________     Signature ________',
          style: const pw.TextStyle(fontSize: 9)),
    ]);
  }

  static pw.Widget _spine(_Snap s) {
    return pw.Row(children: [
      pw.Container(
        width: 48,
        color: PdfColor.fromHex('18181B'),
        padding: const pw.EdgeInsets.all(8),
        child: pw.Center(
          child: pw.Transform.rotate(
            angle: 1.5708,
            child: pw.Text(s.company.toUpperCase(),
                style: pw.TextStyle(color: PdfColors.white, fontSize: 10, fontWeight: pw.FontWeight.bold, letterSpacing: 1.4)),
          ),
        ),
      ),
      pw.Expanded(
        child: pw.Padding(
          padding: const pw.EdgeInsets.all(18),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text('INVOICE', style: const pw.TextStyle(fontSize: 22, letterSpacing: 4)),
            pw.Text(s.number, style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600)),
            pw.SizedBox(height: 16),
            _items(s, head: PdfColors.grey900),
      pw.SizedBox(height: 8),
      _fullBody(s, head: PdfColors.grey900, includeTotal: false),
            pw.SizedBox(height: 10),
            pw.Align(
                alignment: pw.Alignment.centerRight,
                child: pw.Text(s.money(s.total), style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold))),
      pw.SizedBox(height: 12),
            pw.Text('${s.buyer}  |  ${s.year} ${s.make} ${s.model}', style: const pw.TextStyle(fontSize: 8)),
          ]),
        ),
      ),
    ]);
  }

  static pw.Widget _certificate(_Snap s) {
    return pw.Container(
      decoration: pw.BoxDecoration(
        border: pw.Border.all(width: 3),
      ),
      padding: const pw.EdgeInsets.all(6),
      child: pw.Container(
        decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.8)),
        padding: const pw.EdgeInsets.all(18),
        child: pw.Column(children: [
          pw.Text('CERTIFICATE OF SALE',
              style: pw.TextStyle(font: pw.Font.timesBold(), fontSize: 18, letterSpacing: 2)),
          pw.SizedBox(height: 6),
          pw.Text('This certifies that', style: pw.TextStyle(font: pw.Font.timesItalic(), fontSize: 10)),
          pw.Text(s.buyer, style: pw.TextStyle(font: pw.Font.timesBold(), fontSize: 14)),
          pw.Text('has purchased from ${s.company} the motor vehicle',
              style: pw.TextStyle(font: pw.Font.times(), fontSize: 10)),
          pw.SizedBox(height: 12),
          pw.Text('${s.year} ${s.make} ${s.model}', style: pw.TextStyle(font: pw.Font.timesBold(), fontSize: 16)),
          pw.Text('Chassis  ${s.chassis}', style: pw.TextStyle(font: pw.Font.times(), fontSize: 10)),
          pw.SizedBox(height: 16),
          _items(s),
      pw.SizedBox(height: 8),
      _fullBody(s, includeTotal: false),
          pw.SizedBox(height: 10),
          pw.Text('Consideration  ${s.money(s.total)}',
              style: pw.TextStyle(font: pw.Font.timesBold(), fontSize: 13)),
      pw.SizedBox(height: 12),
          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            pw.Text('Issued ${s.date}\nNo. ${s.number}', style: pw.TextStyle(font: pw.Font.times(), fontSize: 8)),
            pw.Text('_______________________\nAuthorized signatory',
                textAlign: pw.TextAlign.center, style: pw.TextStyle(font: pw.Font.times(), fontSize: 8)),
          ]),
        ]),
      ),
    );
  }

  static List<pw.Widget> _tellerRows(
      _Snap s, String title, List<MoneyRow> rows, double total) {
    if (rows.isEmpty && total <= 0) return const [];
    return [
      pw.Text('--------------------------------',
          style: pw.TextStyle(font: pw.Font.courier(), fontSize: 10)),
      pw.Text(title, style: pw.TextStyle(font: pw.Font.courierBold(), fontSize: 8)),
      ...rows.map((r) => pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                  child: pw.Text(r.label,
                      style: pw.TextStyle(font: pw.Font.courier(), fontSize: 7))),
              pw.Text(r.amount, style: pw.TextStyle(font: pw.Font.courier(), fontSize: 7)),
            ],
          )),
      if (total > 0)
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text('Total', style: pw.TextStyle(font: pw.Font.courierBold(), fontSize: 7)),
          pw.Text(s.money(total), style: pw.TextStyle(font: pw.Font.courierBold(), fontSize: 7)),
        ]),
    ];
  }

  static pw.Widget _teller(_Snap s) {
    return pw.Center(
      child: pw.Container(
        width: 320,
        child: pw.Column(children: [
          pw.Text(s.company.toUpperCase(),
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(font: pw.Font.courierBold(), fontSize: 11)),
          pw.Text(s.companyLine, textAlign: pw.TextAlign.center, style: pw.TextStyle(font: pw.Font.courier(), fontSize: 7)),
          pw.Text('--------------------------------', style: pw.TextStyle(font: pw.Font.courier(), fontSize: 10)),
          pw.Text('INVOICE ${s.number}', style: pw.TextStyle(font: pw.Font.courier(), fontSize: 9)),
          pw.Text(s.date, style: pw.TextStyle(font: pw.Font.courier(), fontSize: 8)),
          pw.Text('--------------------------------', style: pw.TextStyle(font: pw.Font.courier(), fontSize: 10)),
          ...s.lines.asMap().entries.map((e) => pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Expanded(
                      child: pw.Text('${e.key + 1}. ${e.value.$1}',
                          style: pw.TextStyle(font: pw.Font.courier(), fontSize: 8))),
                  pw.Text(s.money(e.value.$3), style: pw.TextStyle(font: pw.Font.courier(), fontSize: 8)),
                ],
              )),
          pw.Text('================================', style: pw.TextStyle(font: pw.Font.courier(), fontSize: 10)),
          pw.Text('TOTAL  ${s.money(s.total)}', style: pw.TextStyle(font: pw.Font.courierBold(), fontSize: 11)),
          pw.Text('================================', style: pw.TextStyle(font: pw.Font.courier(), fontSize: 10)),
          pw.SizedBox(height: 8),
          pw.Text('${s.year} ${s.make} ${s.model}\n${s.chassis}',
              textAlign: pw.TextAlign.center, style: pw.TextStyle(font: pw.Font.courier(), fontSize: 8)),
          pw.SizedBox(height: 8),
          ..._tellerRows(s, 'FIRST INSTALLMENT', s.phase1, s.phase1Total),
          ..._tellerRows(s, 'SECOND INSTALLMENT', s.phase2, s.phase2Total),
          if (s.bankRows.isNotEmpty) ...[
            pw.Text('--------------------------------',
                style: pw.TextStyle(font: pw.Font.courier(), fontSize: 10)),
            ...s.bankRows.map((r) => pw.Text('${r.label}: ${r.amount}',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: pw.Font.courier(), fontSize: 7))),
          ],
          pw.SizedBox(height: 6),
          pw.Text(s.inWords,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(font: pw.Font.courier(), fontSize: 7)),
          pw.SizedBox(height: 6),
          pw.Text('Thank you', style: pw.TextStyle(font: pw.Font.courier(), fontSize: 8)),
        ]),
      ),
    );
  }
}

/// One labelled money row on the invoice. A record rather than a widget so the
/// same figures can be laid out twenty different ways.
typedef MoneyRow = ({String label, String amount});

class _Snap {
  _Snap({
    required this.company,
    required this.initials,
    required this.companyLine,
    required this.bank,
    required this.number,
    required this.date,
    required this.due,
    required this.buyer,
    required this.phone,
    required this.email,
    required this.buyerContact,
    required this.make,
    required this.model,
    required this.year,
    required this.chassis,
    required this.engine,
    required this.fuel,
    required this.trans,
    required this.color,
    required this.origin,
    required this.stock,
    required this.lines,
    required this.subtotal,
    required this.tax,
    required this.total,
    required this.logo,
    required this.phase1,
    required this.phase2,
    required this.taxLines,
    required this.phase1Total,
    required this.phase2Total,
    required this.inWords,
    required this.bankRows,
    required this.terms,
    required this.dutyFree,
    required this.taxSheet,
    required this.vatCharged,
  });

  final String company, initials, companyLine, bank, number, date, due;
  final String buyer, phone, email, buyerContact;
  final String make, model, year, chassis, engine, fuel, trans, color, origin, stock;
  final List<(String, int, double)> lines;
  final double subtotal, tax, total;
  final pw.ImageProvider? logo;

  /// What the customer actually pays, in the two stages a Ugandan import is
  /// paid in: the money that gets the vehicle to the country, then the money
  /// that gets it registered.
  ///
  /// These are the rows every one of the twenty formats has to show. A format
  /// chooses how they look; it does not choose whether the customer is told
  /// what they are paying for.
  final List<MoneyRow> phase1, phase2;

  /// The URA breakdown behind `Taxes payable` — CV, import duty, VAT, WHT, the
  /// levies. Empty when the invoice was written without one.
  final List<MoneyRow> taxLines;

  final double phase1Total, phase2Total;
  final String inWords;
  final List<MoneyRow> bankRows;
  final String terms;
  final bool dutyFree;
  final String taxSheet;
  final double vatCharged;

  String money(double n) => NumberFormat.currency(symbol: 'UGX ', decimalDigits: 0).format(n);

  /// The VAT actually charged, which is a line in the URA assessment.
  ///
  /// **Not** `invoice.taxAmount`: that is computed from `invoice.items`, and a
  /// car sale has none, so it is zero on every one of these. A tax invoice
  /// printing "VAT UGX 0" beside a sixty-three million shilling total is worse
  /// than one that does not mention VAT at all.
  double get vat => vatCharged;
  double get netOfVat => total - vatCharged;

  static Future<_Snap> from(Invoice invoice) async {
    final p = CompanyConfig.instance.profile;
    // Where a car sale's money really lives: partly in typed columns, partly in
    // the notes blob. `invoice.items` is empty on almost every one of these,
    // which is why a renderer reading only that shows a blank page.
    final n = InvoiceNotes.parse(invoice.notes);

    // Prefer the typed column, fall back to the blob — the order pdf_service
    // has always used, kept identical so the formats cannot disagree with the
    // original layouts about a figure.
    double pick(double column, double? note) =>
        column != 0.0 ? column : (note ?? 0.0);

    String m(double v) =>
        NumberFormat.currency(symbol: 'UGX ', decimalDigits: 0).format(v);
    String usd(double v) => NumberFormat.currency(symbol: r'$', decimalDigits: 2).format(v);

    final rate = pick(invoice.exchangeRate, n.phase1Rate);
    final cfMombasa = n.cfMombasaUsd ?? 0.0;
    final cfKampala = n.cfKampalaUsd ?? 0.0;
    final clearance = pick(invoice.clearanceFeeUSD, n.clearanceUsd);
    final tt = n.ttUsd ?? 0.0;
    final carUsd = invoice.carPriceUSD;

    final phase1 = <MoneyRow>[
      if (carUsd > 0) (label: 'Vehicle (CIF)', amount: usd(carUsd)),
      if (cfMombasa > 0) (label: 'C&F Mombasa', amount: usd(cfMombasa)),
      if (clearance > 0) (label: 'Clearance Mombasa to Kampala', amount: usd(clearance)),
      if (cfKampala > 0) (label: 'C&F Kampala', amount: usd(cfKampala)),
      if (tt > 0) (label: 'TT charges', amount: usd(tt)),
      if (rate > 0)
        (label: 'Exchange rate', amount: NumberFormat('#,##0.00').format(rate)),
    ];

    final taxesUra = pick(invoice.taxesURA, n.taxesUra);
    final plates = pick(invoice.numberPlatesFee, n.plates);
    final insurance = pick(invoice.thirdPartyInsurance, n.insurance);
    final agent = pick(invoice.agencyFees, n.agent);
    final registration = n.registrationProcess ?? 0.0;

    final phase2 = <MoneyRow>[
      if (taxesUra > 0) (label: 'Taxes payable to URA', amount: m(taxesUra)),
      if (plates > 0) (label: 'Number plates', amount: m(plates)),
      if (insurance > 0) (label: 'Third-party insurance', amount: m(insurance)),
      if (agent > 0) (label: 'Agency fees', amount: m(agent)),
      if (registration > 0) (label: 'Registration process', amount: m(registration)),
    ];

    // The URA breakdown behind "Taxes payable". Shown where a format has room,
    // because a Ugandan buyer being asked for eighteen million in tax is owed
    // the arithmetic.
    final taxLines = <MoneyRow>[
      if ((n.cv ?? 0) > 0) (label: 'Customs value (CV)', amount: m(n.cv!)),
      if ((n.importDuty ?? 0) > 0) (label: 'Import duty', amount: m(n.importDuty!)),
      if ((n.vat ?? 0) > 0) (label: 'VAT', amount: m(n.vat!)),
      if ((n.wht ?? 0) > 0) (label: 'Withholding tax', amount: m(n.wht!)),
      if ((n.envLevy ?? 0) > 0) (label: 'Environmental levy', amount: m(n.envLevy!)),
      if ((n.infra ?? 0) > 0) (label: 'Infrastructure levy', amount: m(n.infra!)),
      if ((n.idf ?? 0) > 0) (label: 'IDF', amount: m(n.idf!)),
      if ((n.regFee ?? 0) > 0) (label: 'Registration fee', amount: m(n.regFee!)),
      if ((n.stamp ?? 0) > 0) (label: 'Stamp duty', amount: m(n.stamp!)),
      if ((n.regForm ?? 0) > 0) (label: 'Registration form', amount: m(n.regForm!)),
    ];

    final bank = p.bank;
    final bankRows = <MoneyRow>[
      if (bank.payee.isNotEmpty) (label: 'Payee', amount: bank.payee),
      if (bank.bankName.isNotEmpty) (label: 'Bank', amount: bank.bankName),
      if (bank.bankAddress.isNotEmpty) (label: 'Bank address', amount: bank.bankAddress),
      if (bank.accountNumberUgx.isNotEmpty)
        (label: 'Account (UGX)', amount: bank.accountNumberUgx),
      if (bank.accountNumberUsd.isNotEmpty)
        (label: 'Account (USD)', amount: bank.accountNumberUsd),
      if (bank.swiftCode.isNotEmpty) (label: 'SWIFT', amount: bank.swiftCode),
      if (bank.bankCode.isNotEmpty) (label: 'Bank code', amount: bank.bankCode),
      if (bank.branchCode.isNotEmpty) (label: 'Branch code', amount: bank.branchCode),
    ];
    Customer? c = invoice.customer;
    final bytes = await CompanyConfig.instance.logoBytes();
    pw.ImageProvider? logo;
    if (bytes.isNotEmpty) logo = pw.MemoryImage(bytes);
    final lines = invoice.items
        .where((i) {
          final n = i.productName.toLowerCase();
          return !(n.startsWith('cif') && i.description.toLowerCase().contains('reference'));
        })
        .map((i) => (i.productName, i.quantity, i.lineTotal))
        .toList();
    if (lines.isEmpty) {
      lines.add(('Vehicle charges', 1, invoice.totalAmount));
    }
    return _Snap(
      company: StandardItems.companyName,
      initials: CompanyConfig.instance.initials.isEmpty ? 'CO' : CompanyConfig.instance.initials,
      companyLine: [p.addressLine, p.phone1, p.email].where((e) => e.trim().isNotEmpty).join('  |  '),
      bank: [
        if (p.bank.bankName.isNotEmpty) p.bank.bankName,
        if (p.bank.accountNumberUgx.isNotEmpty) 'UGX ${p.bank.accountNumberUgx}',
        if (p.bank.accountNumberUsd.isNotEmpty) 'USD ${p.bank.accountNumberUsd}',
      ].join('  |  '),
      number: invoice.invoiceNumber,
      date: DateFormat('dd MMM yyyy').format(invoice.invoiceDate),
      due: DateFormat('dd MMM yyyy').format(invoice.dueDate),
      buyer: c?.name ?? 'Customer',
      phone: c?.phone ?? '',
      email: c?.email ?? '',
      buyerContact: [c?.phone ?? '', c?.email ?? '', c?.address ?? ''].where((e) => e.isNotEmpty).join(' | '),
      make: invoice.vehicleMake,
      model: invoice.displayModel,
      year: invoice.vehicleYear == 0 ? '' : '${invoice.vehicleYear}',
      chassis: invoice.chassisNo.isEmpty ? '-' : invoice.chassisNo,
      engine: invoice.engineSize,
      fuel: invoice.fuelType,
      trans: invoice.transmission,
      color: invoice.color,
      origin: invoice.countryOfOrigin,
      stock: invoice.stockNo,
      lines: lines,
      subtotal: invoice.subtotal,
      tax: invoice.taxAmount,
      total: invoice.totalAmount,
      logo: logo,
      phase1: phase1,
      phase2: phase2,
      taxLines: taxLines,
      phase1Total: pick(invoice.firstInstallmentUGX, n.phase1TotalUgx),
      phase2Total: pick(invoice.secondInstallmentUGX, n.secondInstallment),
      inWords: AmountWords.ugx(invoice.totalAmount),
      bankRows: bankRows,
      terms: invoice.terms,
      dutyFree: invoice.dutyFree || (n.dutyFree ?? false),
      taxSheet: n.sheetUsed ?? '',
      vatCharged: n.vat ?? invoice.taxAmount,
    );
  }
}
