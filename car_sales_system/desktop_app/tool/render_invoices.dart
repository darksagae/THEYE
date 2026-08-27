// Renders every invoice format to a PDF so they can actually be looked at.
//
// All 20 of them: the four that go through pdf_service's own builders and the
// sixteen added by the format catalog.
//
// This exists because the app itself does not compile — several screens were
// truncated when it was copied out of the original single-dealer codebase this
// product was white-labeled from — and because looking at the document is the
// only honest way to judge whether it is professional.
//
// `pdf_service.dart` and everything it imports are clean, and none of the
// broken files are in its import graph, so this runs today:
//
//   flutter test tool/render_invoices.dart
//
// It writes to build/invoice_samples/.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:car_sales_system/models/customer.dart';
import 'package:car_sales_system/models/invoice.dart';
import 'package:car_sales_system/models/invoice_type.dart';
import 'package:car_sales_system/services/company/company_config.dart';
import 'package:car_sales_system/services/pdf/pdf_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('render every invoice format', () async {
    final out = Directory('build/invoice_samples');
    if (!out.existsSync()) out.createSync(recursive: true);

    // A company that has been through setup. Without this the bank block is
    // empty and the header has no name, which is a different bug from the one
    // being looked at here.
    final p = CompanyConfig.instance.profile;
    p.companyName = 'Kyambogo Motors Ltd';
    p.addressLine = 'Plot 32, Jinja Road, Kampala';
    p.phone1 = '+256 414 660 210';
    p.email = 'sales@kyambogomotors.ug';
    p.bank.payee = 'Kyambogo Motors Ltd';
    p.bank.bankName = 'Stanbic Bank Uganda';
    p.bank.bankAddress = 'Corporate Branch, Kampala';
    p.bank.accountNumberUgx = '9030012345678';
    p.bank.accountNumberUsd = '9030012345679';
    p.bank.swiftCode = 'SBICUGKX';
    p.bank.branchCode = '0201';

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
      // The URA breakdown lives in the notes blob, written as `Key: value`
      // lines — which is how the app itself writes it. An invoice without this
      // is one the customer cannot check the tax arithmetic on.
      notes: '''
Make: Toyota
Model: Harrier
Year: 2018
Engine: 2000
Clearance Msa→Kla: 1450
TT Charges: 40
Phase 1 Rate: 3834.56
Phase 1 Total: 43,138,800
Phase 2 Included: Yes
Duty Free: No
URA Taxes: 18,420,000
Number Plates: 714,300
3rd Party Insurance: 320,000
Agency Fees: 900,000
Registration Process: 20,354,300
Customs Value: 37,578,688
Import Duty: 9,394,672
VAT: 8,455,204
Withholding Tax: 2,818,401
Environmental Levy: 18,789,344
Infrastructure Levy: 563,680
Import Declaration Fee: 375,786
Registration Fee: 1,500,000
Stamp Duty: 18,000
Reg Form: 35,000
''',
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
