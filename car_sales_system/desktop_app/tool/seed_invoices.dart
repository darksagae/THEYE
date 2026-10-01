// Invoices, payments, a demand letter and a reminder for the demo yard.
//
// seed_demo.dart alone leaves Invoices, Payments, Demand Letters, Reminders
// and Reports all showing zero -- a yard with stock and customers but no
// paperwork, which is not what any of those screens look like in real use.
// This runs straight after it, against the same real database, and turns six
// of the ten seeded vehicles into six invoices spanning paid, pending and
// overdue, with a payment against two of them and a demand letter + reminder
// against the overdue one.
//
// Run with: flutter test tool/seed_invoices.dart (after tool/seed_demo.dart)
// ignore_for_file: avoid_print, invalid_use_of_visible_for_testing_member

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:car_sales_system/models/customer.dart';
import 'package:car_sales_system/models/demand_letter.dart';
import 'package:car_sales_system/models/invoice.dart';
import 'package:car_sales_system/models/invoice_type.dart';
import 'package:car_sales_system/models/payment.dart';
import 'package:car_sales_system/models/payment_reminder.dart';
import 'package:car_sales_system/services/customer_service.dart';
import 'package:car_sales_system/services/demand_letter/demand_letter_service.dart';
import 'package:car_sales_system/services/invoice_service.dart';
import 'package:car_sales_system/services/payment_service.dart';
import 'package:car_sales_system/services/reminders/payment_reminder_service.dart';
import 'package:car_sales_system/services/vehicle_service.dart';

// Must match seed_demo.dart's own copy exactly -- see that file for why.
const _applicationId = 'uk.sevenvoid.car_sales_system';

