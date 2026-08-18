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

  group('gradebook', () {
    Future<(int classId, int studentA, int studentB, int maths, int english)>
        seed() async {
      final classId = await db.addClass('P7');
      final a = await db.addStudent(
        admissionNo: 'A1',
        name: 'Ada',
        classId: classId,
      );
      final b = await db.addStudent(
        admissionNo: 'A2',
        name: 'Ben',
        classId: classId,
      );
      final maths = await db.addSubject('Mathematics');
      final english = await db.addSubject('English');
      return (classId, a, b, maths, english);
    }

    test('a mark must be a plausible score', () async {
      final (_, a, _, maths, _) = await seed();
      await expectLater(
        db.saveMark(studentId: a, subjectId: maths, term: '2026 T1', score: 101),
        throwsArgumentError,
      );
      await expectLater(
        db.saveMark(studentId: a, subjectId: maths, term: '2026 T1', score: -1),
        throwsArgumentError,
      );
      await expectLater(
        db.saveMark(studentId: a, subjectId: maths, term: '  ', score: 50),
        throwsArgumentError,
      );
    });

    test('correcting a mark replaces it rather than adding a second', () async {
      // A teacher who mistypes 8 for 80 will retype it. Two rows would make the
      // average meaningless and the mistake invisible.
      final (classId, a, _, maths, _) = await seed();
      await db.saveMark(
          studentId: a, subjectId: maths, term: '2026 T1', score: 8);
      await db.saveMark(
          studentId: a, subjectId: maths, term: '2026 T1', score: 80);

      final marks = await db.marksFor(classId, '2026 T1');
      expect(marks, hasLength(1));
      expect(marks.first['score'], 80);
    });

    test('a report card averages and ranks within the class', () async {
      final (_, a, b, maths, english) = await seed();
      await db.saveMark(
          studentId: a, subjectId: maths, term: '2026 T1', score: 90);
      await db.saveMark(
          studentId: a, subjectId: english, term: '2026 T1', score: 70);
      await db.saveMark(
          studentId: b, subjectId: maths, term: '2026 T1', score: 50);

      final card = (await db.reportCardFor(a, '2026 T1'))!;
      expect(card.studentName, 'Ada');
      expect(card.lines, hasLength(2));
      expect(card.average, 80);
      expect(card.grade, 'A');
      expect(card.position, 1);
      expect(card.outOf, 2);
      expect(card.positionText, '1 of 2');
    });

    test('two students on the same average share a position', () async {
      // Standard competition ranking. Ranking by row order instead would hand
      // one of two identical students a worse position than the other, which
      // is not something a head teacher can explain to a parent.
      final (_, a, b, maths, _) = await seed();
      await db.saveMark(
          studentId: a, subjectId: maths, term: '2026 T1', score: 75);
      await db.saveMark(
          studentId: b, subjectId: maths, term: '2026 T1', score: 75);

      expect((await db.reportCardFor(a, '2026 T1'))!.position, 1);
      expect((await db.reportCardFor(b, '2026 T1'))!.position, 1);
    });

    test('an unmarked subject is absent, never a zero', () async {
      // The distinction the whole screen turns on: "not marked yet" and
      // "scored nothing" are different facts, and averaging the first as zero
      // would put a fabricated failure on a child's report card.
      final (_, a, _, maths, _) = await seed();
      await db.saveMark(
          studentId: a, subjectId: maths, term: '2026 T1', score: 90);

      final card = (await db.reportCardFor(a, '2026 T1'))!;
      expect(card.lines, hasLength(1));
      expect(card.average, 90);
    });

    test('a student with no marks has no card at all', () async {
      final (_, a, _, _, _) = await seed();
      expect(await db.reportCardFor(a, '2026 T1'), isNull);
    });

    test('marks are scoped to their term', () async {
      final (classId, a, _, maths, _) = await seed();
      await db.saveMark(
          studentId: a, subjectId: maths, term: '2026 T1', score: 90);
      await db.saveMark(
          studentId: a, subjectId: maths, term: '2026 T2', score: 40);

      expect(await db.marksFor(classId, '2026 T1'), hasLength(1));
      expect((await db.reportCardFor(a, '2026 T2'))!.average, 40);
      expect(await db.markTerms(), ['2026 T2', '2026 T1']);
    });

    test('grade bands are one definition, not one per screen', () {
      expect(ReportCard.gradeFor(80), 'A');
      expect(ReportCard.gradeFor(79.9), 'B');
      expect(ReportCard.gradeFor(49.9), 'F');
    });
  });

  group('timetable', () {
    test('assigning an occupied slot replaces it', () async {
      final classId = await db.addClass('P7');
      final maths = await db.addSubject('Mathematics');
      final english = await db.addSubject('English');

      await db.setTimetableSlot(
          classId: classId, day: 1, period: 1, subjectId: maths);
      await db.setTimetableSlot(
          classId: classId, day: 1, period: 1, subjectId: english);

      final slots = await db.timetableFor(classId);
      expect(slots, hasLength(1));
      expect(slots.first['subject_name'], 'English');
    });

    test('catches a teacher booked into two classes at once', () async {
      // The one thing a paper timetable cannot do for itself: each class's
      // page is correct on its own, and the clash only surfaces on the morning
      // it happens.
      final p7 = await db.addClass('P7');
      final p6 = await db.addClass('P6');
      final maths = await db.addSubject('Mathematics');

      await db.setTimetableSlot(
        classId: p7,
        day: 2,
        period: 3,
        subjectId: maths,
        teacher: 'Mr Okello',
      );

      expect(
        await db.teacherClash(
          teacher: 'Mr Okello',
          day: 2,
          period: 3,
          exceptClassId: p6,
        ),
        'P7',
      );
      expect(
        await db.teacherClash(
          teacher: 'Mr Okello',
          day: 2,
          period: 4,
          exceptClassId: p6,
        ),
        isNull,
      );
    });

    test('a class does not clash with itself', () async {
      // Editing a slot re-checks it. If the class it is already in counted as a
      // clash, no slot could ever be edited twice.
      final p7 = await db.addClass('P7');
      final maths = await db.addSubject('Mathematics');
      await db.setTimetableSlot(
        classId: p7,
        day: 2,
        period: 3,
        subjectId: maths,
        teacher: 'Mr Okello',
      );

      expect(
        await db.teacherClash(
          teacher: 'Mr Okello',
          day: 2,
          period: 3,
          exceptClassId: p7,
        ),
        isNull,
      );
    });

    test('an unnamed teacher never clashes', () async {
      // Otherwise every unstaffed period on the whole timetable would collide
      // with every other one.
      final p7 = await db.addClass('P7');
      final p6 = await db.addClass('P6');
      final maths = await db.addSubject('Mathematics');
      await db.setTimetableSlot(
          classId: p7, day: 1, period: 1, subjectId: maths);

      expect(
        await db.teacherClash(
            teacher: '  ', day: 1, period: 1, exceptClassId: p6),
        isNull,
      );
    });

    test('clearing a slot empties it', () async {
      final classId = await db.addClass('P7');
      final maths = await db.addSubject('Mathematics');
      await db.setTimetableSlot(
          classId: classId, day: 1, period: 1, subjectId: maths);
      await db.clearTimetableSlot(classId: classId, day: 1, period: 1);
      expect(await db.timetableFor(classId), isEmpty);
    });
  });


  group('schema migration', () {
    test('a v1 school upgrades without losing its term', () async {
      // By the time an upgrade runs there is a term of fees and attendance in
      // here. That data is the school's, and a drop-and-recreate would be both
      // silent and unrecoverable — so this is the assertion that matters most.
      final path = '${tmp.path}/legacy.db';
      final legacy = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (d, _) async {
            await PosCoreSchema.create(d, productSalt: 'school_manager');
            await d.execute(
              'CREATE TABLE classes('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'name TEXT NOT NULL UNIQUE,'
              'sort_order INTEGER NOT NULL DEFAULT 0)',
            );
            await d.execute(
              'CREATE TABLE subjects('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'name TEXT NOT NULL UNIQUE)',
            );
            await d.insert('classes', {'name': 'P7', 'sort_order': 0});
          },
        ),
      );
      await legacy.close();

      SchoolDatabase.debugDatabasePath = path;
      final classId = (await db.classes()).single['id'] as int;
      expect((await db.classes()).single['name'], 'P7');

      // And the new table is actually usable, not merely present.
      final maths = await db.addSubject('Mathematics');
      await db.setTimetableSlot(
        classId: classId,
        day: 1,
        period: 1,
        subjectId: maths,
      );
      expect(await db.timetableFor(classId), hasLength(1));
    });
  });

}
