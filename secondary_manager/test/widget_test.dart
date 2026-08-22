import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:secondary_manager/db/secondary_manager_database.dart';
import 'package:secondary_manager/services/timetable_pdf.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// The rules a school will be judged on.
///
/// Everything here is a rule that came out of the research rather than a
/// convenience: the 20/80 split, papers per subject, Result 1 versus Result 2
/// with its reason, UACE points, and the absence of an aggregate at either
/// level. If one of these breaks, a parent gets the wrong piece of paper.
void main() {
  late Directory tmp;
  final db = SecondaryDatabase.instance;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    databaseFactory = databaseFactoryFfi;
    tmp = Directory.systemTemp.createTempSync('secondary_');
    SecondaryDatabase.debugDatabasePath = '${tmp.path}/test.db';
    Ledger.configure(database: () => db.db, vatRate: () => 0);
  });

  tearDown(() async {
    await db.close();
    SecondaryDatabase.debugDatabasePath = null;
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  // ------------------------------------------------------------------------
  group('assessment components', () {
    test('O-level is 20/80 and A-level is 100% examination', () async {
      final o = await db.componentsFor(SecondaryDatabase.levelO);
      expect(o.map((c) => c.name), [
        'Continuous Assessment',
        'End of Cycle Examination',
      ]);
      expect(o.map((c) => c.weight), [20.0, 80.0]);

      final a = await db.componentsFor(SecondaryDatabase.levelA);
      expect(a.single.name, 'Examination');
      expect(a.single.weight, 100.0);
    });

    test('weights combine by their weight, not by their count', () async {
      final components = await db.componentsFor(SecondaryDatabase.levelO);
      final ca = components[0];
      final exam = components[1];

      // 60 on CA and 80 on the exam is 76, not the flat mean of 70.
      expect(
        SecondaryDatabase.weightedMark(components, {ca.id: 60, exam.id: 80}),
        76.0,
      );
    });

    test('a missing component is missing, not zero', () async {
      final components = await db.componentsFor(SecondaryDatabase.levelO);
      final exam = components[1];

      // Continuous assessment not submitted yet. The exam mark stands as
      // itself. Scoring the gap as zero would report 64 for a student who
      // sat and scored 80, and would fail a cohort on a clerical delay.
      expect(
        SecondaryDatabase.weightedMark(components, {exam.id: 80}),
        80.0,
      );
    });

    test('a weight outside 0-100 is rejected as a typo', () async {
      final components = await db.componentsFor(SecondaryDatabase.levelO);
      await expectLater(
        db.setComponentWeight(components.first.id, 120),
        throwsArgumentError,
      );
    });

    test('the 2028 A-level reform is two edited rows, not a release', () async {
      // Coursework at 20 and examination at 80, exactly as O-level already is.
      final exam = (await db.componentsFor(SecondaryDatabase.levelA)).single;
      await db.setComponentWeight(exam.id, 80);
      await db.addComponent(
        level: SecondaryDatabase.levelA,
        name: 'Coursework',
        weight: 20,
      );

      final now = await db.componentsFor(SecondaryDatabase.levelA);
      expect(now.map((c) => c.weight).reduce((a, b) => a + b), 100.0);
    });
  });

  // ------------------------------------------------------------------------
  group('papers', () {
    test('a subject has at least one paper', () async {
      await expectLater(
        db.addSubject(
          code: 'BIO',
          name: 'Biology',
          level: SecondaryDatabase.levelA,
          papers: 0,
        ),
        throwsArgumentError,
      );
    });

    test('two papers are averaged as two, not as three', () async {
      final ids = await _aLevelStudent(db);

      // Biology under the abridged curriculum: two papers, 70 and 80.
      await db.saveMark(
        studentId: ids.student,
        subjectId: ids.biology,
        termId: ids.term,
        componentId: ids.exam,
        paper: 1,
        score: 70,
      );
      await db.saveMark(
        studentId: ids.student,
        subjectId: ids.biology,
        termId: ids.term,
        componentId: ids.exam,
        paper: 2,
        score: 80,
      );

      final slip = await db.resultSlipFor(
        studentId: ids.student,
        termId: ids.term,
      );
      final biology = slip!.lines.firstWhere((l) => l.code == 'BIO');

      // 75, the mean of two. Divided by the old three it would be 50 — a
      // principal pass turned into the bottom of the scale.
      expect(biology.mark, 75.0);
      expect(biology.papersExpected, 2);
      expect(biology.papersMarked, 2);
      expect(slip.incompleteSubjects, isEmpty);
    });

    test('an unmarked paper is named rather than silently averaged', () async {
      final ids = await _aLevelStudent(db);
      await db.saveMark(
        studentId: ids.student,
        subjectId: ids.biology,
        termId: ids.term,
        componentId: ids.exam,
        paper: 1,
        score: 70,
      );

      final slip = await db.resultSlipFor(
        studentId: ids.student,
        termId: ids.term,
      );
      expect(slip!.incompleteSubjects, ['Biology (1 of 2 papers)']);
    });

    test('cutting Biology to two papers keeps the marks already recorded',
        () async {
      final ids = await _aLevelStudent(db);
      await db.setSubjectPapers(ids.biology, 3);
      for (final paper in [1, 2, 3]) {
        await db.saveMark(
          studentId: ids.student,
          subjectId: ids.biology,
          termId: ids.term,
          componentId: ids.exam,
          paper: paper,
          score: 60,
        );
      }

      // The curriculum changes under the school's feet. Last year's third
      // paper was really sat and really marked; it is not the software's to
      // delete.
      await db.setSubjectPapers(ids.biology, 2);
      final marks = await db.marksFor(
        studentId: ids.student,
        termId: ids.term,
      );
      expect(marks.where((m) => m['subject_id'] == ids.biology).length, 3);
    });
  });

  // ------------------------------------------------------------------------
  group('UCE result', () {
    test('Result 1 when every rule is met', () async {
      final ids = await _oLevelStudent(db, subjects: 8, score: 65);
      await db.saveProjectWork(
        studentId: ids.student,
        termId: ids.term,
        score: 72,
        title: 'A rainwater tank for the school kitchen',
      );

      final slip = await db.resultSlipFor(
        studentId: ids.student,
        termId: ids.term,
      );
      expect(slip!.failedRules, isEmpty);
      expect(slip.resultCode, 'Result 1');
      expect(slip.resultMeaning, 'Qualified for the certificate');
    });

    test('no project work is Result 2, and says so', () async {
      final ids = await _oLevelStudent(db, subjects: 8, score: 65);

      final slip = await db.resultSlipFor(
        studentId: ids.student,
        termId: ids.term,
      );
      expect(slip!.resultCode, 'Result 2');
      expect(slip.failedRules, [SecondaryDatabase.reasonNoProjectWork]);
    });

    test('fewer than eight subjects is Result 2, with the count', () async {
      final ids = await _oLevelStudent(db, subjects: 6, score: 65);
      await db.saveProjectWork(
        studentId: ids.student,
        termId: ids.term,
        score: 60,
      );

      final slip = await db.resultSlipFor(
        studentId: ids.student,
        termId: ids.term,
      );
      expect(slip!.resultCode, 'Result 2');
      expect(
        slip.failedRules.single,
        contains(SecondaryDatabase.reasonTooFewSubjects),
      );
      expect(slip.failedRules.single, contains('6 of 8'));
    });

    test('a missing compulsory subject is named', () async {
      final ids = await _oLevelStudent(db, subjects: 8, score: 65);
      await db.saveProjectWork(
        studentId: ids.student,
        termId: ids.term,
        score: 60,
      );

      // A compulsory subject the school offers but this candidate never took.
      await db.addSubject(
        code: 'PHY',
        name: 'Physics',
        level: SecondaryDatabase.levelO,
        compulsory: true,
      );

      final slip = await db.resultSlipFor(
        studentId: ids.student,
        termId: ids.term,
      );
      expect(slip!.resultCode, 'Result 2');
      expect(
        slip.failedRules.single,
        '${SecondaryDatabase.reasonMissingCompulsory}: Physics',
      );
    });

    test('nothing at grade D is Result 2', () async {
      // Everything at 30 lands on E, the elementary level. E is a reported
      // achievement level, but it does not qualify anybody.
      final ids = await _oLevelStudent(db, subjects: 8, score: 30);
      await db.saveProjectWork(
        studentId: ids.student,
        termId: ids.term,
        score: 40,
      );

      final slip = await db.resultSlipFor(
        studentId: ids.student,
        termId: ids.term,
      );
      expect(slip!.lines.every((l) => l.grade == 'E'), isTrue);
      expect(slip.failedRules, [SecondaryDatabase.reasonNothingAtD]);
    });

    test('every failed rule is reported, not just the first', () async {
      final ids = await _oLevelStudent(db, subjects: 3, score: 20);
      final slip = await db.resultSlipFor(
        studentId: ids.student,
        termId: ids.term,
      );
      // Too few subjects, no project work, nothing at D. A head teacher fixing
      // a Result 2 needs the whole list, not one item at a time.
      expect(slip!.failedRules.length, 3);
    });

    test('achievement levels carry their descriptors', () async {
      final scale = await db.activeScale(SecondaryDatabase.levelO);
      expect(scale.descriptorFor(85), 'Exceptional');
      expect(scale.descriptorFor(75), 'Outstanding');
      expect(scale.descriptorFor(65), 'Satisfactory');
      expect(scale.descriptorFor(55), 'Basic');
      expect(scale.descriptorFor(20), 'Elementary');
    });
  });

  // ------------------------------------------------------------------------
  group('UACE points', () {
    test('best three principals plus every subsidiary', () async {
      final ids = await _aLevelStudent(db);

      // Four principals: 82 (A, 6), 71 (B, 5), 62 (C, 4), 51 (D, 3).
      // The 3 is dropped — only the best three count.
      for (final (subject, score) in [
        (ids.biology, 82.0),
        (ids.chemistry, 71.0),
        (ids.maths, 62.0),
        (ids.physics, 51.0),
      ]) {
        for (var paper = 1; paper <= 2; paper++) {
          await db.saveMark(
            studentId: ids.student,
            subjectId: subject,
            termId: ids.term,
            componentId: ids.exam,
            paper: paper,
            score: score,
          );
        }
      }
      // General Paper at 70 is a credit: one point. Sub-ICT at 30 is F9: none.
      await db.saveMark(
        studentId: ids.student,
        subjectId: ids.generalPaper,
        termId: ids.term,
        componentId: ids.exam,
        score: 70,
      );
      await db.saveMark(
        studentId: ids.student,
        subjectId: ids.subIct,
        termId: ids.term,
        componentId: ids.exam,
        score: 30,
      );

      final slip = await db.resultSlipFor(
        studentId: ids.student,
        termId: ids.term,
      );

      expect(slip!.uacePoints, 6 + 5 + 4 + 1);
      expect(slip.principalPasses, 4);
    });

    test('an O grade is a subsidiary pass worth one point, not a principal',
        () async {
      final ids = await _aLevelStudent(db);
      // 37 sits in the O band: 35 to 39.
      await db.saveMark(
        studentId: ids.student,
        subjectId: ids.biology,
        termId: ids.term,
        componentId: ids.exam,
        paper: 1,
        score: 37,
      );
      await db.saveMark(
        studentId: ids.student,
        subjectId: ids.biology,
        termId: ids.term,
        componentId: ids.exam,
        paper: 2,
        score: 37,
      );

      final slip = await db.resultSlipFor(
        studentId: ids.student,
        termId: ids.term,
      );
      final biology = slip!.lines.firstWhere((l) => l.code == 'BIO');
      expect(biology.grade, 'O');
      expect(biology.points, 1.0);
      expect(slip.uacePoints, 1);
      // An O is explicitly not a principal pass, which is what a university
      // admissions officer is counting.
      expect(slip.principalPasses, 0);
    });

    test('the subsidiary scale is worth one point across its whole range',
        () async {
      final scale = await db.subsidiaryScale();
      expect(scale.gradeFor(90), 'D1');
      expect(scale.pointsFor(90), 1.0);
      expect(scale.pointsFor(40), 1.0);
      expect(scale.gradeFor(30), 'F9');
      expect(scale.pointsFor(30), 0.0);
    });

    test('UCE rules are not applied to a UACE slip', () async {
      final ids = await _aLevelStudent(db);
      await db.saveMark(
        studentId: ids.student,
        subjectId: ids.biology,
        termId: ids.term,
        componentId: ids.exam,
        score: 80,
      );

      final slip = await db.resultSlipFor(
        studentId: ids.student,
        termId: ids.term,
      );
      // Three subjects and no project work would be two Result 2 reasons at
      // O-level. At A-level neither rule exists.
      expect(slip!.failedRules, isEmpty);
    });
  });

  // ------------------------------------------------------------------------
  group('what neither level prints', () {
    test('no aggregate and no division, at either level', () async {
      final o = await _oLevelStudent(db, subjects: 8, score: 70);
      final oSlip = await db.resultSlipFor(
        studentId: o.student,
        termId: o.term,
      );
      expect(oSlip!.aggregate, isNull);

      final a = await _aLevelStudent(db);
      await db.saveMark(
        studentId: a.student,
        subjectId: a.biology,
        termId: a.term,
        componentId: a.exam,
        score: 70,
      );
      final aSlip = await db.resultSlipFor(
        studentId: a.student,
        termId: a.term,
      );
      expect(aSlip!.aggregate, isNull);
    });

    test('Result 1 is not a first grade', () async {
      final ids = await _oLevelStudent(db, subjects: 8, score: 90);
      await db.saveProjectWork(
        studentId: ids.student,
        termId: ids.term,
        score: 90,
      );
      final slip = await db.resultSlipFor(
        studentId: ids.student,
        termId: ids.term,
      );
      // A candidate with straight As and one with a single D both get
      // Result 1. It records qualification, nothing else.
      expect(slip!.resultCode, 'Result 1');
      expect(slip.resultMeaning, isNot(contains('grade')));
    });
  });

  // ------------------------------------------------------------------------
  group('timetable', () {
    test('break and lunch are seeded as their own kind', () async {
      final periods = await db.periods();
      expect(periods.length, 11);
      expect(periods.where((p) => p['kind'] == 'break').length, 1);
      expect(periods.where((p) => p['kind'] == 'lunch').length, 1);
    });

    test('a teacher double-booked is reported by identity', () async {
      final teacher = await db.addTeacher('Mr Okello');
      final s1 = await db.addClass('S1 East', level: SecondaryDatabase.levelO);
      final s2 = await db.addClass('S2 West', level: SecondaryDatabase.levelO);
      final maths = await db.addSubject(
        code: 'MAT',
        name: 'Mathematics',
        level: SecondaryDatabase.levelO,
      );
      final period = (await db.periods()).first['id'] as int;

      await db.setTimetableSlot(
        classId: s1,
        day: 1,
        periodId: period,
        subjectId: maths,
        teacherId: teacher,
      );

      expect(
        await db.teacherClash(
          teacherId: teacher,
          day: 1,
          periodId: period,
          exceptClassId: s2,
        ),
        'S1 East',
      );
      // Not a clash against the class already holding the lesson.
      expect(
        await db.teacherClash(
          teacherId: teacher,
          day: 1,
          periodId: period,
          exceptClassId: s1,
        ),
        isNull,
      );
    });

    test('a teacher timetable is the same rows read the other way', () async {
      final teacher = await db.addTeacher('Ms Nabirye');
      final s1 = await db.addClass('S1 East', level: SecondaryDatabase.levelO);
      final maths = await db.addSubject(
        code: 'MAT',
        name: 'Mathematics',
        level: SecondaryDatabase.levelO,
      );
      final period = (await db.periods()).first['id'] as int;

      await db.setTimetableSlot(
        classId: s1,
        day: 2,
        periodId: period,
        subjectId: maths,
        teacherId: teacher,
        room: 'Lab 2',
      );

      final byClass = await db.timetableFor(s1);
      final byTeacher = await db.timetableForTeacher(teacher);
      expect(byClass.length, 1);
      expect(byTeacher.length, 1);
      expect(byClass.single['teacher_name'], 'Ms Nabirye');
      expect(byTeacher.single['class_name'], 'S1 East');
      expect(byTeacher.single['room'], 'Lab 2');
    });

    test('a full week prints as a table rather than vanishing', () async {
      // This is a real bug this test was written for. On a fixed `pw.Page`,
      // a table one row too tall renders *nothing at all* — letterhead, no
      // grid — and the only way to find out is to look at the paper. A week
      // of long subject names does overflow. Every cell here is the longest
      // subject name in the O-level list, on purpose.
      const spec = [
        (1, '08:00', '08:40', 'lesson'),
        (2, '08:40', '09:20', 'lesson'),
        (3, '09:20', '10:00', 'lesson'),
        (4, '10:00', '10:20', 'break'),
        (5, '10:20', '11:00', 'lesson'),
        (6, '11:00', '11:40', 'lesson'),
        (7, '11:40', '12:20', 'lesson'),
        (8, '12:20', '13:20', 'lunch'),
        (9, '13:20', '14:00', 'lesson'),
        (10, '14:00', '14:40', 'lesson'),
        (11, '14:40', '15:20', 'lesson'),
      ];
      final periods = [
        for (final (n, from, to, kind) in spec)
          {'id': n, 'number': n, 'starts_at': from, 'ends_at': to, 'kind': kind},
      ];
      final slots = <(int, int), Map<String, Object?>>{};
      for (var day = 1; day <= 5; day++) {
        for (final period in periods.where((p) => p['kind'] == 'lesson')) {
          slots[(day, period['id'] as int)] = {
            'subject_name': 'Information and Communications Technology',
            'teacher_name': 'Mr Byaruhanga Alex',
            'room': 'Room 1',
          };
        }
      }

      final full = await TimetablePdf.build(
        title: 'Class timetable',
        subject: 'S1 East',
        periods: periods,
        slots: slots,
        days: const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'],
        byTeacher: false,
      );
      final empty = await TimetablePdf.build(
        title: 'Class timetable',
        subject: 'S1 East',
        periods: periods,
        slots: const {},
        days: const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'],
        byTeacher: false,
      );

      // A document holding a full week of lessons must be substantially
      // larger than the same timetable with none. When the table silently
      // dropped, the two were within bytes of each other.
      expect(full.length, greaterThan(empty.length + 1500));
    });

    test('a period keeps its times when they are edited', () async {
      final period = (await db.periods()).first['id'] as int;
      await db.setPeriodTimes(
        period,
        startsAt: '07:30',
        endsAt: '08:10',
        kind: 'lesson',
      );
      expect((await db.periods()).first['starts_at'], '07:30');
    });
  });

  // ------------------------------------------------------------------------
  group('classes and photos', () {
    test('a class is O-level or A-level and nothing else', () async {
      await expectLater(
        db.addClass('S1', level: 'middle'),
        throwsArgumentError,
      );
    });

    test('one school holds both levels at once', () async {
      await db.addClass('S3 North', level: SecondaryDatabase.levelO);
      await db.addClass('S6 Sciences', level: SecondaryDatabase.levelA);

      expect((await db.classes()).length, 2);
      expect((await db.classes(level: SecondaryDatabase.levelO)).length, 1);
      expect((await db.classes(level: SecondaryDatabase.levelA)).length, 1);
    });

    test('a photo is optional and can be taken away again', () async {
      final teacher = await db.addTeacher('Mr Okot');
      expect((await db.teachers()).single['photo_path'], isNull);

      await db.setTeacherPhoto(teacher, '/photos/teacher_1.png');
      expect(
        (await db.teachers()).single['photo_path'],
        '/photos/teacher_1.png',
      );

      await db.setTeacherPhoto(teacher, null);
      expect((await db.teachers()).single['photo_path'], isNull);
    });
  });

  // ------------------------------------------------------------------------
  group('fees', () {
    test('a payment moves the balance and posts to the ledger', () async {
      final klass = await db.addClass(
        'S1 East',
        level: SecondaryDatabase.levelO,
      );
      final term = await db.addTerm('Term 1 2026', current: true);
      final student = await db.addStudent(
        admissionNo: 'S001',
        name: 'Aine Doreen',
        classId: klass,
      );
      await db.addFeeItem(
        classId: klass,
        termId: term,
        name: 'Tuition',
        amount: 850000,
      );

      expect(await db.balanceFor(student, termId: term), 850000);
      final receipt = await db.takeFeePayment(
        studentId: student,
        amount: 500000,
        method: 'cash',
        operator: 'bursar',
        termId: term,
      );
      expect(receipt, startsWith('RCP-'));
      expect(await db.balanceFor(student, termId: term), 350000);
    });

    test('a payment of nothing is rejected', () async {
      final student = await db.addStudent(admissionNo: 'S1', name: 'Ada');
      await expectLater(
        db.takeFeePayment(
          studentId: student,
          amount: 0,
          method: 'cash',
          operator: 'bursar',
        ),
        throwsArgumentError,
      );
    });
  });

  // ------------------------------------------------------------------------
  group('student particulars', () {
    test('a date of birth typed the way a certificate reads is stored '
        'sortably', () async {
      final student = await db.addStudent(
        admissionNo: 'S001',
        name: 'Aine Doreen',
        dateOfBirth: '14/03/2009',
      );
      final profile = await db.studentProfile(student);
      // Stored as an ISO date, or the column sorts by day of the month.
      expect(profile!.dateOfBirth, '2009-03-14');
    });

    test('a date nobody can parse is kept exactly as it was written',
        () async {
      final student = await db.addStudent(
        admissionNo: 'S001',
        name: 'Aine Doreen',
        dateOfBirth: 'circa 2009',
      );
      // Kept, not dropped. A date nobody can parse is still a date somebody
      // wrote down, and losing it silently is worse than showing it as typed.
      expect((await db.studentProfile(student))!.dateOfBirth, 'circa 2009');
      expect((await db.studentProfile(student))!.age, isNull);
    });

    test('age counts whole years and turns over on the birthday', () async {
      expect(
        SecondaryDatabase.ageFrom('2009-03-14', on: DateTime(2026, 3, 13)),
        16,
      );
      expect(
        SecondaryDatabase.ageFrom('2009-03-14', on: DateTime(2026, 3, 14)),
        17,
      );
      // Blank is not zero. A newborn is not what an empty field means.
      expect(SecondaryDatabase.ageFrom(''), isNull);
      expect(SecondaryDatabase.ageFrom(null), isNull);
    });

    test('editing one field does not blank the others', () async {
      final student = await db.addStudent(
        admissionNo: 'S001',
        name: 'Aine Doreen',
        lin: 'u41200001',
        dateOfBirth: '2009-03-14',
        gender: 'Female',
        country: 'Uganda',
        guardianPhone: '0770000000',
      );

      // A bursar correcting a phone number must not lose the date of birth
      // somebody else spent an afternoon entering.
      await db.updateStudent(student, guardianPhone: '0771111111');

      final profile = (await db.studentProfile(student))!;
      expect(profile.guardianPhone, '0771111111');
      expect(profile.dateOfBirth, '2009-03-14');
      expect(profile.gender, 'Female');
      expect(profile.country, 'Uganda');
      expect(profile.lin, 'U41200001');
    });

    test('a learner is findable by their identification number', () async {
      await db.addStudent(
        admissionNo: 'S001',
        name: 'Aine Doreen',
        lin: 'U41200001',
      );
      await db.addStudent(admissionNo: 'S002', name: 'Okot Brian');

      expect((await db.students(query: '41200001')).single['name'],
          'Aine Doreen');
      // A student without one is not lost, only not found by that search.
      expect((await db.students()).length, 2);
    });

    test('an edit still refuses an empty name or admission number', () async {
      final student = await db.addStudent(admissionNo: 'S001', name: 'Ada');
      await expectLater(db.updateStudent(student, name: '  '),
          throwsArgumentError);
      await expectLater(
          db.updateStudent(student, admissionNo: ''), throwsArgumentError);
    });
  });

  // ------------------------------------------------------------------------
  group('fee status', () {
    Future<StudentProfile> statusOf({
      required double billed,
      required double paid,
    }) async {
      final klass = await db.addClass(
        'S4 North',
        level: SecondaryDatabase.levelO,
      );
      final term = await db.addTerm('Term 1 2026', current: true);
      final student = await db.addStudent(
        admissionNo: 'S001',
        name: 'Aine Doreen',
        classId: klass,
      );
      if (billed > 0) {
        await db.addFeeItem(
          classId: klass,
          termId: term,
          name: 'Tuition',
          amount: billed,
        );
      }
      if (paid > 0) {
        await db.takeFeePayment(
          studentId: student,
          amount: paid,
          method: 'cash',
          operator: 'bursar',
          termId: term,
        );
      }
      return (await db.studentProfile(student, termId: term))!;
    }

    test('nothing billed is its own answer, not "unpaid"', () async {
      // Pointing a bursar at the student when what is missing is the fee
      // structure wastes the one conversation they get with a parent.
      final profile = await statusOf(billed: 0, paid: 0);
      expect(profile.feeStatus, 'Nothing billed');
      expect(profile.owes, isFalse);
    });

    test('billed and nothing paid is unpaid', () async {
      expect((await statusOf(billed: 850000, paid: 0)).feeStatus, 'Unpaid');
    });

    test('part of it is part paid, and the balance is what is left', () async {
      final profile = await statusOf(billed: 850000, paid: 500000);
      expect(profile.feeStatus, 'Part paid');
      expect(profile.feesBalance, 350000);
      expect(profile.owes, isTrue);
    });

    test('paid in full owes nothing', () async {
      final profile = await statusOf(billed: 850000, paid: 850000);
      expect(profile.feeStatus, 'Paid');
      expect(profile.owes, isFalse);
    });

    test('more than the bill is overpaid, not paid', () async {
      // A credit a parent is owed back. Calling it "Paid" hides it.
      final profile = await statusOf(billed: 850000, paid: 900000);
      expect(profile.feeStatus, 'Overpaid');
      expect(profile.feesBalance, -50000);
    });
  });

  // ------------------------------------------------------------------------
  group('bulk marks', () {
    Future<({int student, int subject, int term, int component})> one() async {
      final klass = await db.addClass(
        'S4 North',
        level: SecondaryDatabase.levelO,
      );
      final term = await db.addTerm('Term 3 2026', current: true);
      final subject = await db.addSubject(
        code: 'ENG',
        name: 'English',
        level: SecondaryDatabase.levelO,
      );
      final student = await db.addStudent(
        admissionNo: 'S001',
        name: 'Aine Doreen',
        classId: klass,
      );
      final component =
          (await db.componentsFor(SecondaryDatabase.levelO)).first;
      return (
        student: student,
        subject: subject,
        term: term,
        component: component.id,
      );
    }

    test('a screenful saves in one go, and a null clears rather than zeroes',
        () async {
      final set = await one();
      await db.saveMarks(
        termId: set.term,
        componentId: set.component,
        paper: 1,
        marks: {(set.student, set.subject): 74},
      );
      expect(
        await db.marksFor(studentId: set.student, termId: set.term),
        hasLength(1),
      );

      // Clearing a mark entered against the wrong student takes it away. A
      // zero would be a real score of nothing, which is a different fact.
      await db.saveMarks(
        termId: set.term,
        componentId: set.component,
        paper: 1,
        marks: {(set.student, set.subject): null},
      );
      expect(
        await db.marksFor(studentId: set.student, termId: set.term),
        isEmpty,
      );
    });

    test('one bad score in the screenful writes none of it', () async {
      final set = await one();
      // Thirty rows half-written because the twenty-first was a typo is worse
      // than nothing written at all.
      await expectLater(
        db.saveMarks(
          termId: set.term,
          componentId: set.component,
          paper: 1,
          marks: {(set.student, set.subject): 740},
        ),
        throwsArgumentError,
      );
      expect(
        await db.marksFor(studentId: set.student, termId: set.term),
        isEmpty,
      );
    });

    test('a paper is kept apart from the paper beside it', () async {
      final set = await one();
      await db.setSubjectPapers(set.subject, 2);
      await db.saveMarks(
        termId: set.term,
        componentId: set.component,
        paper: 1,
        marks: {(set.student, set.subject): 60},
      );
      await db.saveMarks(
        termId: set.term,
        componentId: set.component,
        paper: 2,
        marks: {(set.student, set.subject): 80},
      );

      // Two marks, not one overwritten. A grid that saved both papers into the
      // same row would silently lose half of every A-level subject.
      final marks = await db.marksFor(
        studentId: set.student,
        termId: set.term,
      );
      expect(marks, hasLength(2));
      expect(
        marks.map((m) => m['score']).toSet(),
        {60.0, 80.0},
      );
    });
  });

  // ------------------------------------------------------------------------
  group('ranking', () {
    test('an O-level class is ordered by average mark', () async {
      final set = await _rankedClass(db, SecondaryDatabase.levelO, const {
        'Third': 50.0,
        'First': 80.0,
        'Second': 65.0,
      });

      final rows = await db.classRanking(
        classId: set.klass,
        termId: set.term,
      );
      expect(rows.map((r) => r.name), ['First', 'Second', 'Third']);
      expect(rows.map((r) => r.position), [1, 2, 3]);
    });

    test('equal results share a position and the next one skips', () async {
      final set = await _rankedClass(db, SecondaryDatabase.levelO, const {
        'Tied A': 70.0,
        'Tied B': 70.0,
        'Top': 90.0,
        'Last': 40.0,
      });

      final rows = await db.classRanking(
        classId: set.klass,
        termId: set.term,
      );
      expect(rows.first.name, 'Top');
      expect(rows.first.position, 1);
      // Both on 70 are second. Breaking that tie would invent a difference
      // between two identical results.
      expect(rows.where((r) => r.position == 2).length, 2);
      // And the next is fourth, not third.
      expect(rows.last.name, 'Last');
      expect(rows.last.position, 4);
    });

    test('a student with no marks is listed but not placed', () async {
      final set = await _rankedClass(db, SecondaryDatabase.levelO, const {
        'Marked': 70.0,
      });
      await db.addStudent(
        admissionNo: 'R999',
        name: 'Unmarked',
        classId: set.klass,
      );

      final rows = await db.classRanking(
        classId: set.klass,
        termId: set.term,
      );
      // Present, so nobody is quietly left off the sheet the day report cards
      // go out — but with no position, because there is nothing to place.
      expect(rows.length, 2);
      final unmarked = rows.firstWhere((r) => r.name == 'Unmarked');
      expect(unmarked.position, isNull);
      expect(unmarked.score, isNull);
      expect(unmarked.slip, isNull);
    });

    test('an A-level class is ordered by points, not by average', () async {
      final set = await _rankedClass(db, SecondaryDatabase.levelA, const {
        'Lower': 62.0,
        'Higher': 84.0,
      });

      final rows = await db.classRanking(
        classId: set.klass,
        termId: set.term,
      );
      expect(rows.first.name, 'Higher');
      // The score being ranked on is the points total, which is the number an
      // A-level result is read for — not the mark.
      expect(rows.first.score, rows.first.slip!.uacePoints.toDouble());
      expect(rows.first.score, lessThan(50));
    });
  });

  // ------------------------------------------------------------------------
  group('dashboard', () {
    test('it counts both levels separately and neither twice', () async {
      final o = await db.addClass('S2 West', level: SecondaryDatabase.levelO);
      final a = await db.addClass(
        'S6 Sciences',
        level: SecondaryDatabase.levelA,
      );
      await db.addTerm('Term 1 2026', current: true);
      for (var i = 0; i < 3; i++) {
        await db.addStudent(
          admissionNo: 'O$i',
          name: 'O student $i',
          classId: o,
        );
      }
      await db.addStudent(admissionNo: 'A1', name: 'A student', classId: a);
      // Admitted but not yet placed in a class. Counted in the total, or the
      // dashboard disagrees with the register.
      await db.addStudent(admissionNo: 'U1', name: 'Unplaced');

      final summary = await db.dashboardSummary();
      expect(summary.oLevelStudents, 3);
      expect(summary.aLevelStudents, 1);
      expect(summary.students, 5);
      expect(summary.classes, 2);
    });

    test('fees are billed per student, not per class', () async {
      final klass = await db.addClass(
        'S4 North',
        level: SecondaryDatabase.levelO,
      );
      final term = await db.addTerm('Term 1 2026', current: true);
      for (var i = 0; i < 4; i++) {
        await db.addStudent(
          admissionNo: 'S$i',
          name: 'Student $i',
          classId: klass,
        );
      }
      await db.addFeeItem(
        classId: klass,
        termId: term,
        name: 'Tuition',
        amount: 500000,
      );

      // One fee item of 500,000 against a class of four is two million owed,
      // not five hundred thousand.
      final summary = await db.dashboardSummary(termId: term);
      expect(summary.feesBilled, 2000000);
      expect(summary.feesCollected, 0);
    });

    test('it counts the candidates whose Project Work is missing', () async {
      final set = await _rankedClass(db, SecondaryDatabase.levelO, const {
        'With project': 70.0,
        'Without project': 70.0,
      });
      final roll = await db.students(classId: set.klass);
      await db.saveProjectWork(
        studentId: roll.firstWhere((s) => s['name'] == 'With project')['id']
            as int,
        termId: set.term,
        score: 74,
      );

      // Every one of these is a Result 2 as things stand, and until now that
      // was visible only to somebody who printed a slip and read the reasons.
      final summary = await db.dashboardSummary(termId: set.term);
      expect(summary.withoutProjectWork, 1);
    });
  });

  // ------------------------------------------------------------------------
  group('migration', () {
    test('a school on the old schema keeps its register and gains the new '
        'fields blank', () async {
      final path = '${tmp.path}/v1.db';

      // The v1 students table, written out as it was: no learner ID, no date
      // of birth, no gender, no country.
      final old = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (d, _) async {
            await PosCoreSchema.create(
              d,
              productSalt: SecondaryDatabase.productSalt,
            );
            await d.execute('''
              CREATE TABLE classes(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL UNIQUE,
                level TEXT NOT NULL CHECK(level IN ('o','a')),
                year_group INTEGER NOT NULL DEFAULT 1,
                sort_order INTEGER NOT NULL DEFAULT 0)
            ''');
            await d.execute('''
              CREATE TABLE students(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                admission_no TEXT NOT NULL UNIQUE,
                name TEXT NOT NULL,
                class_id INTEGER REFERENCES classes(id),
                guardian_name TEXT NOT NULL DEFAULT '',
                guardian_phone TEXT NOT NULL DEFAULT '',
                photo_path TEXT,
                active INTEGER NOT NULL DEFAULT 1,
                created_at TEXT NOT NULL)
            ''');
            // Unchanged at v2, but the register reads them: a student's file
            // shows their subjects and where they stand on fees.
            await d.execute('''
              CREATE TABLE terms(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL UNIQUE,
                sort_key TEXT NOT NULL,
                current INTEGER NOT NULL DEFAULT 0)
            ''');
            await d.execute('''
              CREATE TABLE subjects(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                code TEXT NOT NULL,
                name TEXT NOT NULL,
                level TEXT NOT NULL CHECK(level IN ('o','a')),
                compulsory INTEGER NOT NULL DEFAULT 0,
                papers INTEGER NOT NULL DEFAULT 1,
                UNIQUE(code, level))
            ''');
            await d.execute('''
              CREATE TABLE student_subjects(
                student_id INTEGER NOT NULL
                  REFERENCES students(id) ON DELETE CASCADE,
                subject_id INTEGER NOT NULL
                  REFERENCES subjects(id) ON DELETE CASCADE,
                role TEXT NOT NULL DEFAULT 'core',
                PRIMARY KEY(student_id, subject_id))
            ''');
            await d.execute('''
              CREATE TABLE fee_items(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                class_id INTEGER REFERENCES classes(id) ON DELETE CASCADE,
                name TEXT NOT NULL,
                amount REAL NOT NULL,
                term_id INTEGER REFERENCES terms(id) ON DELETE CASCADE)
            ''');
            await d.execute('''
              CREATE TABLE fee_payments(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                student_id INTEGER NOT NULL REFERENCES students(id),
                term_id INTEGER REFERENCES terms(id),
                receipt_no TEXT NOT NULL,
                amount REAL NOT NULL,
                method TEXT NOT NULL CHECK(method IN ('cash','mobile','bank')),
                operator TEXT NOT NULL,
                at TEXT NOT NULL)
            ''');
          },
        ),
      );
      await old.insert('classes', {'name': 'S4 North', 'level': 'o'});
      await old.insert('terms', {
        'name': 'Term 3 2026',
        'sort_key': '2026-3',
        'current': 1,
      });
      await old.insert('students', {
        'admission_no': 'SAS-2601',
        'name': 'Aine Doreen',
        'class_id': 1,
        'guardian_phone': '0770000000',
        'created_at': DateTime.now().toIso8601String(),
      });
      await old.close();

      SecondaryDatabase.debugDatabasePath = path;

      final rows = await db.students();
      expect(rows.single['name'], 'Aine Doreen');
      expect(rows.single['guardian_phone'], '0770000000');
      expect(rows.single['class_name'], 'S4 North');
      // Added blank, never guessed. Inventing a nationality for an existing
      // register would be worse than leaving the field empty.
      expect(rows.single['lin'], '');
      expect(rows.single['date_of_birth'], '');
      expect(rows.single['gender'], '');
      expect(rows.single['country'], '');

      // And the new fields take a value from here on.
      await db.updateStudent(
        rows.single['id'] as int,
        lin: 'u41200001',
        country: 'Uganda',
      );
      final profile = (await db.studentProfile(rows.single['id'] as int))!;
      expect(profile.lin, 'U41200001');
      expect(profile.country, 'Uganda');
      expect(profile.name, 'Aine Doreen');
    });
  });
}

