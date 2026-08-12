import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:pharma_pos/config/countries.dart';
import 'package:pharma_pos/config/pos_config.dart';
import 'package:pharma_pos/config/theye_storage.dart';
import 'package:pharma_pos/db/pos_database.dart';
import 'package:pharma_pos/models/models.dart';
import 'package:pharma_pos/services/drug_catalog.dart';
import 'package:pharma_pos/services/ledger.dart';

/// These tests write into the Theye folder resolved from HOME, so run them
/// with a throwaway HOME:  HOME=$(mktemp -d) flutter test
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('medicine rules', () {
    Product med({String batch = 'B-1', DateTime? expiry}) => Product(
          name: 'Amoxicillin 500 mg capsule',
          buyingCost: 1000,
          limitPrice: 1200,
          retailPrice: 1500,
          batchNo: batch,
          expiryDate: expiry ?? DateTime.now().add(const Duration(days: 200)),
        );

    test('batch number is required before anything else', () {
      expect(med(batch: '').validate(), 'Batch number is required for medicines');
    });

    test('expiry date is required', () {
      final p = med()..expiryDate = null;
      expect(p.validate(), 'Expiry date is required for medicines');
    });

    test('retail price may not fall under the limit price', () {
      final p = med()..retailPrice = 1100;
      expect(p.validate(), contains('below the limit price'));
    });

    test('a valid medicine passes', () => expect(med().validate(), isNull));

    test('pack prices derive unit prices', () {
      final p = med()
        ..qtyPerPack = 10
        ..packCost = 10000
        ..packSalePrice = 15000;
      p.deriveUnitFromPack();
      expect(p.buyingCost, 1000);
      expect(p.retailPrice, 1500);
    });

    test('wholesale mode validates pack sale vs pack cost', () {
      final p = med()
        ..qtyPerPack = 10
        ..packCost = 10000
        ..packSalePrice = 9000;
      expect(
        p.validate(mode: SellingMode.wholesale),
        contains('Pack sale price'),
      );
    });

    test('cart pack line consumes qty_per_pack units of stock', () {
      final p = med()
        ..qtyPerPack = 12
        ..packSalePrice = 18000
        ..stockCount = 24;
      final line = CartItem(p, 2, basis: SellBasis.pack);
      expect(line.stockUnits, 24);
      expect(line.total, 36000);
    });

    test('expired medicine is flagged', () {
      expect(
          med(expiry: DateTime.now().subtract(const Duration(days: 1))).expired,
          isTrue);
    });
  });

  group('sales ledger', () {
    final manager = Session.instance
      ..staffId = 1
      ..role = 'manager';

    Session staff(int id) => Session.instance
      ..staffId = id
      ..role = 'staff';

    Product ledgered(List<int> ids) => Product(
        name: 'Pethidine',
        buyingCost: 1,
        limitPrice: 1,
        retailPrice: 1,
        salesLedger: ids);

    test('an empty ledger means everybody may sell', () {
      expect(ledgered([]).sellableBy(staff(9)), isTrue);
      expect(ledgered([]).sellableByAll, isTrue);
    });

    test('a listed staff member may sell, an unlisted one may not', () {
      final p = ledgered([2, 3]);
      expect(p.sellableBy(staff(2)), isTrue);
      expect(p.sellableBy(staff(7)), isFalse);
    });

    test('the manager is never locked out', () {
      Session.instance
        ..staffId = 1
        ..role = 'manager';
      expect(ledgered([2, 3]).sellableBy(manager), isTrue);
    });

    test('survives a database row round trip', () {
      final row = ledgered([4, 2]).toRow();
      expect(row['sales_ledger'], '4,2');
      final back = Product.fromRow({
        ...row,
        'id': 1,
        'stock_count': 0,
        'low_stock_threshold': 5,
      });
      expect(back.salesLedger, [4, 2]);
    });
  });

  group('company profile', () {
    test('every questionnaire answer survives a save/load round trip', () {
      final p = PosProfile(
        companyName: 'Mulago Family Pharmacy',
        addressLine: 'Plot 4, Bombo Road',
        country: 'Kenya',
        city: 'Nairobi',
        phone1: '+254 700 000 000',
        phone2: '+254 711 111 111',
        taxNo: 'TX-99',
        email: 'info@mulago.co.ug',
        financialYearGenesis: DateTime(2026, 7, 1),
        booksYearGenesis: DateTime(2026, 9, 15),
        taxEnabled: true,
        tin: '1000123456',
        trn: 'TRN-77',
        taxRegistrationDate: DateTime(2020, 3, 2),
        taxPeriod: TaxPeriod.monthly,
        sellingMode: SellingMode.both,
      )..setTheyePassword('secret');

      final back = PosProfile.fromJson(p.toJson());
      expect(back.city, 'Nairobi');
      expect(back.taxNo, 'TX-99');
      expect(back.financialYearGenesis, DateTime(2026, 7, 1));
      expect(back.booksYearGenesis, DateTime(2026, 9, 15));
      expect(back.taxRegistrationDate, DateTime(2020, 3, 2));
      expect(back.taxPeriod, TaxPeriod.monthly);
      expect(back.sellingMode, SellingMode.both);
      expect(back.checkTheyePassword('secret'), isTrue);
      expect(back.checkTheyePassword('Secret'), isFalse);
    });

    test('tax period defaults to yearly', () {
      expect(PosProfile.fromJson({}).taxPeriod, TaxPeriod.yearly);
      expect(PosProfile.fromJson({}).sellingMode, SellingMode.retail);
    });

    test('the Theye password is never stored in the clear', () {
      final json = (PosProfile()..setTheyePassword('opensesame')).toJson();
      expect(json.toString(), isNot(contains('opensesame')));
    });

    test('a profile with no password rejects every attempt', () {
      expect(PosProfile().checkTheyePassword(''), isFalse);
    });

    test('selecting a country picks the currency by itself', () {
      final config = PosConfig.instance;
      config.applyCountry('Uganda');
      expect(config.profile.currency, 'UGX');
      config.profile.city = 'Kampala';

      config.applyCountry('Rwanda');
      expect(config.profile.currency, 'RWF');
      expect(config.currencySymbol, 'FRw');
      // Kampala is not in Rwanda — the stale city is cleared.
      expect(config.profile.city, '');
    });

    test('country lookup ignores case and spacing', () {
      expect(countryByName('  uganda ')?.currencyCode, 'UGX');
      expect(countryByName('Atlantis'), isNull);
    });
  });

  group('drug catalogue', () {
    late Directory tmp;

    setUp(() async => tmp = await Directory.systemTemp.createTemp('drugs'));
    tearDown(() async {
      await DrugCatalog.clear();
      await tmp.delete(recursive: true);
    });

    Future<String> csv(String body) async {
      final f = File('${tmp.path}/list.csv');
      await f.writeAsString(body);
      return f.path;
    }

    test('imports a file with a header row', () async {
      final result = await DrugCatalog.importCsv(await csv(
          'name,generic_name,form,strength,category\n'
          'Panadol,Paracetamol,Tablet,500 mg,Analgesic\n'
          'Flagyl,Metronidazole,Tablet,400 mg,Antibiotic\n'));
      expect(result.ok, isTrue);
      expect(result.imported, 2);
      expect(await DrugCatalog.count(), 2);
    });

    test('imports a headerless file in template column order', () async {
      final result = await DrugCatalog.importCsv(
          await csv('Panadol,Paracetamol,Tablet,500 mg,Analgesic\n'));
      expect(result.imported, 1);
    });

    test('honours quoted cells containing commas', () async {
      await DrugCatalog.importCsv(await csv(
          'name,generic_name,form,strength,category\n'
          '"Coartem, dispersible",Artemether/Lumefantrine,Tablet,20 mg,Antimalarial\n'));
      final hits = await DrugCatalog.search('Coartem');
      expect(hits.single.name, 'Coartem, dispersible');
      expect(hits.single.genericName, 'Artemether/Lumefantrine');
    });

    test('re-importing the same list adds nothing', () async {
      final path = await csv('name,strength,form\nPanadol,500 mg,Tablet\n');
      await DrugCatalog.importCsv(path);
      final second = await DrugCatalog.importCsv(path);
      expect(second.imported, 0);
      expect(second.skipped, 1);
      expect(await DrugCatalog.count(), 1);
    });

    test('rows with no medicine name are skipped, not imported', () async {
      final result = await DrugCatalog.importCsv(
          await csv('name,generic_name\n,Paracetamol\nPanadol,Paracetamol\n'));
      expect(result.imported, 1);
      expect(result.skipped, 1);
    });

    test('search matches the generic name too', () async {
      await DrugCatalog.importCsv(await csv(
          'name,generic_name,form,strength\nPanadol,Paracetamol,Tablet,500 mg\n'));
      expect((await DrugCatalog.search('paracet')).single.name, 'Panadol');
      expect(await DrugCatalog.search(''), isEmpty);
      expect(await DrugCatalog.search('aspirin'), isEmpty);
    });

    test('the picker label reads like a pharmacist writes it', () async {
      await DrugCatalog.importCsv(await csv(
          'name,generic_name,form,strength\nAmoxil,Amoxicillin,capsule,500 mg\n'));
      expect((await DrugCatalog.search('Amoxil')).single.label,
          'Amoxil 500 mg capsule');
    });

    test('a missing file is reported, not thrown', () async {
      final result = await DrugCatalog.importCsv('${tmp.path}/nope.csv');
      expect(result.ok, isFalse);
      expect(result.error, 'File not found');
    });

    test('a blank template is written for the client to fill in', () async {
      final path = await DrugCatalog.writeTemplate();
      expect(await File(path).readAsString(),
          startsWith('name,generic_name,form,strength,category'));
    });
  });

  group('storage', () {
    test('the data folder is a visible, per-machine Theye folder', () {
      final path = TheyeStorage.defaultRootPath();
      expect(path, endsWith('Theye'));
      if (Platform.isWindows) expect(path, contains(r'\Public\'));
    });

    test('sales are numbered per day', () async {
      final no = await PosDatabase.instance.nextReceiptNo();
      final today = DateTime.now();
      final stamp = '${today.year}'
          '${today.month.toString().padLeft(2, '0')}'
          '${today.day.toString().padLeft(2, '0')}';
      expect(no, 'RCP-$stamp-0001');
    });
  });

  // The invisible backend: prove the books stay balanced and the numbers an
  // owner reads (revenue, VAT, gross profit) fall out of the postings.
  group('books engine (ledger)', () {
    Future<void> clearJournals() async {
      final d = await PosDatabase.instance.db;
      await d.delete('journal_lines');
      await d.delete('journal_entries');
    }

    Future<double> unbalance() async {
      final d = await PosDatabase.instance.db;
      final r = await d.rawQuery(
          'SELECT COALESCE(SUM(debit),0) dr, COALESCE(SUM(credit),0) cr FROM journal_lines');
      return (r.first['dr'] as num).toDouble() - (r.first['cr'] as num).toDouble();
    }

    setUp(() async {
      PosConfig.instance.profile = PosProfile(taxEnabled: true, vatRate: 18);
      await clearJournals();
    });

    test('a cash sale posts a balanced entry and the P&L adds up', () async {
      // 11,800 VAT-inclusive @18% → 10,000 net + 1,800 VAT; goods cost 7,000.
      await Ledger.postSale(
        receiptNo: 'RCP-T1',
        channel: 'cash',
        total: 11800,
        costOfGoods: 7000,
        operator: 'tester',
      );
      expect(await unbalance(), closeTo(0, 0.01));

      final pl = await Ledger.profitAndLoss();
      expect(pl.revenue, closeTo(10000, 0.01));
      expect(pl.vatCollected, closeTo(1800, 0.01));
      expect(pl.costOfSales, closeTo(7000, 0.01));
      expect(pl.grossProfit, closeTo(3000, 0.01));
    });

    test('a loan sale splits cash and debtor yet still balances', () async {
      await Ledger.postSale(
        receiptNo: 'RCP-T2',
        channel: 'loan',
        total: 11800,
        costOfGoods: 5000,
        operator: 'tester',
        cashNow: 1800,
      );
      expect(await unbalance(), closeTo(0, 0.01));

      final tb = await Ledger.trialBalance();
      double bal(String code) => tb.firstWhere((b) => b.code == code).balance;
      expect(bal(Ledger.cash), closeTo(1800, 0.01));
      expect(bal(Ledger.receivable), closeTo(10000, 0.01)); // 11,800 − 1,800
    });

    test('a later loan repayment clears the debtor without unbalancing',
        () async {
      await Ledger.postSale(
        receiptNo: 'RCP-T3',
        channel: 'loan',
        total: 5000,
        costOfGoods: 3000,
        operator: 'tester',
        cashNow: 0,
      );
      await Ledger.postLoanPayment(ref: 'Amina #1', amount: 5000, operator: 'tester');
      expect(await unbalance(), closeTo(0, 0.01));

      final tb = await Ledger.trialBalance();
      expect(tb.firstWhere((b) => b.code == Ledger.receivable).balance,
          closeTo(0, 0.01));
    });

    test('with tax switched off the whole total is revenue', () async {
      PosConfig.instance.profile = PosProfile(taxEnabled: false);
      await Ledger.postSale(
        receiptNo: 'RCP-T4',
        channel: 'cash',
        total: 5000,
        costOfGoods: 2000,
        operator: 'tester',
      );
      final pl = await Ledger.profitAndLoss();
      expect(pl.revenue, closeTo(5000, 0.01));
      expect(pl.vatCollected, closeTo(0, 0.01));
    });

    test('an unbalanced posting is refused, never written', () async {
      await expectLater(
        Ledger.post(
          type: 'bad',
          ref: 'x',
          memo: 'x',
          operator: 'tester',
          lines: [
            {'account': Ledger.cash, 'debit': 100},
            {'account': Ledger.salesRevenue, 'credit': 90},
          ],
        ),
        throwsStateError,
      );
      expect(await unbalance(), closeTo(0, 0.01));
    });
  });
}
