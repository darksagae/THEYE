import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:pdf/pdf.dart';
import 'package:theye_ui/theme.dart';

import '../models/customer.dart';
import '../models/invoice.dart';
import '../services/company/company_config.dart';
import '../services/company/invoice_format_catalog.dart';
import '../services/pdf/pdf_service.dart';

class InvoiceFormatsScreen extends StatefulWidget {
  const InvoiceFormatsScreen({super.key});

  @override
  State<InvoiceFormatsScreen> createState() => _InvoiceFormatsScreenState();
}

class _InvoiceFormatsScreenState extends State<InvoiceFormatsScreen> {
  InvoiceFormatId _selected = CompanyConfig.instance.profile.invoiceFormat;
  bool _previewing = false;

  Future<void> _save(InvoiceFormatId id) async {
    CompanyConfig.instance.profile.invoiceFormat = id;
    await CompanyConfig.instance.save();
    setState(() => _selected = id);
    if (!mounted) return;
    final info = InvoiceFormatCatalog.info(id);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Company invoice set to ${info.title}')),
    );
  }

  Future<void> _preview(InvoiceFormatId id) async {
    if (_previewing) return;
    setState(() => _previewing = true);
    final previous = CompanyConfig.instance.profile.invoiceFormat;
    try {
      CompanyConfig.instance.profile.invoiceFormat = id;
      final bytes = await PDFService().generateInvoicePDF(_sampleInvoice());
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          insetPadding: const EdgeInsets.all(24),
          child: SizedBox(
            width: 920,
            height: MediaQuery.of(ctx).size.height * 0.88,
            child: Column(
              children: [
                ListTile(
                  title: Text(InvoiceFormatCatalog.info(id).title),
                  subtitle: const Text('Preview only — tap a card to make it the company format'),
                  trailing: TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Close'),
                  ),
                ),
                Expanded(
                  child: PdfPreview(
                    build: (_) async => bytes,
                    pdfFileName: 'preview_${id.name}.pdf',
                    canChangePageFormat: false,
                    canChangeOrientation: false,
                    allowPrinting: true,
                    allowSharing: true,
                    initialPageFormat: PdfPageFormat.a4,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Preview failed: $e')),
        );
      }
    } finally {
      CompanyConfig.instance.profile.invoiceFormat = previous;
      if (mounted) setState(() => _previewing = false);
    }
  }

  Invoice _sampleInvoice() {
    final now = DateTime.now();
    return Invoice(
      invoiceNumber: 'PREVIEW-0001',
      customerId: 1,
      customer: Customer(
        id: 1,
        name: 'Sample Buyer Ltd',
        email: 'buyer@example.com',
        phone: '0700000000',
        address: 'Kampala',
        createdAt: now,
        updatedAt: now,
      ),
      invoiceDate: now,
      dueDate: now.add(const Duration(days: 7)),
      vehicleMake: 'Toyota',
      vehicleModel: 'Land Cruiser',
      vehicleYear: 2018,
      chassisNo: 'JTEBU29J8J8123456',
      engineSize: '4500',
      fuelType: 'Petrol',
      transmission: 'Automatic',
      color: 'White',
      countryOfOrigin: 'JP',
      stockNo: 'STK-21',
      items: [
        InvoiceItem(productName: 'C&F Mombasa', price: 85000000, quantity: 1),
        InvoiceItem(productName: 'Clearance', price: 3800000, quantity: 1),
        InvoiceItem(productName: 'URA taxes', price: 18200000, quantity: 1),
        InvoiceItem(productName: 'Number plates', price: 714300, quantity: 1),
      ],
      subtotal: 107714300,
      totalAmount: 107714300,
      balanceAmount: 107714300,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: GlassLiquidTheme.currentBackground,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Invoice formats'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Text(
              'Tap a card to select it (SELECTED). Then open any invoice and tap '
              'Generate PDF — that invoice will be rebuilt in this layout and shown on screen. '
              'Preview here uses sample data only.',
              style: GlassLiquidTheme.bodyMedium,
            ),
          ),
          if (_previewing) const LinearProgressIndicator(),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 280,
                childAspectRatio: 0.78,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
              ),
              itemCount: InvoiceFormatCatalog.all.length,
              itemBuilder: (_, i) {
                final info = InvoiceFormatCatalog.all[i];
                final on = info.id == _selected;
                return InkWell(
                  onTap: () => _save(info.id),
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF171717),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: on ? Colors.white : Colors.white24,
                        width: on ? 2 : 1,
                      ),
                    ),
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Container(
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: info.paper,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(height: 10, width: 70, color: info.accent),
                                const SizedBox(height: 8),
                                Container(height: 4, width: double.infinity, color: info.ink.withValues(alpha: 0.25)),
                                const SizedBox(height: 4),
                                Container(height: 4, width: 120, color: info.ink.withValues(alpha: 0.18)),
                                const Spacer(),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: Container(height: 8, width: 64, color: info.accent),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(info.title,
                            style: TextStyle(
                                color: GlassLiquidTheme.textPrimary, fontWeight: FontWeight.w700, fontSize: 14)),
                        Text(info.inspiredBy,
                            style: TextStyle(color: GlassLiquidTheme.textTertiary, fontSize: 10)),
                        const SizedBox(height: 4),
                        Text(info.description,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: GlassLiquidTheme.textSecondary, fontSize: 11)),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            if (on)
                              Text('SELECTED',
                                  style: TextStyle(
                                      color: GlassLiquidTheme.textPrimary, fontSize: 10, fontWeight: FontWeight.bold)),
                            const Spacer(),
                            TextButton(
                              onPressed: _previewing ? null : () => _preview(info.id),
                              child: const Text('Preview'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
