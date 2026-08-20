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
