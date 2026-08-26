// Renders every invoice format to a PDF so they can actually be looked at.
//
// This exists because the app itself does not compile — several screens were
// truncated when it was copied out of the NSB repository — and because looking
// at the document is the only honest way to judge whether it is professional.
//
// `pdf_service.dart` and everything it imports are clean, and none of the
// broken files are in its import graph, so this runs today:
//
//   flutter test tool/render_invoices.dart
//
// It writes to build/invoice_samples/.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nsb_motors_ug/models/customer.dart';
import 'package:nsb_motors_ug/models/invoice.dart';
import 'package:nsb_motors_ug/models/invoice_type.dart';
import 'package:nsb_motors_ug/services/company/company_config.dart';
import 'package:nsb_motors_ug/services/pdf/pdf_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('render every invoice format', () async {
    final out = Directory('build/invoice_samples');
    if (!out.existsSync()) out.createSync(recursive: true);

    final customer = Customer(
      id: 1,
      name: 'Ssekandi Robert',
      email: 'r.ssekandi@example.ug',
      phone: '+256 772 445 189',
      address: 'Plot 14, Ntinda Road',
      city: 'Kampala',
      company: 'Ntinda Hardware Ltd',
    );

    // A real-shaped car sale: a Japanese import, both installments, and the
    // URA taxes that are the whole reason this product exists.
    final invoice = Invoice(
      id: 1,
      invoiceNumber: 'INV-2026-0417',
      invoiceType: InvoiceType.invoice,
      customerId: 1,
      customer: customer,
      invoiceDate: DateTime(2026, 8, 26),
      dueDate: DateTime(2026, 9, 9),
      stockNo: 'STK-2291',
      vehicleMake: 'Toyota',
      vehicleModel: 'Harrier',
      vehicleYear: 2018,
      chassisNo: 'ZSU60-0123456',
      engineSize: '2000cc',
      fuelType: 'Petrol',
      transmission: 'Automatic',
      color: 'Pearl White',
      countryOfOrigin: 'JP',
      carPriceUSD: 9800,
      clearanceFeeUSD: 1450,
      exchangeRate: 3834.56,
      firstInstallmentUGX: 43138800,
      taxesURA: 18420000,
      numberPlatesFee: 714300,
      thirdPartyInsurance: 320000,
      agencyFees: 900000,
      secondInstallmentUGX: 20354300,
      totalAmount: 63493100,
      terms: 'Payment in two installments. Vehicle released on full payment.',
    );

    for (final format in InvoiceFormatId.values) {
      CompanyConfig.instance.profile.invoiceFormat = format;
      final bytes = await PDFService().generateInvoicePDF(invoice);
      final file = File('${out.path}/${format.name}.pdf');
      await file.writeAsBytes(bytes);
      // ignore: avoid_print
      print('${format.name.padRight(8)} ${bytes.length} bytes -> ${file.path}');
    }
  });
}
