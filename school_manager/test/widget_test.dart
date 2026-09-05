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

  group('classes', () {
    // Institution Settings was the only screen with a way to add one, and it
    // called a method nothing else in the product ever did -- addStudent's
    // own dialog told an admitting clerk to "add a class first, on the Fee
    // Desk or Settings", and neither actually offered it. These are the
    // building blocks that screen is built on.

    test('needs a name', () async {
      await expectLater(db.addClass('  '), throwsArgumentError);
      await expectLater(db.renameClass(1, '  '), throwsArgumentError);
    });

    test('names are unique', () async {
      await db.addClass('P1');
      await expectLater(db.addClass('P1'), throwsA(isA<DatabaseException>()));
    });

    test('rename leaves the id, and every row pointing at it, alone', () async {
      final id = await db.addClass('P1');
      await db.addStudent(admissionNo: 'A1', name: 'Ada', classId: id);

      await db.renameClass(id, 'Primary One');

      final classes = await db.classes();
      expect(classes.single['name'], 'Primary One');
      final roll = await db.students(classId: id);
      expect(roll.single['name'], 'Ada');
    });

    test('an empty class can be removed', () async {
      final id = await db.addClass('P1');
      await db.deleteClass(id);
      expect(await db.classes(), isEmpty);
    });

    test('a class with pupils in it refuses to be removed', () async {
      final id = await db.addClass('P1');
      await db.addStudent(admissionNo: 'A1', name: 'Ada', classId: id);

      // Deleting it anyway would leave Ada's class_id pointing at a row that
      // no longer exists -- invisible to every screen that reads her class
      // by joining against this table, rather than merely wrong.
      await expectLater(db.deleteClass(id), throwsArgumentError);
      expect(await db.classes(), hasLength(1));
    });

    test('a withdrawn pupil still blocks removing the class', () async {
      // students.class_id has no ON DELETE CASCADE, on purpose: a withdrawn
      // pupil's marks and receipts are still read through a join to the
      // class they were in. Counting only active pupils here would let the
      // delete through and have SQLite's own foreign key refuse it instead,
      // as a DatabaseException with nothing useful to tell the operator.
      final id = await db.addClass('P1');
      final studentId = await db.addStudent(
        admissionNo: 'A1',
        name: 'Ada',
        classId: id,
      );
      await db.withdrawStudent(studentId);

      await expectLater(db.deleteClass(id), throwsArgumentError);
      expect(await db.classes(), hasLength(1));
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
            // The v1 register: no learner number, no date of birth, no
            // gender, no nationality.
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
              'CREATE TABLE fee_items('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'class_id INTEGER REFERENCES classes(id) ON DELETE CASCADE,'
              'name TEXT NOT NULL,'
              'amount REAL NOT NULL,'
              "term TEXT NOT NULL DEFAULT '')",
            );
            await d.execute(
              'CREATE TABLE fee_payments('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'student_id INTEGER NOT NULL REFERENCES students(id),'
              'receipt_no TEXT NOT NULL,'
              'amount REAL NOT NULL,'
              "method TEXT NOT NULL CHECK(method IN ('cash','mobile','bank')),"
              "term TEXT NOT NULL DEFAULT '',"
              'operator TEXT NOT NULL,'
              'at TEXT NOT NULL)',
            );
            await d.insert('classes', {'name': 'P7', 'sort_order': 0});
            await d.insert('students', {
              'admission_no': 'ADM001',
              'name': 'Grace Nakato',
              'class_id': 1,
              'guardian_phone': '0770000000',
              'created_at': DateTime.now().toIso8601String(),
            });
          },
        ),
      );
      await legacy.close();

      SchoolDatabase.debugDatabasePath = path;
      final classId = (await db.classes()).single['id'] as int;
      expect((await db.classes()).single['name'], 'P7');

      // The register survives the upgrade intact...
      final pupil = (await db.students()).single;
      expect(pupil['name'], 'Grace Nakato');
      expect(pupil['guardian_phone'], '0770000000');
      expect(pupil['class_name'], 'P7');

      // ...and gains the new particulars blank, never guessed. Inventing a
      // nationality for a register somebody else typed would be worse than
      // leaving the field empty.
      expect(pupil['lin'], '');
      expect(pupil['date_of_birth'], '');
      expect(pupil['gender'], '');
      expect(pupil['country'], '');

      // And the new tables are actually usable, not merely present.
      final maths = await db.addSubject('Mathematics');
      await db.setTimetableSlot(
        classId: classId,
        day: 1,
        period: 1,
        subjectId: maths,
      );
      expect(await db.timetableFor(classId), hasLength(1));

      await db.updateStudent(pupil['id'] as int, lin: 'u41200001');
      expect((await db.studentProfile(pupil['id'] as int))!.lin, 'U41200001');
    });
  });


  group('school level', () {
    test('is primary, and every install is', () async {
      final school = await db.institution();
      expect(school.isPrimary, isTrue);
      expect(school.classNoun, 'Class');
      expect(school.usesAggregate, isTrue);
    });

    test('refuses to be turned into a secondary school', () async {
      // This product used to carry a primary/secondary toggle. It does not,
      // because a Ugandan secondary school runs O-level and A-level at once
      // under two different assessment regimes and neither has an aggregate.
      // Refusing here is how a school finds out it has the wrong product
      // before it enters a term of marks, rather than after.
      await expectLater(db.setLevel('secondary'), throwsArgumentError);
      await expectLater(db.setLevel('university'), throwsArgumentError);
      await expectLater(db.setLevel(''), throwsArgumentError);
    });

    test('an existing install still reports as primary', () async {
      // Whatever is in the row, the product behaves as one thing.
      final school = await db.institution();
      expect(school.classNounPlural, 'Classes');
      expect(school.usesAggregate, isTrue);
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

    test('a full primary term gets both', () async {
      // PLE still reports an aggregate over the best four and a division, and
      // that is what this product is for. Secondary Management prints neither,
      // because UNEB removed both from UCE.
      final student = await pupilWithMarks([90, 88, 86, 85]);
      final card = (await db.reportCardFor(student, '2026 T1'))!;

      expect(card.school.isPrimary, isTrue);
      expect(card.aggregate, isNotNull);
      expect(card.division, isNotNull);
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


  // ------------------------------------------------------------------------
  group('photographs', () {
    test('a pupil can be given a photograph, and have it taken away',
        () async {
      // Optional throughout, and blank is the normal case: a school that
      // photographs nobody must work exactly as it does now.
      final id = await db.addStudent(admissionNo: 'ADM001', name: 'Grace Nakato');
      expect((await db.studentProfile(id))!.photoPath, isNull);

      await db.setStudentPhoto(id, '/photos/student_$id.png');
      expect((await db.studentProfile(id))!.photoPath, '/photos/student_$id.png');

      await db.setStudentPhoto(id, null);
      expect((await db.studentProfile(id))!.photoPath, isNull);
    });

    test('the fee desk can see the face it is taking money for', () async {
      // The bursar's half. A name and an admission number are what the
      // register holds; a face is what tells them the right child is standing
      // there, which is the whole reason a school takes photographs.
      final id = await db.addStudent(admissionNo: 'ADM001', name: 'Grace Nakato');
      await db.setStudentPhoto(id, '/photos/student_$id.png');
      final listed = (await db.students()).single;
      expect(listed['photo_path'], '/photos/student_$id.png',
          reason: 'the list the fee desk searches must carry the photograph, '
              'or every row needs a second query to draw one tile');
    });

    test('a v4 school gains photographs without losing its pupils', () async {
      final klass = await db.addClass('P7');
      final id = await db.addStudent(
        admissionNo: 'ADM001',
        name: 'Grace Nakato',
        classId: klass,
        guardianPhone: '0771111111',
      );

      final raw = await db.db;
      await raw.execute('ALTER TABLE students DROP COLUMN photo_path');
      await raw.execute('PRAGMA user_version = 4');
      await db.close();

      // Reopening runs the migration for real.
      final profile = (await db.studentProfile(id))!;
      expect(profile.name, 'Grace Nakato',
          reason: 'the register that existed before the upgrade must survive');
      expect(profile.guardianPhone, '0771111111');
      expect(profile.photoPath, isNull);

      await db.setStudentPhoto(id, '/photos/student_$id.png');
      expect((await db.studentProfile(id))!.photoPath, '/photos/student_$id.png');
    });
  });

  group('learner particulars', () {
    test('a date typed the way a certificate reads is stored sortably',
        () async {
      final id = await db.addStudent(
        admissionNo: 'ADM001',
        name: 'Grace Nakato',
        dateOfBirth: '14/03/2015',
      );
      // Stored as an ISO date, or the column sorts by day of the month.
      expect((await db.studentProfile(id))!.dateOfBirth, '2015-03-14');
    });

    test('a date nobody can parse is kept exactly as it was written', () async {
      final id = await db.addStudent(
        admissionNo: 'ADM001',
        name: 'Grace Nakato',
        dateOfBirth: 'circa 2015',
      );
      // Kept, not dropped. A date nobody can parse is still a date somebody
      // wrote down, and losing it silently is worse than showing it as typed.
      expect((await db.studentProfile(id))!.dateOfBirth, 'circa 2015');
      expect((await db.studentProfile(id))!.age, isNull);
    });

    test('age counts whole years and turns over on the birthday', () {
      expect(SchoolDatabase.ageFrom('2015-03-14', on: DateTime(2026, 3, 13)),
          10);
      expect(SchoolDatabase.ageFrom('2015-03-14', on: DateTime(2026, 3, 14)),
          11);
      // Blank is not zero. A newborn is not what an empty field means.
      expect(SchoolDatabase.ageFrom(''), isNull);
    });

    test('editing one field does not blank the others', () async {
      final id = await db.addStudent(
        admissionNo: 'ADM001',
        name: 'Grace Nakato',
        lin: 'u41200001',
        dateOfBirth: '2015-03-14',
        gender: 'Female',
        country: 'Uganda',
      );
      // A bursar correcting a phone number must not lose the date of birth
      // somebody else spent an afternoon entering.
      await db.updateStudent(id, guardianPhone: '0771111111');

      final profile = (await db.studentProfile(id))!;
      expect(profile.guardianPhone, '0771111111');
      expect(profile.dateOfBirth, '2015-03-14');
      expect(profile.gender, 'Female');
      expect(profile.country, 'Uganda');
      expect(profile.lin, 'U41200001');
    });

    test('a pupil is findable by their learner number', () async {
      await db.addStudent(
        admissionNo: 'ADM001',
        name: 'Grace Nakato',
        lin: 'U41200001',
      );
      await db.addStudent(admissionNo: 'ADM002', name: 'Peter Okot');
      expect((await db.students(query: '41200001')).single['name'],
          'Grace Nakato');
    });

    test('withdrawing keeps the record and only takes them off the list',
        () async {
      final klass = await db.addClass('P7');
      final id = await db.addStudent(
        admissionNo: 'ADM001',
        name: 'Grace Nakato',
        classId: klass,
      );
      await db.addFeeItem(classId: klass, name: 'Tuition', amount: 300000);
      await db.takeFeePayment(
        studentId: id,
        amount: 300000,
        method: 'cash',
        operator: 'bursar',
      );

      await db.withdrawStudent(id);
      expect(await db.students(), isEmpty);

      // The receipts are still there. A school asked for them two years from
      // now has to be able to produce them, and a delete would have taken
      // them with it.
      expect(await db.feesPaidBy(id), 300000);
      expect((await db.studentProfile(id))!.active, isFalse);

      await db.readmitStudent(id);
      expect(await db.students(), hasLength(1));
    });
  });

  // ------------------------------------------------------------------------
  group('bulk marks', () {
    test('a screenful saves in one go, and a null clears rather than zeroes',
        () async {
      final klass = await db.addClass('P7');
      final pupil = await db.addStudent(
        admissionNo: 'ADM001',
        name: 'Grace Nakato',
        classId: klass,
      );
      final maths = await db.addSubject('Mathematics');
      final english = await db.addSubject('English');

      await db.saveMarks(
        term: '2026 T1',
        marks: {(pupil, maths): 78, (pupil, english): 64},
      );
      expect(await db.marksFor(klass, '2026 T1'), hasLength(2));

      // Clearing a mark entered against the wrong child takes it away. A zero
      // would be a real score of nothing, which is a different fact.
      await db.saveMarks(term: '2026 T1', marks: {(pupil, english): null});
      final left = await db.marksFor(klass, '2026 T1');
      expect(left, hasLength(1));
      expect(left.single['subject_id'], maths);
    });

    test('one bad mark in the screenful writes none of it', () async {
      final klass = await db.addClass('P7');
      final pupil = await db.addStudent(
        admissionNo: 'ADM001',
        name: 'Grace Nakato',
        classId: klass,
      );
      final maths = await db.addSubject('Mathematics');
      final english = await db.addSubject('English');

      // Thirty rows half-written because the twenty-first was a typo is worse
      // than nothing written at all.
      await expectLater(
        db.saveMarks(
          term: '2026 T1',
          marks: {(pupil, maths): 78, (pupil, english): 640},
        ),
        throwsArgumentError,
      );
      expect(await db.marksFor(klass, '2026 T1'), isEmpty);
    });
  });

  // ------------------------------------------------------------------------
  group('class ranking', () {
    Future<({int klass, String term})> classOf(
      Map<String, List<double>> marks,
    ) async {
      final klass = await db.addClass('P7');
      final subjects = [
        await db.addSubject('Mathematics'),
        await db.addSubject('English'),
      ];
      var n = 0;
      for (final entry in marks.entries) {
        final pupil = await db.addStudent(
          admissionNo: 'ADM00${n++}',
          name: entry.key,
          classId: klass,
        );
        for (final (index, score) in entry.value.indexed) {
          await db.saveMark(
            studentId: pupil,
            subjectId: subjects[index],
            term: '2026 T1',
            score: score,
          );
        }
      }
      return (klass: klass, term: '2026 T1');
    }

    test('the class is placed in order with the mean at the top', () async {
      final set = await classOf({
        'Middle': [70, 70],
        'Top': [90, 88],
        'Bottom': [50, 46],
      });

      final ranking =
          await db.classRanking(classId: set.klass, term: set.term);
      expect(ranking.rows.map((r) => r.name), ['Top', 'Middle', 'Bottom']);
      expect(ranking.rows.map((r) => r.position), [1, 2, 3]);
      expect(ranking.rows.first.total, 178);
      expect(ranking.maxTotal, 200);
      // (178 + 140 + 96) / 3
      expect(ranking.classMeanTotal, closeTo(138, 0.001));
    });

    test('equal results share a position and the next one skips', () async {
      final set = await classOf({
        'Tied A': [70, 72],
        'Tied B': [72, 70],
        'Top': [90, 90],
        'Last': [40, 40],
      });

      final ranking =
          await db.classRanking(classId: set.klass, term: set.term);
      expect(ranking.rows.first.position, 1);
      // Both on 71 are second. Breaking that tie would invent a difference
      // between two identical results.
      expect(ranking.rows.where((r) => r.position == 2).length, 2);
      expect(ranking.rows.last.position, 4);
    });

    test('a pupil with no marks is listed but not placed, and not averaged in',
        () async {
      final set = await classOf({
        'Marked': [80, 80],
      });
      await db.addStudent(
        admissionNo: 'ADM999',
        name: 'Unmarked',
        classId: set.klass,
      );

      final ranking =
          await db.classRanking(classId: set.klass, term: set.term);
      expect(ranking.rows, hasLength(2));
      final unmarked = ranking.rows.firstWhere((r) => r.name == 'Unmarked');
      expect(unmarked.position, isNull);
      expect(unmarked.total, isNull);
      // Averaging them in as a zero would drag a class mean down by a
      // clerical delay.
      expect(ranking.classMeanTotal, 160);
      expect(ranking.ranked, 1);
    });
  });

  // ------------------------------------------------------------------------
  group('dashboard and batches', () {
    test('fees are billed per pupil, not per class', () async {
      final klass = await db.addClass('P7');
      for (var i = 0; i < 4; i++) {
        await db.addStudent(
          admissionNo: 'ADM00$i',
          name: 'Pupil $i',
          classId: klass,
        );
      }
      await db.addFeeItem(classId: klass, name: 'Tuition', amount: 300000);

      // One fee item of 300,000 against a class of four is 1.2m owed, not
      // three hundred thousand.
      final summary = await db.dashboardSummary(term: '2026 T1');
      expect(summary.feesBilled, 1200000);
      expect(summary.students, 4);
    });

    test('a bulk batch skips pupils with no marks rather than inventing cards',
        () async {
      final klass = await db.addClass('P7');
      final maths = await db.addSubject('Mathematics');
      final marked = await db.addStudent(
        admissionNo: 'ADM001',
        name: 'Grace Nakato',
        classId: klass,
      );
      await db.addStudent(
        admissionNo: 'ADM002',
        name: 'Peter Okot',
        classId: klass,
      );
      await db.saveMark(
        studentId: marked,
        subjectId: maths,
        term: '2026 T1',
        score: 80,
      );

      final cards = await db.reportCardsForClass(klass, '2026 T1');
      expect(cards, hasLength(1));
      expect(cards.single.studentName, 'Grace Nakato');
      // The whole school is every class, and there is only one.
      expect(await db.reportCardsForSchool('2026 T1'), hasLength(1));
    });
  });
}