typedef _Ranked = ({int klass, int term});

/// A class where each named student sits one subject at the given mark.
///
/// Deliberately one subject each: this is a fixture for the *ordering*, and a
/// full eight-subject candidate would put the arithmetic of the average in the
/// way of the thing under test.
Future<_Ranked> _rankedClass(
  SecondaryDatabase db,
  String level,
  Map<String, double> marks,
) async {
  final klass = await db.addClass(
    level == SecondaryDatabase.levelA ? 'S6 Sciences' : 'S4 North',
    level: level,
  );
  final term = await db.addTerm('Term 3 2026', current: true);
  final subject = await db.addSubject(
    code: 'ENG',
    name: 'English',
    level: level,
  );
  final components = await db.componentsFor(level);

  var n = 0;
  for (final entry in marks.entries) {
    final student = await db.addStudent(
      admissionNo: 'R${n++}',
      name: entry.key,
      classId: klass,
    );
    await db.takeSubject(
      studentId: student,
      subjectId: subject,
      role: level == SecondaryDatabase.levelA
          ? SecondaryDatabase.rolePrincipal
          : SecondaryDatabase.roleCore,
    );
    for (final component in components) {
      await db.saveMark(
        studentId: student,
        subjectId: subject,
        termId: term,
        componentId: component.id,
        score: entry.value,
      );
    }
  }

  return (klass: klass, term: term);
}

