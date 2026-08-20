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
      // D2 rather than A: a fresh install now seeds the real UNEB scale
      // instead of the invented A-F ladder this product shipped with.
      expect(card.grade, 'D2');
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

    test('grade bands come from the table, not from Dart', () async {
      // The bands a school grades against are rows it can edit. UNEB has
      // already replaced UCE's D1-F9 with A-E achievement levels once; a
      // product that hardcodes a national scale is wrong in whichever year a
      // ministry changes its mind.
      final school = await db.institution();
      expect(school.gradeFor(90), 'D1');
      expect(school.gradeFor(72), 'C4');
      expect(school.gradeFor(10), 'F9');

      await db.useBandPreset('Achievement levels (A-E)');
      final after = await db.institution();
      expect(after.gradeFor(90), 'A');
      expect(after.gradeFor(72), 'B');
      expect(after.gradeFor(10), 'E');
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


  group('school level', () {
    test('defaults to primary, which is what it silently was', () async {
      // Classes, a term, a fixed subject list, a class teacher and a position
      // in class. An upgraded install must behave exactly as it did before
      // anybody opened Settings.
      final school = await db.institution();
      expect(school.isPrimary, isTrue);
      expect(school.classNoun, 'Class');
      expect(school.usesAggregate, isTrue);
    });

    test('secondary changes the vocabulary', () async {
      // Getting the word wrong is the sort of thing that makes software look
      // like it was written for somebody else's country. S3 is the year;
      // "S3 East" is the stream.
      await db.setLevel(SchoolDatabase.levelSecondary);
      final school = await db.institution();
      expect(school.classNoun, 'Stream');
      expect(school.classNounPlural, 'Streams');
    });

    test('refuses a level that is not one of the two', () async {
      await expectLater(db.setLevel('university'), throwsArgumentError);
      await expectLater(db.setLevel(''), throwsArgumentError);
    });
  });

  group('grade bands', () {
    test('are rows, and switching preset changes what a score is called',
        () async {
      // The reason this is data: UNEB has already replaced UCE's D1-F9 with
      // A-E achievement levels once. A product that hardcodes a national scale
      // is wrong in whichever year a ministry changes its mind.
      expect((await db.institution()).gradeFor(90), 'D1');

      await db.useBandPreset('Achievement levels (A-E)');
      expect((await db.institution()).gradeFor(90), 'A');

      await db.useBandPreset('UNEB (D1-F9)');
      expect((await db.institution()).gradeFor(90), 'D1');
    });

    test('an unknown preset is refused rather than silently ignored',
        () async {
      await expectLater(db.useBandPreset('Nonsense'), throwsArgumentError);
    });

    test('a threshold can be moved, and a report card moves with it', () async {
      final classId = await db.addClass('P7');
      final student = await db.addStudent(
        admissionNo: 'A1',
        name: 'Ada',
        classId: classId,
      );
      final maths = await db.addSubject('Mathematics');
      await db.saveMark(
        studentId: student,
        subjectId: maths,
        term: '2026 T1',
        score: 84,
      );

      expect((await db.reportCardFor(student, '2026 T1'))!.grade, 'D2');

      // A school that marks harder moves the line, and every card written
      // afterwards follows.
      await db.setBandMinimum('D1', 83);
      expect((await db.reportCardFor(student, '2026 T1'))!.grade, 'D1');
    });

    test('thresholds cannot be made to overlap', () async {
      // Two bands claiming 82 would make a grade depend on row order, which is
      // not something anyone could explain to a parent.
      await expectLater(db.setBandMinimum('D2', 90), throwsArgumentError);
      await expectLater(db.setBandMinimum('D2', 70), throwsArgumentError);
      await expectLater(db.setBandMinimum('D1', 140), throwsArgumentError);
      await expectLater(db.setBandMinimum('Nope', 50), throwsArgumentError);
    });
  });

  group('aggregate and division', () {
    Future<int> pupilWithMarks(List<double> scores) async {
      final classId = await db.addClass('P7');
      final student = await db.addStudent(
        admissionNo: 'A1',
        name: 'Ada',
        classId: classId,
      );
      const names = ['Maths', 'English', 'Science', 'SST', 'RE'];
      for (var i = 0; i < scores.length; i++) {
        final subject = await db.addSubject(names[i]);
        await db.saveMark(
          studentId: student,
          subjectId: subject,
          term: '2026 T1',
          score: scores[i],
        );
      }
      return student;
    }

    test('counts the best four and reads out a division', () async {
      // Four D1s is aggregate 4, the best possible. The fifth subject is
      // deliberately terrible and must not count.
      final student = await pupilWithMarks([90, 88, 86, 85, 20]);
      final card = (await db.reportCardFor(student, '2026 T1'))!;

      expect(card.aggregate, 4);
      expect(card.division, 'Division 1');
    });

    test('a weaker pupil lands in a lower division', () async {
      // P7, P7, P8, P8 -> 7 + 7 + 8 + 8 = 30 -> Division 4.
      final student = await pupilWithMarks([55, 52, 45, 42]);
      final card = (await db.reportCardFor(student, '2026 T1'))!;

      expect(card.aggregate, 30);
      expect(card.division, 'Division 4');
    });

    test('fewer than four subjects has no aggregate at all', () async {
      // Not zero, and not an aggregate over three. A partial term is not a
      // result, and printing one would be inventing a number.
      final student = await pupilWithMarks([90, 88, 86]);
      final card = (await db.reportCardFor(student, '2026 T1'))!;

      expect(card.aggregate, isNull);
      expect(card.division, isNull);
    });

    test('a secondary school gets neither', () async {
      // UNEB removed aggregates and divisions from UCE with the
      // competency-based curriculum. Printing them anyway would be putting a
      // number the ministry deleted onto a document a parent receives.
      await db.setLevel(SchoolDatabase.levelSecondary);
      final student = await pupilWithMarks([90, 88, 86, 85]);
      final card = (await db.reportCardFor(student, '2026 T1'))!;

      expect(card.school.isSecondary, isTrue);
      expect(card.aggregate, isNull);
      expect(card.division, isNull);
      // The average and the grade are still there — only the aggregate goes.
      expect(card.average, greaterThan(0));
      expect(card.grade, isNotEmpty);
    });
  });

  group('schema migration to v3', () {
    test('a v2 school keeps its marks and starts as primary', () async {
      final path = '${tmp.path}/legacy_v2.db';
      final legacy = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (d, _) async {
            await PosCoreSchema.create(d, productSalt: 'school_manager');
            await d.execute(
              'CREATE TABLE classes('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'name TEXT NOT NULL UNIQUE,'
              'sort_order INTEGER NOT NULL DEFAULT 0)',
            );
            await d.execute(
              'CREATE TABLE students('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'admission_no TEXT NOT NULL UNIQUE,'
              'name TEXT NOT NULL,'
              'class_id INTEGER REFERENCES classes(id),'
              "guardian_name TEXT NOT NULL DEFAULT '',"
              "guardian_phone TEXT NOT NULL DEFAULT '',"
              'active INTEGER NOT NULL DEFAULT 1,'
              'created_at TEXT NOT NULL)',
            );
            await d.execute(
              'CREATE TABLE subjects('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'name TEXT NOT NULL UNIQUE)',
            );
            await d.execute(
              'CREATE TABLE marks('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'student_id INTEGER NOT NULL REFERENCES students(id),'
              'subject_id INTEGER NOT NULL REFERENCES subjects(id),'
              'term TEXT NOT NULL,'
              'score REAL NOT NULL,'
              'UNIQUE(student_id, subject_id, term))',
            );

            await d.insert('classes', {'name': 'P7', 'sort_order': 0});
            await d.insert('students', {
              'admission_no': 'A1',
              'name': 'Ada Byron',
              'class_id': 1,
              'active': 1,
              'created_at': DateTime.now().toIso8601String(),
            });
            await d.insert('subjects', {'name': 'Mathematics'});
            await d.insert('marks', {
              'student_id': 1,
              'subject_id': 1,
              'term': '2026 T1',
              'score': 90,
            });
          },
        ),
      );
      await legacy.close();

      SchoolDatabase.debugDatabasePath = path;

      // A term of marks is a school's record of a child's year. Losing a row
      // of it would be silent and unrecoverable.
      expect((await db.marksFor(1, '2026 T1')), hasLength(1));

      // And the install behaves exactly as it did before the setting existed.
      final school = await db.institution();
      expect(school.isPrimary, isTrue);
      expect(school.gradeFor(90), 'D1');
    });
  });

}
