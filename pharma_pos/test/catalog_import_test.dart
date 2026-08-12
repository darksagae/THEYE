import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:pharma_pos/config/theye_storage.dart';
import 'package:pharma_pos/db/pos_database.dart';
import 'package:pharma_pos/services/csv_codec.dart';
import 'package:pharma_pos/services/drug_catalog.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  setUpAll(() async {
    final tmp = await Directory.systemTemp.createTemp('pharma_catalog');
    TheyeStorage.overrideRootForTesting(tmp);
    await PosDatabase.instance.closeForTesting();
  });

  setUp(() async {
    await DrugCatalog.clear();
  });

  test('the full THEYE drug catalogue CSV imports and is searchable', () async {
    final result = await DrugCatalog.importCsv('data/theyedrugcatalog.csv');
    expect(result.ok, isTrue);
    expect(result.imported, greaterThan(3000));

    final total = await DrugCatalog.count();
    expect(total, greaterThan(3000));

    final para = await DrugCatalog.search('paracetamol', limit: 100);
    expect(para.length, greaterThan(3));

    final amox = await DrugCatalog.search('amox', limit: 100);
    expect(amox.length, greaterThan(3));
  });

  test('preview reports duplicates and blank names before writing', () async {
    await DrugCatalog.importLines([
      'name,generic_name,form,strength,category',
      'Panadol,Paracetamol,Tablet,500 mg,Analgesic',
    ]);

    final plan = await DrugCatalog.previewLines([
      'name,generic_name,form,strength,category',
      ',Paracetamol,Tablet,500 mg,Analgesic',
      'Panadol,Paracetamol,Tablet,500 mg,Analgesic',
      'Amoxil,Amoxicillin,Capsule,500 mg,Antibiotics',
      'Amoxil,Amoxicillin,Capsule,500 mg,Antibiotics',
    ]);
    expect(plan.ok, isTrue);
    expect(plan.toAdd, 1);
    expect(plan.skipped, 3);
    expect(
      plan.problems.map((p) => p.reason),
      containsAll([
        'No medicine name',
        'Already in the drug list',
        'Repeated in this file — first row wins',
      ]),
    );
  });

  test('common pharmacy spreadsheet headers are understood', () async {
    final result = await DrugCatalog.importLines([
      'Brand Name,Generic,Dosage Form,Strength,Therapeutic Class',
      'Brufen,Ibuprofen,Tablet,400 mg,Analgesic',
    ]);
    expect(result.imported, 1);
    final hits = await DrugCatalog.search('brufen');
    expect(hits.single.genericName, 'Ibuprofen');
    expect(hits.single.form, 'Tablet');
    expect(hits.single.strength, '400 mg');
    expect(hits.single.category, 'Analgesic');
  });

  test('a quoted cell may contain a comma', () async {
    final result = await DrugCatalog.importLines([
      'name,category',
      '"Seed, hybrid syrup",Seed',
    ]);
    expect(result.imported, 1);
    final hits = await DrugCatalog.search('Seed');
    expect(hits.single.name, 'Seed, hybrid syrup');
  });

  test('drug list template includes sample rows and blank slots', () async {
    final temp = await Directory.systemTemp.createTemp('pharma_drug_tpl');
    final path = '${temp.path}/drugs.csv';
    await DrugCatalog.writeTemplate(destination: path);
    final lines = await File(path).readAsLines();
    final header = CsvCodec.decodeRow(lines.first);
    expect(header, DrugCatalog.template);
    expect(lines.length, greaterThan(20));
    expect(lines[1], contains('Panadol'));
  });

  test('a file with no name column is rejected', () async {
    final plan = await DrugCatalog.previewLines([
      'generic_name,form',
      'Paracetamol,Tablet',
    ]);
    expect(plan.ok, isFalse);
    expect(plan.error, contains('name'));
  });
}
