import 'company_config.dart';
import 'package:flutter/material.dart';

class InvoiceFormatInfo {
  final InvoiceFormatId id;
  final String title;
  final String inspiredBy;
  final String description;
  final Color ink;
  final Color paper;
  final Color accent;

  const InvoiceFormatInfo({
    required this.id,
    required this.title,
    required this.inspiredBy,
    required this.description,
    required this.ink,
    required this.paper,
    required this.accent,
  });
}

/// 20 company-selectable invoice designs. One format is active at a time.
class InvoiceFormatCatalog {
  InvoiceFormatCatalog._();

  static const List<InvoiceFormatInfo> all = [
    InvoiceFormatInfo(
      id: InvoiceFormatId.classic,
      title: 'Classic import',
      inspiredBy: 'East African used-import dealers',
      description:
          'Tax-summary layout: C&F, URA breakdown, bank footer, logo watermark.',
      ink: Color(0xFF111111),
      paper: Color(0xFFF7F7F5),
      accent: Color(0xFF3A3A3A),
    ),
    InvoiceFormatInfo(
      id: InvoiceFormatId.modern,
      title: 'Modern showroom',
      inspiredBy: 'Pinterest modern dealer invoices',
      description: 'Bold header band, airy tables, strong totals block.',
      ink: Color(0xFF1A1A1A),
      paper: Color(0xFFFFFFFF),
      accent: Color(0xFF2D2D2D),
    ),
    InvoiceFormatInfo(
      id: InvoiceFormatId.minimal,
      title: 'Minimal grid',
      inspiredBy: 'Scandinavian auto invoices',
      description: 'Black & white, tight grid, small type, maximum whitespace.',
      ink: Color(0xFF000000),
      paper: Color(0xFFFFFFFF),
      accent: Color(0xFF888888),
    ),
    InvoiceFormatInfo(
      id: InvoiceFormatId.elegant,
      title: 'Elegant quotation',
      inspiredBy: 'Full-letter luxury quotes',
      description: 'Serif title, framed totals, classic quotation structure.',
      ink: Color(0xFF1C1917),
      paper: Color(0xFFFAF7F2),
      accent: Color(0xFF78716C),
    ),
    InvoiceFormatInfo(
      id: InvoiceFormatId.dealJacket,
      title: 'Deal jacket',
      inspiredBy: 'US deal-jacket / DSA stock jacket',
      description:
          'VIN-first jacket: stock, keys, buyer block, checklist, courier type.',
      ink: Color(0xFF111827),
      paper: Color(0xFFFFFBEB),
      accent: Color(0xFFB45309),
    ),
    InvoiceFormatInfo(
      id: InvoiceFormatId.franchiseShowroom,
      title: 'Franchise buyer order',
      inspiredBy: 'US franchise buyer’s order',
      description:
          'MSRP-style columns, options, doc fee, OTD total, dual signatures.',
      ink: Color(0xFF0F172A),
      paper: Color(0xFFF8FAFC),
      accent: Color(0xFF1E3A8A),
    ),
    InvoiceFormatInfo(
      id: InvoiceFormatId.commercialExport,
      title: 'Commercial export',
      inspiredBy: 'International commercial invoices',
      description:
          'Shipper / consignee, Incoterms, origin, HS-style vehicle line.',
      ink: Color(0xFF1F2937),
      paper: Color(0xFFFFFFFF),
      accent: Color(0xFF111827),
    ),
    InvoiceFormatInfo(
      id: InvoiceFormatId.proforma,
      title: 'Proforma TT',
      inspiredBy: 'Japan–Africa proforma invoices',
      description: 'PROFORMA watermark, validity, TT / bank instructions.',
      ink: Color(0xFF292524),
      paper: Color(0xFFFFF7ED),
      accent: Color(0xFF9A3412),
    ),
    InvoiceFormatInfo(
      id: InvoiceFormatId.luxuryNoir,
      title: 'Luxury noir',
      inspiredBy: 'Porsche / Bentley letter invoices',
      description: 'Black masthead, gold rules, centered serif identity.',
      ink: Color(0xFFF5F5F4),
      paper: Color(0xFF0C0A09),
      accent: Color(0xFFC6A15B),
    ),
    InvoiceFormatInfo(
      id: InvoiceFormatId.vatTaxInvoice,
      title: 'VAT tax invoice',
      inspiredBy: 'UK / EU VAT tax invoices',
      description: 'TAX INVOICE stamp, TIN boxes, net / VAT / gross.',
      ink: Color(0xFF7F1D1D),
      paper: Color(0xFFFFFFFF),
      accent: Color(0xFFB91C1C),
    ),
    InvoiceFormatInfo(
      id: InvoiceFormatId.compactSheet,
      title: 'Compact A4',
      inspiredBy: 'Dense Japanese export sheets',
      description: 'Packed one-pager: three mini tables, tiny labels.',
      ink: Color(0xFF18181B),
      paper: Color(0xFFFAFAFA),
      accent: Color(0xFF52525B),
    ),
    InvoiceFormatInfo(
      id: InvoiceFormatId.splitPayment,
      title: 'Split payment',
      inspiredBy: 'Import phase-1 / phase-2 billing',
      description: 'Two equal columns: upfront costs vs settlement.',
      ink: Color(0xFF14532D),
      paper: Color(0xFFF0FDF4),
      accent: Color(0xFF166534),
    ),
    InvoiceFormatInfo(
      id: InvoiceFormatId.ledgerGrid,
      title: 'Accounts ledger',
      inspiredBy: 'Bookkeeping ledgers',
      description: 'Full ruled grid, debit/credit feel, courier figures.',
      ink: Color(0xFF1E3A8A),
      paper: Color(0xFFEEF2FF),
      accent: Color(0xFF312E81),
    ),
    InvoiceFormatInfo(
      id: InvoiceFormatId.letterhead,
      title: 'Corporate letterhead',
      inspiredBy: 'Law-firm / corporate letters',
      description: 'Wide letterhead, narrative body, then a simple bill table.',
      ink: Color(0xFF1E293B),
      paper: Color(0xFFFFFFFF),
      accent: Color(0xFF0F172A),
    ),
    InvoiceFormatInfo(
      id: InvoiceFormatId.exportPacking,
      title: 'Packing + invoice',
      inspiredBy: 'Export packing lists',
      description: 'Left packing specs, right charges. Chassis as cargo ID.',
      ink: Color(0xFF422006),
      paper: Color(0xFFFFFBEB),
      accent: Color(0xFF92400E),
    ),
    InvoiceFormatInfo(
      id: InvoiceFormatId.workshopBay,
      title: 'Workshop bay',
      inspiredBy: 'Garage RO / job cards',
      description: 'Yellow job-card header, bay notes, parts vs fees.',
      ink: Color(0xFF1C1917),
      paper: Color(0xFFFEF08A),
      accent: Color(0xFFCA8A04),
    ),
    InvoiceFormatInfo(
      id: InvoiceFormatId.quoteProposal,
      title: 'Sales proposal',
      inspiredBy: 'Pinterest quotation mockups',
      description: 'QUOTATION badge, 14-day validity, accept/decline line.',
      ink: Color(0xFF064E3B),
      paper: Color(0xFFECFDF5),
      accent: Color(0xFF059669),
    ),
    InvoiceFormatInfo(
      id: InvoiceFormatId.spineBand,
      title: 'Spine band',
      inspiredBy: 'Editorial / magazine invoices',
      description: 'Solid left spine with company name, content on the right.',
      ink: Color(0xFF0A0A0A),
      paper: Color(0xFFF4F4F5),
      accent: Color(0xFF27272A),
    ),
    InvoiceFormatInfo(
      id: InvoiceFormatId.saleCertificate,
      title: 'Sale certificate',
      inspiredBy: 'Title / certificate of sale',
      description: 'Ornamental double frame, vehicle as the subject of sale.',
      ink: Color(0xFF44403C),
      paper: Color(0xFFFAF5EF),
      accent: Color(0xFFA16207),
    ),
    InvoiceFormatInfo(
      id: InvoiceFormatId.tellerStrip,
      title: 'Teller strip',
      inspiredBy: 'Bank teller / till tape',
      description: 'Numbered lines, centered totals, receipt-like A4 strip.',
      ink: Color(0xFF09090B),
      paper: Color(0xFFFFFFFF),
      accent: Color(0xFF71717A),
    ),
  ];

  static InvoiceFormatInfo info(InvoiceFormatId id) =>
      all.firstWhere((e) => e.id == id, orElse: () => all.first);
}