// ---------------------------------------------------------------- fixtures

typedef _OLevel = ({int student, int term});

/// An O-level candidate carrying [subjects] compulsory subjects, each with a
/// continuous-assessment and an examination mark of [score].
Future<_OLevel> _oLevelStudent(
  SecondaryDatabase db, {
  required int subjects,
  required double score,
}) async {
  final klass = await db.addClass('S4 North', level: SecondaryDatabase.levelO);
  final term = await db.addTerm('Term 3 2026', current: true);
  final student = await db.addStudent(
    admissionNo: 'O001',
    name: 'Nakato Sarah',
    classId: klass,
  );
  final components = await db.componentsFor(SecondaryDatabase.levelO);

  const names = [
    ('ENG', 'English'),
    ('MAT', 'Mathematics'),
    ('BIO', 'Biology'),
    ('CHE', 'Chemistry'),
    ('HIS', 'History'),
    ('GEO', 'Geography'),
    ('ENT', 'Entrepreneurship'),
    ('PES', 'Physical Education'),
    ('ART', 'Art and Design'),
  ];

  for (var i = 0; i < subjects; i++) {
    final id = await db.addSubject(
      code: names[i].$1,
      name: names[i].$2,
      level: SecondaryDatabase.levelO,
      compulsory: true,
    );
    await db.takeSubject(studentId: student, subjectId: id);
    for (final component in components) {
      await db.saveMark(
        studentId: student,
        subjectId: id,
        termId: term,
        componentId: component.id,
        score: score,
      );
    }
  }

  return (student: student, term: term);
}

