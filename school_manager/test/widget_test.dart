import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:school_manager/db/school_manager_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

void main() {
  late Directory tmp;
  final db = SchoolDatabase.instance;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    databaseFactory = databaseFactoryFfi;
    tmp = Directory.systemTemp.createTempSync('school_');
    SchoolDatabase.debugDatabasePath = '${tmp.path}/test.db';
    Ledger.configure(database: () => db.db, vatRate: () => 0);
  });

  tearDown(() async {
    await db.close();
    SchoolDatabase.debugDatabasePath = null;
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  group('students', () {
    test('needs a name and an admission number', () async {
      await expectLater(
        db.addStudent(admissionNo: 'A1', name: '  '),
        throwsArgumentError,
      );
      await expectLater(
        db.addStudent(admissionNo: '  ', name: 'Ada'),
        throwsArgumentError,
      );
    });

    test('admission numbers are unique', () async {
      await db.addStudent(admissionNo: 'A1', name: 'Ada');
      await expectLater(
        db.addStudent(admissionNo: 'A1', name: 'Someone else'),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('search matches name or admission number', () async {
      await db.addStudent(admissionNo: 'A1', name: 'Ada Byron');
      await db.addStudent(admissionNo: 'B2', name: 'Grace Hopper');
      expect(await db.students(query: 'ada'), hasLength(1));
      expect(await db.students(query: 'B2'), hasLength(1));
      expect(await db.students(query: ''), hasLength(2));
    });
  });

  group('fees', () {
    late int studentId;

    setUp(() async {
      final classId = await db.addClass('P5');
      studentId = await db.addStudent(
        admissionNo: 'A1',
        name: 'Ada Byron',
        classId: classId,
      );
      final d = await db.db;
      await d.insert('fee_items', {
        'class_id': classId,
        'name': 'Tuition',
        'amount': 400000.0,
        'term': 'T1',
      });
      await d.insert('fee_items', {
        'class_id': classId,
        'name': 'Meals',
        'amount': 100000.0,
        'term': 'T1',
      });
    });

    test('what is charged comes from the class, not the student', () async {
      // Changing a class fee must move every student in it at once, which is
      // the whole reason fees are not a number typed per student.
      expect(await db.feesDueFor(studentId), 500000.0);
    });

    test('balance is charged minus paid', () async {
      expect(await db.balanceFor(studentId), 500000.0);
      await db.takeFeePayment(
        studentId: studentId,
        amount: 200000,
        method: 'cash',
        operator: 'manager',
      );
      expect(await db.feesPaidBy(studentId), 200000.0);
      expect(await db.balanceFor(studentId), 300000.0);
    });

    test('refuses a zero or negative payment', () async {
      await expectLater(
        db.takeFeePayment(
          studentId: studentId,
          amount: 0,
          method: 'cash',
          operator: 'manager',
        ),
        throwsArgumentError,
      );
    });

    test('taking a payment posts a balanced journal', () async {
      await db.takeFeePayment(
        studentId: studentId,
        amount: 150000,
        method: 'mobile',
        operator: 'manager',
      );

      final balances = await Ledger.trialBalance();
      final net = balances.fold<double>(0, (s, b) => s + b.debit - b.credit);
      expect(net.abs(), lessThan(0.01), reason: 'books must balance');

      // Mobile money, not cash — the receiving account follows the method.
      final mobile = balances.firstWhere((b) => b.code == Ledger.mobileMoney);
      expect(mobile.debit, 150000.0);
    });

    test('receipt numbers are sequential within a day', () async {
      final first = await db.takeFeePayment(
        studentId: studentId,
        amount: 1000,
        method: 'cash',
        operator: 'manager',
      );
      final second = await db.takeFeePayment(
        studentId: studentId,
        amount: 1000,
        method: 'cash',
        operator: 'manager',
      );
      expect(first, endsWith('-0001'));
      expect(second, endsWith('-0002'));
      expect(first.substring(0, 12), second.substring(0, 12));
    });

    test('a payment is written to the audit trail', () async {
      await db.takeFeePayment(
        studentId: studentId,
        amount: 1000,
        method: 'cash',
        operator: 'bursar',
      );
      final d = await db.db;
      final rows = await d.query(
        'audit_log',
        where: 'action = ?',
        whereArgs: ['fee-payment'],
      );
      expect(rows, hasLength(1));
      expect(rows.first['operator'], 'bursar');
    });
  });

  group('attendance', () {
    test('marking twice on one day corrects, it does not duplicate', () async {
      final id = await db.addStudent(admissionNo: 'A1', name: 'Ada');
      final day = DateTime(2026, 8, 18);

      await db.markAttendance(
        studentId: id,
        date: day,
        status: 'absent',
        operator: 'teacher',
      );
      await db.markAttendance(
        studentId: id,
        date: day,
        status: 'present',
        operator: 'teacher',
      );

      final rows = await db.attendanceOn(day);
      expect(rows, hasLength(1));
      expect(rows.first['status'], 'present');
    });

    test('an unmarked student still appears, with no status', () async {
      await db.addStudent(admissionNo: 'A1', name: 'Ada');
      final rows = await db.attendanceOn(DateTime(2026, 8, 18));
      expect(rows, hasLength(1));
      expect(rows.first['status'], isNull);
    });

    test('the register is per day', () async {
      final id = await db.addStudent(admissionNo: 'A1', name: 'Ada');
      await db.markAttendance(
        studentId: id,
        date: DateTime(2026, 8, 18),
        status: 'present',
        operator: 't',
      );
      final other = await db.attendanceOn(DateTime(2026, 8, 19));
      expect(other.first['status'], isNull);
    });
  });

  group('core schema comes through', () {
    test('the first manager can sign in', () async {
      final d = await db.db;
      final rows = await d.query(
        'staff',
        where: 'username = ? AND password_hash = ?',
        whereArgs: [
          'manager',
          PosCoreSchema.hashPassword(SchoolDatabase.productSalt, 'manager'),
        ],
      );
      expect(rows, hasLength(1));
    });

    test('the salt is this product, not another', () async {
      expect(
        PosCoreSchema.hashPassword(SchoolDatabase.productSalt, 'manager'),
        isNot(PosCoreSchema.hashPassword('property_manager', 'manager')),
      );
    });
  });
}
