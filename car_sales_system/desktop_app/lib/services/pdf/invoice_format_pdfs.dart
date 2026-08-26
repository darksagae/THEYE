import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/customer.dart';
import '../../models/invoice.dart';
import '../../models/standard_items.dart';
import '../company/company_config.dart';

/// Distinct PDF layouts for the extra invoice formats (5–20).
class InvoiceFormatPdfs {
  InvoiceFormatPdfs._();

  static Future<Uint8List> render(
    InvoiceFormatId format,
    Invoice invoice,
  ) async {
    final snap = await _Snap.from(invoice);
    final pdf = pw.Document();
    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: _marginFor(format),
        build: (_) => _page(format, snap),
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
      pw.Row(children: [
        pw.Expanded(child: _kv('Stock', s.stock)),
        pw.Expanded(child: _kv('Year', s.year)),
        pw.Expanded(child: _kv('Make', s.make)),
        pw.Expanded(child: _kv('Model', s.model)),
      ]),
      pw.Spacer(),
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
      pw.Spacer(),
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
        pw.Expanded(child: _kv('Invoice', s.number)),
        pw.Expanded(child: _kv('Date', s.date)),
        pw.Expanded(child: _kv('Incoterms', 'CIF')),
        pw.Expanded(child: _kv('Origin', s.origin)),
      ]),
      pw.SizedBox(height: 8),
      _items(s),
      pw.SizedBox(height: 8),
      pw.Text('Marks: Chassis ${s.chassis}  |  ${s.year} ${s.make} ${s.model}  |  ${s.fuel}/${s.trans}',
          style: pw.TextStyle(font: pw.Font.timesItalic(), fontSize: 8)),
      pw.Spacer(),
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
        pw.Text('PROFORMA INVOICE  •  Valid 14 days', style: pw.TextStyle(font: pw.Font.timesItalic(), fontSize: 10)),
        pw.SizedBox(height: 12),
        _kv('No.', s.number),
        _kv('Buyer', s.buyer),
        _kv('Unit', '${s.year} ${s.make} ${s.model}  ${s.chassis}'),
        pw.SizedBox(height: 8),
        _items(s, head: PdfColor.fromHex('9A3412')),
        pw.SizedBox(height: 8),
        pw.Text('Amount payable by TT: ${s.money(s.total)}',
            style: pw.TextStyle(font: pw.Font.timesBold(), fontSize: 13)),
        pw.Spacer(),
        pw.Text('Bank transfer to:\n${s.bank}', style: pw.TextStyle(font: pw.Font.times(), fontSize: 8)),
        pw.Text('This is not a tax invoice. A commercial invoice follows payment.',
            style: pw.TextStyle(font: pw.Font.timesItalic(), fontSize: 8)),
      ]),
    ]);
  }

  static pw.Widget _luxury(_Snap s) {
    return pw.Container(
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
        pw.Spacer(),
        pw.Text(s.companyLine, style: pw.TextStyle(color: PdfColors.grey600, font: pw.Font.times(), fontSize: 7)),
      ]),
    );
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
        pw.Expanded(child: _kv('Invoice', s.number)),
        pw.Expanded(child: _kv('Tax point', s.date)),
        pw.Expanded(child: _kv('Customer', s.buyer)),
      ]),
      pw.SizedBox(height: 8),
      _items(s, head: PdfColors.red800),
      pw.SizedBox(height: 8),
      pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Text('Net    ${s.money(s.subtotal)}', style: const pw.TextStyle(fontSize: 9)),
          pw.Text('VAT    ${s.money(s.tax)}', style: const pw.TextStyle(fontSize: 9)),
          pw.Text('Gross  ${s.money(s.total)}',
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColors.red800)),
        ]),
      ),
      pw.Spacer(),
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
      pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(s.money(s.total), style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold))),
    ]);
  }

  static pw.Widget _split(_Snap s) {
    final mid = (s.lines.length / 2).ceil();
    final a = s.lines.take(mid).toList();
    final b = s.lines.skip(mid).toList();
    pw.Widget col(String title, PdfColor color, List<(String, int, double)> rows) {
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
                    pw.Expanded(child: pw.Text(e.$1, style: const pw.TextStyle(color: PdfColors.white, fontSize: 8))),
                    pw.Text(s.money(e.$3), style: const pw.TextStyle(color: PdfColors.white, fontSize: 8)),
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
        col('PHASE 1  —  UPFRONT', PdfColor.fromHex('166534'), a),
        pw.SizedBox(width: 8),
        col('PHASE 2  —  SETTLEMENT', PdfColor.fromHex('14532D'), b),
      ]),
      pw.SizedBox(height: 10),
      pw.Text('Combined due  ${s.money(s.total)}',
          style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('14532D'))),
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
                _td('—', align: pw.TextAlign.right),
              ])),
          pw.TableRow(children: [
            _td(''),
            _td('BALANCE'),
            _td(s.money(s.total), align: pw.TextAlign.right),
            _td(s.money(s.total), align: pw.TextAlign.right),
          ]),
        ],
      ),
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
      pw.Text('Amount due: ${s.money(s.total)}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11)),
      pw.Spacer(),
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
      pw.Text('Amount  ${s.money(s.total)}', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
      pw.Spacer(),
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
        pw.Spacer(),
        pw.Text('Valid until ${s.due}', style: const pw.TextStyle(fontSize: 8)),
      ]),
      pw.SizedBox(height: 10),
      pw.Text(s.company, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
      pw.Text('Prepared for ${s.buyer}', style: const pw.TextStyle(fontSize: 10)),
      pw.SizedBox(height: 12),
      pw.Text('Proposed unit: ${s.year} ${s.make} ${s.model}', style: const pw.TextStyle(fontSize: 11)),
      pw.SizedBox(height: 8),
      _items(s, head: PdfColor.fromHex('059669')),
      pw.SizedBox(height: 10),
      pw.Text('Quoted total  ${s.money(s.total)}',
          style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('064E3B'))),
      pw.Spacer(),
      pw.Text('Accept  ☐     Decline  ☐     Date ________     Signature ________',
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
            pw.SizedBox(height: 10),
            pw.Align(
                alignment: pw.Alignment.centerRight,
                child: pw.Text(s.money(s.total), style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold))),
            pw.Spacer(),
            pw.Text('${s.buyer}  ·  ${s.year} ${s.make} ${s.model}', style: const pw.TextStyle(fontSize: 8)),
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
          pw.SizedBox(height: 10),
          pw.Text('Consideration  ${s.money(s.total)}',
              style: pw.TextStyle(font: pw.Font.timesBold(), fontSize: 13)),
          pw.Spacer(),
          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            pw.Text('Issued ${s.date}\nNo. ${s.number}', style: pw.TextStyle(font: pw.Font.times(), fontSize: 8)),
            pw.Text('_______________________\nAuthorized signatory',
                textAlign: pw.TextAlign.center, style: pw.TextStyle(font: pw.Font.times(), fontSize: 8)),
          ]),
        ]),
      ),
    );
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
          pw.Text('Thank you', style: pw.TextStyle(font: pw.Font.courier(), fontSize: 8)),
        ]),
      ),
    );
  }
}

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
  });

  final String company, initials, companyLine, bank, number, date, due;
  final String buyer, phone, email, buyerContact;
  final String make, model, year, chassis, engine, fuel, trans, color, origin, stock;
  final List<(String, int, double)> lines;
  final double subtotal, tax, total;
  final pw.ImageProvider? logo;

  String money(double n) => NumberFormat.currency(symbol: 'UGX ', decimalDigits: 0).format(n);

  static Future<_Snap> from(Invoice invoice) async {
    final p = CompanyConfig.instance.profile;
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
      companyLine: [p.addressLine, p.phone1, p.email].where((e) => e.trim().isNotEmpty).join(' · '),
      bank: [
        if (p.bank.bankName.isNotEmpty) p.bank.bankName,
        if (p.bank.accountNumberUgx.isNotEmpty) 'UGX ${p.bank.accountNumberUgx}',
        if (p.bank.accountNumberUsd.isNotEmpty) 'USD ${p.bank.accountNumberUsd}',
      ].join('  ·  '),
      number: invoice.invoiceNumber,
      date: DateFormat('dd MMM yyyy').format(invoice.invoiceDate),
      due: DateFormat('dd MMM yyyy').format(invoice.dueDate),
      buyer: c?.name ?? 'Customer',
      phone: c?.phone ?? '',
      email: c?.email ?? '',
      buyerContact: [c?.phone ?? '', c?.email ?? '', c?.address ?? ''].where((e) => e.isNotEmpty).join(' · '),
      make: invoice.vehicleMake,
      model: invoice.displayModel,
      year: invoice.vehicleYear == 0 ? '' : '${invoice.vehicleYear}',
      chassis: invoice.chassisNo.isEmpty ? '—' : invoice.chassisNo,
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
    );
  }
}