typedef _ALevel = ({
  int student,
  int term,
  int exam,
  int biology,
  int chemistry,
  int maths,
  int physics,
  int generalPaper,
  int subIct,
});

/// An A-level candidate on a science combination: four principals at two
/// papers each, General Paper and Subsidiary ICT at one.
Future<_ALevel> _aLevelStudent(SecondaryDatabase db) async {
  final klass = await db.addClass(
    'S6 Sciences',
    level: SecondaryDatabase.levelA,
  );
  final term = await db.addTerm('Term 2 2026', current: true);
  final student = await db.addStudent(
    admissionNo: 'A001',
    name: 'Mugisha Brian',
    classId: klass,
  );
  final exam = (await db.componentsFor(SecondaryDatabase.levelA)).single.id;

  Future<int> principal(String code, String name) async {
    // Two papers, not three. The abridged curriculum cut every A-level
    // subject to two for the 2026 UACE.
    final id = await db.addSubject(
      code: code,
      name: name,
      level: SecondaryDatabase.levelA,
      papers: 2,
    );
    await db.takeSubject(
      studentId: student,
      subjectId: id,
      role: SecondaryDatabase.rolePrincipal,
    );
    return id;
  }

  Future<int> subsidiary(String code, String name) async {
    final id = await db.addSubject(
      code: code,
      name: name,
      level: SecondaryDatabase.levelA,
    );
    await db.takeSubject(
      studentId: student,
      subjectId: id,
      role: SecondaryDatabase.roleSubsidiary,
    );
    return id;
  }

  return (
    student: student,
    term: term,
    exam: exam,
    biology: await principal('BIO', 'Biology'),
    chemistry: await principal('CHE', 'Chemistry'),
    maths: await principal('MAT', 'Mathematics'),
    physics: await principal('PHY', 'Physics'),
    generalPaper: await subsidiary('GP', 'General Paper'),
    subIct: await subsidiary('SICT', 'Subsidiary ICT'),
  );
}