class _RealPathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  @override
  Future<String?> getApplicationSupportPath() async {
    final env = Platform.environment;
    final data = env['XDG_DATA_HOME']?.trim();
    final base = (data == null || data.isEmpty)
        ? '${env['HOME'] ?? Directory.current.path}/.local/share'
        : data;
    final dir = Directory('$base/$_applicationId');
    await dir.create(recursive: true);
    return dir.path;
  }

  @override
  Future<String?> getApplicationDocumentsPath() => getApplicationSupportPath();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  PathProviderPlatform.instance = _RealPathProvider();

  test('seed invoices, payments, a demand letter and a reminder', () async {
    final customers = await CustomerService().getAllCustomers();
    final vehicles = await VehicleService().getAllVehicles();
    if (customers.length < 6 || vehicles.length < 6) {
      throw StateError(
        'run tool/seed_demo.dart first -- found ${customers.length} '
        'customers and ${vehicles.length} vehicles, need at least 6 of each',
      );
    }

    final invoiceService = InvoiceService();
    final now = DateTime.now();

    // (customer index, vehicle index, days since issue, status, paid fraction)
    final plan = <(int, int, int, InvoiceStatus, double)>[
      (0, 0, 40, InvoiceStatus.paid, 1.0),
      (1, 1, 25, InvoiceStatus.paid, 1.0),
      (2, 2, 18, InvoiceStatus.pending, 0.5),
      (3, 3, 10, InvoiceStatus.sent, 0.0),
      (4, 5, 33, InvoiceStatus.overdue, 0.3),
      (5, 6, 5, InvoiceStatus.draft, 0.0),
    ];

    final createdIds = <int>[];
    Customer? overdueCustomer;
    Invoice? overdueInvoice;

    for (final (ci, vi, daysAgo, status, paidFraction) in plan) {
      final customer = customers[ci];
      final vehicle = vehicles[vi];
      final invoiceDate = now.subtract(Duration(days: daysAgo));
      final dueDate = invoiceDate.add(const Duration(days: 14));

      // The same shape of URA breakdown a real Kyanja Motors invoice carries
      // (see tool/render_invoices.dart): a first installment in USD converted
      // at the day's rate, and a second installment of the URA taxes plus the
      // fixed local fees.
      const exchangeRate = 3834.56;
      const clearanceFeeUSD = 1450.0;
      final carPriceUSD = vehicle.priceUSD;
      final firstInstallmentUGX = (carPriceUSD + clearanceFeeUSD) * exchangeRate;
      final taxesURA = (carPriceUSD * exchangeRate * 0.45).roundToDouble();
      const numberPlatesFee = 714300.0;
      const thirdPartyInsurance = 320000.0;
      const agencyFees = 900000.0;
      final secondInstallmentUGX =
          taxesURA + numberPlatesFee + thirdPartyInsurance + agencyFees;
      final totalAmount = firstInstallmentUGX + secondInstallmentUGX;
      final paidAmount = (totalAmount * paidFraction).roundToDouble();

      // getAllInvoices() runs every invoice through calculateTotals(), which
      // derives subtotal/total/balance from these items rather than from the
      // top-level total fields below -- an invoice saved without items (as an
      // earlier version of this seeder did) comes back with everything
      // recalculated to zero the moment any screen lists it. This mirrors
      // exactly what invoice_form_screen.dart itself builds for a real sale
      // (see _buildInvoiceItems there), so the two totals agree.
      final items = [
        InvoiceItem(
          productName: 'Clearance Mombasa → Kampala',
          description: 'Clearance Mombasa to Kampala',
          price: firstInstallmentUGX,
          quantity: 1,
        ),
        InvoiceItem(
          productName: 'Taxes payable to URA',
          description:
              'Import Duty, VAT, WHT, Environmental & Infrastructure Levy, IDF, Stamp, Reg Form',
          price: taxesURA,
          quantity: 1,
        ),
        InvoiceItem(
          productName: 'Number Plates',
          description: 'Registration plates fee',
          price: numberPlatesFee,
          quantity: 1,
        ),
        InvoiceItem(
          productName: '3rd Party Insurance',
          description: 'Mandatory third-party insurance',
          price: thirdPartyInsurance,
          quantity: 1,
        ),
        InvoiceItem(
          productName: 'Agent Fees (Registration)',
          description: 'Registration agent fees',
          price: agencyFees,
          quantity: 1,
        ),
      ];

      final invoiceNumber = await invoiceService.generateInvoiceNumber();
      var invoice = Invoice(
        invoiceNumber: invoiceNumber,
        invoiceType: InvoiceType.carSale,
        customerId: customer.id!,
        customer: customer,
        vehicleId: vehicle.id,
        vehicle: vehicle,
        invoiceDate: invoiceDate,
        dueDate: dueDate,
        status: status,
        items: items,
        stockNo: vehicle.stockNo,
        vehicleMake: vehicle.make,
        vehicleModel: vehicle.model,
        vehicleYear: vehicle.year,
        chassisNo: vehicle.chassisNo,
        engineSize: vehicle.engineSize,
        fuelType: vehicle.fuelType,
        transmission: vehicle.transmission,
        color: vehicle.color,
        countryOfOrigin: 'JP',
        carPriceUSD: carPriceUSD,
        clearanceFeeUSD: clearanceFeeUSD,
        exchangeRate: exchangeRate,
        firstInstallmentUGX: firstInstallmentUGX,
        taxesURA: taxesURA,
        numberPlatesFee: numberPlatesFee,
        thirdPartyInsurance: thirdPartyInsurance,
        agencyFees: agencyFees,
        secondInstallmentUGX: secondInstallmentUGX,
        subtotal: totalAmount,
        totalAmount: totalAmount,
        // Left at zero even where a payment is coming: createPayment() below
        // adds its own amount onto whatever paidAmount the invoice already
        // has, so setting it here too would double-count the payment.
        paidAmount: 0.0,
        balanceAmount: totalAmount,
        terms: 'Payment in two installments. Vehicle released on full payment.',
        notes: '''
Make: ${vehicle.make}
Model: ${vehicle.model}
Year: ${vehicle.year}
Phase 1 Rate: $exchangeRate
Phase 1 Total: ${firstInstallmentUGX.round()}
URA Taxes: ${taxesURA.round()}
Number Plates: ${numberPlatesFee.round()}
3rd Party Insurance: ${thirdPartyInsurance.round()}
Agency Fees: ${agencyFees.round()}
''',
      );

      final id = await invoiceService.createInvoice(invoice);
      createdIds.add(id);
      invoice = invoice.copyWith(id: id);

      if (paidFraction > 0) {
        await PaymentService().createPayment(
          Payment(
            invoiceId: id,
            amount: paidAmount,
            method: PaymentMethod.bank_transfer,
            status: PaymentStatus.completed,
            paymentDate: invoiceDate.add(const Duration(days: 2)),
            reference: 'Bank transfer, first installment',
          ),
        );
      }

      if (status == InvoiceStatus.overdue) {
        overdueCustomer = customer;
        overdueInvoice = invoice.copyWith(
          paidAmount: paidAmount,
          balanceAmount: totalAmount - paidAmount,
        );
      }
    }

    // A demand letter and a reminder against the one overdue invoice, so
    // those two screens are not empty either.
    if (overdueInvoice != null && overdueCustomer != null) {
      final daysOverdue = now.difference(overdueInvoice.dueDate).inDays;
      await DemandLetterService().createDemandLetter(
        DemandLetter(
          invoiceId: overdueInvoice.id!,
          customerId: overdueCustomer.id!,
          letterNumber: 'DL-${now.year}-0001',
          issueDate: now,
          dueDate: now.add(const Duration(days: 7)),
          amount: overdueInvoice.balanceAmount,
          interestRate: 2.0,
          daysOverdue: daysOverdue,
          status: DemandLetterStatus.sent,
          subject: 'Overdue balance on ${overdueInvoice.invoiceNumber}',
          content:
              'Dear ${overdueCustomer.name},\n\n'
              'Our records show a balance of UGX '
              '${overdueInvoice.balanceAmount.round()} on invoice '
              '${overdueInvoice.invoiceNumber}, now $daysOverdue days '
              'overdue. Please settle this balance within 7 days.\n\n'
              'Kyanja Motors',
        ),
      );

      await PaymentReminderService().createReminder(
        PaymentReminder(
          invoiceId: overdueInvoice.id!,
          customerId: overdueCustomer.id!,
          reminderNumber: 'REM-${now.year}-0001',
          type: ReminderType.whatsapp,
          status: ReminderStatus.scheduled,
          scheduledDate: now.add(const Duration(days: 1)),
          subject: 'Balance due on ${overdueInvoice.invoiceNumber}',
          message:
              'Hi ${overdueCustomer.name}, a friendly reminder that '
              '${overdueInvoice.invoiceNumber} has a balance of UGX '
              '${overdueInvoice.balanceAmount.round()} still outstanding.',
          daysAfterDue: daysOverdue,
        ),
      );
    }

    print(
      'seeded ${createdIds.length} invoices '
      '(${createdIds.join(', ')}), 1 demand letter, 1 reminder',
    );
  });
}
