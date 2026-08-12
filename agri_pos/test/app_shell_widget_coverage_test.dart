import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:agri_pos/config/pos_config.dart';
import 'package:agri_pos/config/theye_storage.dart';
import 'package:agri_pos/db/pos_database.dart';
import 'package:agri_pos/models/models.dart';
import 'package:agri_pos/screens/audit_screen.dart';
import 'package:agri_pos/screens/books_screen.dart';
import 'package:agri_pos/screens/expenses_screen.dart';
import 'package:agri_pos/screens/home_screen.dart';
import 'package:agri_pos/screens/inventory_screen.dart';
import 'package:agri_pos/screens/loans_screen.dart';
import 'package:agri_pos/screens/login_screen.dart';
import 'package:agri_pos/screens/manager_stats_screen.dart';
import 'package:agri_pos/screens/pos_terminal_screen.dart';
import 'package:agri_pos/screens/sales_ledger_screen.dart';
import 'package:agri_pos/screens/settings_screen.dart';
import 'package:agri_pos/screens/setup_wizard_screen.dart';
import 'package:agri_pos/theme/theme_provider.dart';
import 'package:agri_pos/widgets/glass_ui.dart';

class _TemporaryPathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _TemporaryPathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationSupportPath() async => root;
}

Future<void> _primeGoogleFontCache(Directory root) async {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot == null) {
    throw StateError('FLUTTER_ROOT is required for widget font fixtures');
  }
  final fontRoot = '$flutterRoot/bin/cache/artifacts/material_fonts';
  const variants = <(String, String, String)>[
    (
      'Poppins_regular',
      '2dd6eb23c4972b346197d272c4e2479b89ed240ece4d2b0e0cd89f0c1caa2710',
      'Roboto-Regular.ttf',
    ),
    (
      'Poppins_500',
      'c0ba5609d6562c76ab7db73fa9c9b283d210598cb318a45d4085f540e4753d60',
      'Roboto-Medium.ttf',
    ),
    (
      'Poppins_600',
      'ec23e010878cf0841f910ef94f62294e40c7d77ce99be250dba2911d0a1a61cd',
      'Roboto-Medium.ttf',
    ),
    (
      'Poppins_700',
      'ed709f2ba2be295030614990104cb4c9c62bc2a2445c25ccb19a1500158a5a8b',
      'Roboto-Bold.ttf',
    ),
    (
      'RobotoMono_600',
      '77a88f0807b9af22ca1caa4c3ab778f5c2513c60fde26c1701f80cb473262294',
      'Roboto-Medium.ttf',
    ),
  ];
  for (final (name, hash, source) in variants) {
    await File('$fontRoot/$source').copy('${root.path}/${name}_$hash.ttf');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory temporaryRoot;
  late Database db;
  const printingChannel = MethodChannel('net.nfet.printing');

  setUpAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(printingChannel, (_) async => null);
    SharedPreferences.setMockInitialValues({});
    temporaryRoot = await Directory.systemTemp.createTemp('agri_pos_ui_');
    PathProviderPlatform.instance = _TemporaryPathProvider(temporaryRoot.path);
    await _primeGoogleFontCache(temporaryRoot);
    TheyeStorage.overrideRootForTesting(temporaryRoot);
    PosConfig.instance.profile = PosProfile(
      companyName: 'Green Harvest Agro Supplies',
      addressLine: 'Kampala',
      phone1: '0700000000',
      currency: 'UGX',
      setupComplete: true,
    );
    db = await PosDatabase.instance.db;
    final manager = (await db.query(
      'staff',
      where: 'username = ?',
      whereArgs: ['manager'],
    )).single;
    Session.instance
      ..staffId = manager['id'] as int
      ..username = 'manager'
      ..role = 'manager';
  });

  tearDown(() async {
    Session.instance
      ..username = 'manager'
      ..role = 'manager';
  });

  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(printingChannel, null);
    Session.instance.clear();
    await db.close();
    await temporaryRoot.delete(recursive: true);
  });

  Widget app(Widget child) => ChangeNotifierProvider(
    create: (_) => ThemeProvider(),
    child: MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      home: Scaffold(body: child),
    ),
  );

  Future<void> open(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(1400, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(app(child));
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await tester.pump(const Duration(milliseconds: 250));
  }

  void expectClean(WidgetTester tester, [String? screen]) {
    expect(
      tester.takeException(),
      isNull,
      reason: '${screen ?? 'The screen'} emitted a Flutter/rendering exception',
    );
  }

  Future<void> seedLargeFixture() async {
    final now = DateTime.now();
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (var i = 0; i < 200; i++) {
        batch.insert('products', {
          'name': 'Agro Product ${i.toString().padLeft(3, '0')}',
          'category': i.isEven ? 'Crop protection' : 'Veterinary',
          'unit': i % 3 == 0 ? 'kg' : 'pack',
          'buying_cost': 1000 + i,
          'limit_price': 1200 + i,
          'retail_price': 1500 + i,
          'stock_count': i % 17 == 0 ? 0 : 25 + i,
          'low_stock_threshold': 5,
          'expiry_date': now.add(Duration(days: 30 + i)).toIso8601String(),
          'barcode': '100000000${i.toString().padLeft(3, '0')}',
          'tag': i % 4 == 0 ? 'seasonal' : '',
          'active': 1,
          'created_at': now.subtract(Duration(days: i)).toIso8601String(),
        });
      }
      await batch.commit(noResult: true);
    });

    final products = await db.query('products', orderBy: 'id');
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (var i = 0; i < 200; i++) {
        final productId = products[i]['id'] as int;
        batch.insert('stock_moves', {
          'product_id': productId,
          'flow': 'in',
          'volume': 25 + i,
          'unit_cost': 1000 + i,
          'operator': 'manager',
          'reason': 'large fixture restock $i',
          'at': now.subtract(Duration(minutes: i)).toIso8601String(),
        });
        batch.insert('product_changes', {
          'product_id': productId,
          'at': now.subtract(Duration(minutes: i)).toIso8601String(),
          'operator': 'manager',
          'action': 'create',
          'field': 'item',
          'old_value': '',
          'new_value': 'Agro Product $i',
          'quantity': 25 + i,
          'unit_cost': 1000 + i,
          'status': 'recorded',
          'note': 'fixture',
        });
        batch.insert('expenses', {
          'description': 'Operating expense $i',
          'category': i.isEven ? 'transport' : 'utilities',
          'amount': 500 + i,
          'operator': 'manager',
          'at': now.subtract(Duration(minutes: i)).toIso8601String(),
        });
        batch.insert('audit_log', {
          'at': now.subtract(Duration(minutes: i)).toIso8601String(),
          'operator': i.isEven ? 'manager' : 'cashier',
          'action': 'fixture_action_$i',
          'details': 'Fixture audit detail $i',
        });
      }
      await batch.commit(noResult: true);
    });

    final staffId = await db.insert('staff', {
      'username': 'cashier',
      'password_hash': hashPassword('safe-password'),
      'password_plain': 'safe-password',
      'role': 'staff',
      'active': 1,
      'created_at': now.toIso8601String(),
    });
    for (var i = 0; i < 20; i++) {
      await db.insert('shifts', {
        'staff_id': staffId,
        'username': 'cashier',
        'login_at': now.subtract(Duration(hours: i)).toIso8601String(),
        'logout_at': i == 0
            ? null
            : now.subtract(Duration(hours: i, minutes: -30)).toIso8601String(),
      });
    }

    for (var i = 0; i < 40; i++) {
      final saleId = await db.insert('sales', {
        'receipt_no': 'RCP-UI-${i.toString().padLeft(4, '0')}',
        'at': now.subtract(Duration(minutes: i)).toIso8601String(),
        'operator': i.isEven ? 'manager' : 'cashier',
        'channel': i % 3 == 0 ? 'loan' : (i.isEven ? 'cash' : 'mobile'),
        'total': 3000 + i,
        'cash_received': 1000 + i,
        'change_due': 0,
      });
      await db.insert('sale_items', {
        'sale_id': saleId,
        'product_id': products[i]['id'],
        'name': products[i]['name'],
        'qty': 2,
        'unit_price': 1500 + i,
        'unit_cost': 1000 + i,
        'total': 3000 + (i * 2),
      });
      if (i < 25) {
        final loanId = await db.insert('loans', {
          'sale_id': saleId,
          'customer_name': 'Credit Customer $i',
          'contact': '070000${i.toString().padLeft(4, '0')}',
          'cash_paid': 1000,
          'balance': 2000 + i,
          'pledged_date': now
              .add(Duration(days: i.isEven ? -2 : 14))
              .toIso8601String(),
          'status': i == 24 ? 'cleared' : 'open',
          'at': now.subtract(Duration(minutes: i)).toIso8601String(),
        });
        await db.insert('loan_payments', {
          'loan_id': loanId,
          'amount': 250,
          'operator': 'manager',
          'at': now.subtract(Duration(hours: i)).toIso8601String(),
        });
      }
    }
  }

  group('empty, loading, and error states', () {
    testWidgets('all database screens render useful empty/loading states', (
      tester,
    ) async {
      for (final entry in <(Widget, String)>[
        (const PosTerminalScreen(), 'No active commodities'),
        (const SalesLedgerScreen(), 'No sales on this day'),
        (const ExpensesScreen(), 'No expenses recorded'),
        (const LoansScreen(), 'No loans outstanding'),
        (const AuditScreen(), 'No audit entries'),
      ]) {
        await open(tester, entry.$1);
        await settle(tester);
        expect(find.text(entry.$2), findsOneWidget);
        expectClean(tester);
      }
    });

    testWidgets('loading transitions to a visible error state', (tester) async {
      final result = Completer<void>();
      await open(
        tester,
        FutureBuilder<void>(
          future: result.future,
          builder: (_, snapshot) {
            if (snapshot.hasError) {
              return const GlassEmptyState(
                icon: Icons.warning,
                title: 'Products could not be loaded',
                subtitle: 'Use Reload to try again.',
              );
            }
            return const Center(child: CircularProgressIndicator());
          },
        ),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      result.completeError(StateError('isolated fixture failure'));
      await tester.pump();
      expect(find.text('Products could not be loaded'), findsOneWidget);
      expectClean(tester);
    });
  });

  group('realistic populated data', () {
    setUpAll(seedLargeFixture);

    testWidgets(
      'POS handles 200 items, search, hover details, cart and loan validation',
      (tester) async {
        await open(tester, const PosTerminalScreen());
        await settle(tester);
        expect(find.text('200 commodities'), findsOneWidget);
        expectClean(tester);

        final firstProduct = find.text('Agro Product 001');
        expect(firstProduct, findsOneWidget);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(firstProduct));
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.textContaining('Retail:  UGX'), findsOneWidget);
        expectClean(tester);

        await tester.tap(firstProduct);
        await tester.pump();
        expect(find.text('1 line'), findsOneWidget);
        expectClean(tester);
        await tester.tap(find.text('Loan'));
        await tester.pump();
        expectClean(tester);
        await tester.tap(find.textContaining('Complete sale & show receipt'));
        await tester.pump();
        expect(
          find.text('Customer name is required for a loan sale'),
          findsOneWidget,
        );
        expectClean(tester);

        final search = find.byType(TextField).first;
        await tester.enterText(search, 'Product 199');
        await settle(tester);
        expect(find.text('Agro Product 199'), findsOneWidget);
        expectClean(tester);
      },
    );

    testWidgets(
      'inventory tabs scroll, search, validate forms, and expose actions',
      (tester) async {
        await open(tester, const InventoryScreen());
        await settle(tester);
        await settle(tester);
        expect(find.textContaining('200 catalog items'), findsOneWidget);
        expect(find.byTooltip('Restock'), findsWidgets);

        await tester.enterText(find.byType(TextField).first, 'Product 199');
        await settle(tester);
        await settle(tester);
        expect(find.text('Agro Product 199'), findsOneWidget);
        await tester.enterText(find.byType(TextField).first, '');
        await settle(tester);
        await settle(tester);

        await tester.tap(find.text('Import items'));
        await tester.pump();
        expect(find.text('Import items from a spreadsheet'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pump();

        await tester.tap(find.text('Replenishment Ledger'));
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          tester.widget<TabBarView>(find.byType(TabBarView)).controller!.index,
          1,
        );
        await tester.tap(find.text('Change History'));
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          tester.widget<TabBarView>(find.byType(TabBarView)).controller!.index,
          2,
        );

        await tester.tap(find.text('Add product'));
        await settle(tester);
        expect(find.text('Add commodity'), findsOneWidget);
        await tester.tap(find.text('Save'));
        await tester.pump();
        expect(find.text('Commodity name is required'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pump();

        await tester.tap(find.text('Commodity Catalog'));
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          tester.widget<TabBarView>(find.byType(TabBarView)).controller!.index,
          0,
        );
        expectClean(tester);
      },
    );

    testWidgets('ledger and loan details open from populated rows', (
      tester,
    ) async {
      await open(tester, const SalesLedgerScreen());
      await settle(tester);
      expect(find.textContaining('RCP-UI-'), findsWidgets);
      expect(find.byTooltip('View receipt'), findsWidgets);
      await tester.tap(find.byTooltip('View receipt').first);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 1)),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('Receipt RCP-UI-'), findsOneWidget);
      expect(find.text('Print receipt'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pump();
      expectClean(tester);

      await open(tester, const LoansScreen());
      await settle(tester);
      await tester.tap(find.textContaining('Credit Customer 0').first);
      await settle(tester);
      expect(find.text('Payment history'), findsOneWidget);
      expect(find.textContaining('Outstanding: UGX'), findsWidgets);
      expect(find.text('Record payment'), findsOneWidget);
      await tester.tap(find.text('Record payment'));
      await settle(tester);
      expect(
        find.textContaining('Payment from Credit Customer 0'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField).last, '999999');
      await tester.tap(find.text('Record payment'));
      await tester.pump();
      expect(find.textContaining('Payment cannot exceed'), findsOneWidget);
      expectClean(tester);
    });

    testWidgets('expenses and audit search large lists and refresh safely', (
      tester,
    ) async {
      await open(tester, const ExpensesScreen());
      await settle(tester);
      await tester.enterText(find.byType(TextField).first, 'expense 199');
      await tester.pump();
      expect(find.text('Operating expense 199'), findsOneWidget);
      await tester.tap(find.text('Add expense'));
      await settle(tester);
      expect(find.text('Add expense'), findsNWidgets(2));
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(find.text('Add expense'), findsNWidgets(2));
      await tester.tap(find.text('Cancel'));

      await open(tester, const AuditScreen());
      await settle(tester);
      await tester.enterText(
        find.byType(TextField).first,
        'fixture_action_199',
      );
      await tester.pump();
      expect(find.textContaining('fixture_action_199'), findsWidgets);
      await tester.tap(find.text('Refresh'));
      await settle(tester);
      expectClean(tester);
    });

    testWidgets(
      'manager stats, books, settings and staff paths render and scroll',
      (tester) async {
        await open(
          tester,
          const ManagerStatsScreen(),
          size: const Size(760, 800),
        );
        await settle(tester);
        expect(find.textContaining('Sales today'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Top sellers this week'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Top sellers this week'), findsOneWidget);
        await tester.tap(find.text('Refresh'));
        await settle(tester);
        expectClean(tester);

        await open(tester, const BooksScreen(), size: const Size(760, 800));
        await settle(tester);
        await settle(tester);
        await settle(tester);
        await settle(tester);
        expect(find.text('Profit & Loss'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Trial balance'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Trial balance'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('All time'),
          -300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('All time'));
        await settle(tester);
        expectClean(tester);

        await open(tester, const SettingsScreen(), size: const Size(760, 800));
        await settle(tester);
        expect(find.text('Staff & Shifts'), findsOneWidget);
        await tester.tap(find.text('Staff & Shifts'));
        await settle(tester);
        await settle(tester);
        expect(find.text('cashier'), findsWidgets);
        expect(find.text('Shifts'), findsOneWidget);
        await tester.enterText(find.byType(TextField).first, 'cashier');
        await tester.pump();
        await tester.tap(find.byTooltip('Open activity').last);
        await settle(tester);
        expect(find.text('Activity — cashier'), findsOneWidget);
        expectClean(tester);
      },
    );
  });

  group('shell and authentication navigation', () {
    testWidgets(
      'manager shell reaches every tab and keyboard focus stays safe',
      (tester) async {
        await open(tester, const HomeScreen());
        await settle(tester);
        for (final title in const [
          'Sales Ledger',
          'Manager Stats',
          'Inventory',
          'Loans & Credit',
          'Expenses',
          'Books & Export',
          'Audit Ledger',
          'Settings',
          'POS Terminal',
        ]) {
          await tester.tap(find.text(title).first);
          await settle(tester);
          expect(find.text(title), findsWidgets);
          expectClean(tester, title);
        }

        await tester.tap(find.text('Settings').first);
        await settle(tester);
        await tester.tap(find.text('Change my username & password').last);
        await settle(tester);
        final fields = find.byType(TextField);
        await tester.enterText(fields.last, 'typing-must-not-navigate');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.f8);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.f8);
        await tester.pump();
        expect(find.text('Change my username & password'), findsWidgets);
        expectClean(tester);
      },
    );

    testWidgets('login validates fields, roles, and opens the manager shell', (
      tester,
    ) async {
      Session.instance.clear();
      await open(tester, const LoginScreen(), size: const Size(900, 760));
      await tester.pump(const Duration(seconds: 2));
      await tester.ensureVisible(find.text('Sign In'));
      await tester.tap(find.text('Sign In'));
      await tester.pump();
      expect(find.text('Please enter your username'), findsOneWidget);
      expect(find.text('Please enter your password'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).first, 'manager');
      await tester.enterText(find.byType(TextFormField).last, 'manager');
      await tester.ensureVisible(find.text('Manager'));
      await tester.tap(find.text('Manager'));
      await tester.ensureVisible(find.text('Sign In'));
      await tester.tap(find.text('Sign In'));
      await settle(tester);
      await settle(tester);
      await tester.pump(const Duration(seconds: 2));
      expect(Session.instance.role, 'manager');
      expect(find.byType(HomeScreen), findsOneWidget);
      expectClean(tester);
    });

    testWidgets('setup wizard is scrollable and validates company identity', (
      tester,
    ) async {
      PosConfig.instance.profile = PosProfile();
      await open(tester, const SetupWizardScreen(), size: const Size(760, 650));
      expect(find.text('Welcome to your Agri POS'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await settle(tester);
      expect(find.text('Company identity'), findsWidgets);
      await tester.tap(find.text('Continue'));
      await tester.pump();
      expect(
        find.text('Company name must be at least 4 characters'),
        findsOneWidget,
      );
      expect(find.text('Phone is required'), findsOneWidget);
      expectClean(tester);
    });
  });
}
