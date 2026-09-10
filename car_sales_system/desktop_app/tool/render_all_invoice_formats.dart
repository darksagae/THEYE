// Renders one sample invoice in all 20 catalogue formats, side by side, so
// the visual variation between formats can be reviewed without opening the
// app 20 times. Run with: flutter test tool/render_all_invoice_formats.dart
//
// A developer tool, not shipped code — mirrors tool/seed_demo.dart's
// real-path-provider trick so it reads the same company profile
// (name/logo/contacts) the app itself would use when rendering.
// ignore_for_file: avoid_print, invalid_use_of_visible_for_testing_member

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:car_sales_system/models/customer.dart';
import 'package:car_sales_system/models/invoice.dart';
import 'package:car_sales_system/services/company/company_config.dart';
import 'package:car_sales_system/services/company/invoice_format_catalog.dart';
import 'package:car_sales_system/services/pdf/pdf_service.dart';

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

Invoice _sampleInvoice() {
  final now = DateTime.now();
  return Invoice(
    invoiceNumber: 'SAMPLE-0001',
    customerId: 1,
    customer: Customer(
      id: 1,
      name: 'David Okello',
      email: 'dokello@yahoo.com',
      phone: '0701 337 249',
      address: 'Mukono, Uganda',
      createdAt: now,
      updatedAt: now,
    ),
    invoiceDate: now,
    dueDate: now.add(const Duration(days: 7)),
    vehicleMake: 'Toyota',
    vehicleModel: 'Land Cruiser Prado',
    vehicleYear: 2018,
    chassisNo: 'JTEBU29J8J8123456',
    engineSize: '2800',
    fuelType: 'Diesel',
    transmission: 'Automatic',
    color: 'Pearl White',
    countryOfOrigin: 'JP',
    stockNo: 'ST-2103',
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  PathProviderPlatform.instance = _RealPathProvider();

  test('render one sample invoice in all 20 catalogue formats', () async {
    await CompanyConfig.instance.load();
    final profile = CompanyConfig.instance.profile;
    final originalFormat = profile.invoiceFormat;

    final outDir = Directory('/tmp/invoice_formats');
    await outDir.create(recursive: true);

    final invoice = _sampleInvoice();
    final service = PDFService();

    var i = 0;
    for (final format in InvoiceFormatCatalog.all) {
      i++;
      profile.invoiceFormat = format.id;
      final bytes = await service.generateInvoicePDF(invoice);
      final slug = format.title
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      final num = i.toString().padLeft(2, '0');
      final file = File('${outDir.path}/$num-$slug.pdf');
      await file.writeAsBytes(bytes);
      print('wrote ${file.path} (${bytes.length} bytes) — ${format.title}');
    }

    profile.invoiceFormat = originalFormat;
    print('done: ${InvoiceFormatCatalog.all.length} formats rendered to ${outDir.path}');
  });
}
