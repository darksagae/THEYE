// Renders the actual PDF for a real, already-saved invoice (not a synthetic
// sample) so it can be screenshotted for the magazine. Run with:
//   flutter test tool/export_real_invoice.dart
// Writes to build/invoice_samples/real/.
// ignore_for_file: avoid_print, invalid_use_of_visible_for_testing_member

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:car_sales_system/services/company/company_config.dart';
import 'package:car_sales_system/services/invoice_service.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  PathProviderPlatform.instance = _RealPathProvider();

  test('export a real saved invoice to PDF', () async {
    await CompanyConfig.instance.load();

    final invoices = await InvoiceService().getAllInvoices();
    print('Found ${invoices.length} saved invoices:');
    for (final inv in invoices) {
      print('  ${inv.invoiceNumber} -- ${inv.customer?.name} -- ${inv.totalAmount}');
    }

    final out = Directory('build/invoice_samples/real');
    if (!out.existsSync()) out.createSync(recursive: true);

    for (final inv in invoices) {
      final bytes = await PDFService().generateInvoicePDF(inv);
      final safeName = (inv.customer?.name ?? 'unknown').replaceAll(' ', '_');
      final file = File('${out.path}/${inv.invoiceNumber}_$safeName.pdf');
      await file.writeAsBytes(bytes);
      print('${inv.invoiceNumber.padRight(20)} ${bytes.length} bytes -> ${file.path}');
    }
  });
}
