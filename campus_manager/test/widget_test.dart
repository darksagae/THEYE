import 'dart:io';

import 'package:campus_manager/db/campus_manager_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// A transcript line built by hand, for the pure-function tests. Those are the
/// two calculations this product turns on, and they deserve to be exercised
/// without a database in the way.
TranscriptLine line({
  required String code,
  required int creditUnits,
  required double points,
  int attempt = 1,
  String category = 'core',
  double? score,
}) => (
  code: code,
  name: code,
  creditUnits: creditUnits,
  attempt: attempt,
  category: category,
  // A score consistent with the points, because credits are earned at the
  // pass mark rather than at any non-zero grade point. Grade D is 2.0 points
  // and 50 marks, so anything at 2.0 or above passed and anything below it
  // did not.
  score: score ?? (points >= 2 ? 70 : 30),
  grade: '',
  points: points,
);

/// A faculty, department, programme, course, two semesters and a student.
/// Shared by the groups that need a whole university rather than a fragment.
Future<(int student, int course, int sem1, int sem2)> campusSeed(
  CampusDatabase db,
) async {
  final faculty = await db.addFaculty('Science');
  final department = await db.addDepartment(faculty, 'Computer Science');
  final programme = await db.addProgramme(
    departmentId: department,
    code: 'BSC-CS',
    name: 'BSc Computer Science',
    feePerSemester: 1500000,
  );
  final course = await db.addCourse(
    programmeId: programme,
    code: 'CSC1101',
    name: 'Structured Programming',
    creditUnits: 4,
  );
  final sem1 = await db.addSemester('2026/1', current: true);
  final sem2 = await db.addSemester('2026/2');
  final student = await db.addStudent(
    registrationNo: '26/U/1',
    name: 'Ada Byron',
    programmeId: programme,
  );
  return (student, course, sem1, sem2);
}

void main() {
  late Directory tmp;
  final db = CampusDatabase.instance;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    databaseFactory = databaseFactoryFfi;
    tmp = Directory.systemTemp.createTempSync('campus_');
    CampusDatabase.debugDatabasePath = '${tmp.path}/test.db';
    Ledger.configure(database: () => db.db, vatRate: () => 0);
  });

  tearDown(() async {
    await db.close();
    CampusDatabase.debugDatabasePath = null;
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  group('GPA', () {
    test('is weighted by credit units, not a mean of points', () {
      // The whole difference between this product and a school's average, and
      // the thing most often got wrong. A 5.0 in a 4-credit course and a 1.0
      // in a 1-credit course is not a 3.0.
      final gpa = Transcript.gpa([
        line(code: 'A', creditUnits: 4, points: 5),
        line(code: 'B', creditUnits: 1, points: 1),
      ]);
      expect(gpa, 4.2); // (5*4 + 1*1) / 5
    });

    test('a heavy fail costs more than a light one', () {
      // Otherwise a student passes a degree by doing well in the small
      // courses, which is exactly what credit weighting exists to prevent.
      final heavyFail = Transcript.gpa([
        line(code: 'BIG', creditUnits: 4, points: 0),
        line(code: 'SML', creditUnits: 1, points: 5),
      ]);
      final lightFail = Transcript.gpa([
        line(code: 'BIG', creditUnits: 4, points: 5),
        line(code: 'SML', creditUnits: 1, points: 0),
      ]);
      expect(heavyFail, lessThan(lightFail));
      expect(heavyFail, 1.0);
      expect(lightFail, 4.0);
    });

    test('an unmarked course is skipped, not counted as zero', () {
      // A course still being taught is not a fail, and treating it as one
      // would show every student a collapsing GPA mid-semester.
      final withPending = Transcript.gpa([
        line(code: 'A', creditUnits: 3, points: 5),
        (
          code: 'B',
          name: 'B',
          creditUnits: 3,
          attempt: 1,
          category: 'core',
          score: null,
          grade: '',
          points: null,
        ),
      ]);
      expect(withPending, 5.0);
    });

    test('nothing marked at all is zero rather than a crash', () {
      expect(Transcript.gpa(const []), 0);
    });
  });

  group('retakes', () {
    Transcript twoAttempts({required String rule}) => Transcript(
      studentName: 'Ada',
      registrationNo: '26/U/1',
      programme: 'BSC-CS',
      faculty: 'Science',
      yearOfStudy: 2,
      retakeRule: rule,
      semesters: {
        '2026/1': [line(code: 'CSC1101', creditUnits: 3, points: 0)],
        '2026/2': [
          line(code: 'CSC1101', creditUnits: 3, points: 4, attempt: 2),
        ],
      },
    );

    test('a retake is listed twice and counted once', () {
      // The classic bug here is averaging both attempts, which produces a
      // number matching neither the regulation nor what the student was told.
      final transcript = twoAttempts(rule: CampusDatabase.retakeBest);

      final listed = transcript.semesters.values
          .expand((lines) => lines)
          .where((l) => l.code == 'CSC1101');
      expect(listed, hasLength(2));
      expect(transcript.countedLines, hasLength(1));
    });

    test('best-attempt policy takes the better mark', () {
      final transcript = twoAttempts(rule: CampusDatabase.retakeBest);
      expect(transcript.cgpa, 4.0);
    });

    test('last-attempt policy takes the later sitting, better or not', () {
      // Some regulations cap a retake at the resit mark whichever way it went.
      final worse = Transcript(
        studentName: 'Ada',
        registrationNo: '26/U/1',
        programme: 'BSC-CS',
        faculty: 'Science',
        yearOfStudy: 2,
        retakeRule: CampusDatabase.retakeLast,
        semesters: {
          '2026/1': [line(code: 'CSC1101', creditUnits: 3, points: 5)],
          '2026/2': [
            line(code: 'CSC1101', creditUnits: 3, points: 2, attempt: 2),
          ],
        },
      );
      expect(worse.cgpa, 2.0);
      expect(worse.countedLines, hasLength(1));
    });

    test('credits are earned once, not twice', () {
      final transcript = twoAttempts(rule: CampusDatabase.retakeBest);
      expect(transcript.creditsEarned, 3);
    });

    test('a failed course earns no credits', () {
      final failed = Transcript(
        studentName: 'Ada',
        registrationNo: '26/U/1',
        programme: '',
        faculty: '',
        yearOfStudy: 1,
        retakeRule: CampusDatabase.retakeBest,
        semesters: {
          '2026/1': [
            line(code: 'A', creditUnits: 3, points: 4),
            line(code: 'B', creditUnits: 4, points: 0),
          ],
        },
      );
      expect(failed.creditsEarned, 3);
    });

    test('a policy that is neither best nor last is refused', () async {
      await expectLater(db.setRetakeRule('average'), throwsArgumentError);
    });
  });

  group('classification', () {
    Transcript withCgpa(double points) => Transcript(
      studentName: 'Ada',
      registrationNo: '26/U/1',
      programme: '',
      faculty: '',
      yearOfStudy: 3,
      retakeRule: CampusDatabase.retakeBest,
      semesters: {
        '2026/1': [line(code: 'A', creditUnits: 3, points: points)],
      },
    );

    test('reads out the class of degree from the CGPA', () {
      expect(withCgpa(4.5).classification, 'First Class');
      expect(withCgpa(4.0).classification, 'Second Class, Upper Division');
      expect(withCgpa(3.0).classification, 'Second Class, Lower Division');
      expect(withCgpa(2.0).classification, 'Pass');
      expect(withCgpa(1.0).classification, 'Not yet classified');
    });
  });

  group('structure', () {
    test('refuses a course with no credit units', () async {
      // A weightless course would appear on the transcript and count for
      // nothing in the GPA — a course nobody can fail.
      await expectLater(
        db.addCourse(code: 'CSC1101', name: 'Programming', creditUnits: 0),
        throwsArgumentError,
      );
    });

    test('refuses blank codes and names throughout', () async {
      await expectLater(db.addFaculty('  '), throwsArgumentError);
      await expectLater(db.addDepartment(1, ''), throwsArgumentError);
      await expectLater(
        db.addCourse(code: '  ', name: 'Programming'),
        throwsArgumentError,
      );
      await expectLater(
        db.addStudent(registrationNo: '', name: 'Ada'),
        throwsArgumentError,
      );
      await expectLater(
        db.addStudent(registrationNo: '26/U/1', name: ' '),
        throwsArgumentError,
      );
    });

    test('a programme lasts at least a year and cannot cost less than nothing',
        () async {
      final faculty = await db.addFaculty('Science');
      final department = await db.addDepartment(faculty, 'Computer Science');
      await expectLater(
        db.addProgramme(
          departmentId: department,
          code: 'X',
          name: 'X',
          years: 0,
        ),
        throwsArgumentError,
      );
      await expectLater(
        db.addProgramme(
          departmentId: department,
          code: 'X',
          name: 'X',
          feePerSemester: -1,
        ),
        throwsArgumentError,
      );
    });

    test('registration numbers are unique', () async {
      await db.addStudent(registrationNo: '26/U/1', name: 'Ada');
      await expectLater(
        db.addStudent(registrationNo: '26/U/1', name: 'Grace'),
        throwsA(isA<DatabaseException>()),
      );
    });
  });

  group('enrolment', () {
    Future<(int student, int course, int sem1, int sem2)> seed() async {
      final faculty = await db.addFaculty('Science');
      final department = await db.addDepartment(faculty, 'Computer Science');
      final programme = await db.addProgramme(
        departmentId: department,
        code: 'BSC-CS',
        name: 'BSc Computer Science',
        feePerSemester: 1500000,
      );
      final course = await db.addCourse(
        programmeId: programme,
        code: 'CSC1101',
        name: 'Structured Programming',
        creditUnits: 4,
      );
      final sem1 = await db.addSemester('2026/1', current: true);
      final sem2 = await db.addSemester('2026/2');
      final student = await db.addStudent(
        registrationNo: '26/U/1',
        name: 'Ada Byron',
        programmeId: programme,
      );
      return (student, course, sem1, sem2);
    }

    test('numbers the attempt itself rather than trusting a caller', () async {
      // Letting a caller pass it would eventually produce two "attempt 1" rows
      // and a transcript that cannot say which sitting came first.
      final (student, course, sem1, sem2) = await seed();

      await db.enrol(studentId: student, courseId: course, semesterId: sem1);
      await db.enrol(studentId: student, courseId: course, semesterId: sem2);

      final enrolments = await db.enrolmentsOf(student);
      expect(enrolments.map((e) => e['attempt']), [1, 2]);
    });

    test('refuses the same course twice in one semester', () async {
      final (student, course, sem1, _) = await seed();
      await db.enrol(studentId: student, courseId: course, semesterId: sem1);
      await expectLater(
        db.enrol(studentId: student, courseId: course, semesterId: sem1),
        throwsArgumentError,
      );
    });

    test('refuses an impossible score', () async {
      final (student, course, sem1, _) = await seed();
      final id = await db.enrol(
        studentId: student,
        courseId: course,
        semesterId: sem1,
      );
      await expectLater(db.recordScore(id, 101), throwsArgumentError);
      await expectLater(db.recordScore(id, -1), throwsArgumentError);

      // Null is fine: it means "not marked yet", which is a real state.
      await db.recordScore(id, null);
    });

    test('a transcript comes out in the order things were sat', () async {
      final (student, course, sem1, sem2) = await seed();
      final first = await db.enrol(
        studentId: student,
        courseId: course,
        semesterId: sem1,
      );
      final second = await db.enrol(
        studentId: student,
        courseId: course,
        semesterId: sem2,
      );
      await db.recordScore(first, 45);
      await db.recordScore(second, 72);

      final transcript = (await db.transcriptFor(student))!;
      expect(transcript.semesters.keys.toList(), ['2026/1', '2026/2']);
      // 45 is an E, worth **1.5** on Makerere's scale — the shipped default
      // had it at 1.0, which is what this line used to assert. 72 is a B
      // (4.0). Best-attempt is the default retake rule.
      expect(transcript.gpaFor('2026/1'), 1.5);
      expect(transcript.gpaFor('2026/2'), 4.0);
      expect(transcript.cgpa, 4.0);
      expect(transcript.creditsEarned, 4);
    });

    test('a student with nothing sat has an empty transcript, not none',
        () async {
      final (student, _, _, _) = await seed();
      final transcript = await db.transcriptFor(student);
      expect(transcript, isNotNull);
      expect(transcript!.semesters, isEmpty);
      expect(transcript.cgpa, 0);
    });
  });

  group('fees', () {
    test('are outstanding per semester, not as a running total', () async {
      // How a bursar is actually asked the question: cleared for *this*
      // semester, or not.
      final faculty = await db.addFaculty('Science');
      final department = await db.addDepartment(faculty, 'Computer Science');
      final programme = await db.addProgramme(
        departmentId: department,
        code: 'BSC-CS',
        name: 'BSc Computer Science',
        feePerSemester: 1500000,
      );
      final sem1 = await db.addSemester('2026/1', current: true);
      final sem2 = await db.addSemester('2026/2');
      final student = await db.addStudent(
        registrationNo: '26/U/1',
        name: 'Ada',
        programmeId: programme,
      );

      expect(await db.outstandingFor(student, sem1), 1500000);

      await db.takeFees(
        studentId: student,
        semesterId: sem1,
        amount: 1500000,
        method: 'bank',
        operator: 'bursar',
      );

      expect(await db.outstandingFor(student, sem1), 0);
      // Clearing one semester does not clear the next.
      expect(await db.outstandingFor(student, sem2), 1500000);
    });

    test('post to the books, balanced', () async {
      final faculty = await db.addFaculty('Science');
      final department = await db.addDepartment(faculty, 'CS');
      final programme = await db.addProgramme(
        departmentId: department,
        code: 'BSC-CS',
        name: 'BSc',
        feePerSemester: 1000000,
      );
      final sem = await db.addSemester('2026/1', current: true);
      final student = await db.addStudent(
        registrationNo: '26/U/1',
        name: 'Ada',
        programmeId: programme,
      );

      await db.takeFees(
        studentId: student,
        semesterId: sem,
        amount: 400000,
        method: 'mobile',
        operator: 'bursar',
      );

      final trial = await Ledger.trialBalance();
      final debits = trial.fold<double>(0, (sum, b) => sum + b.debit);
      final credits = trial.fold<double>(0, (sum, b) => sum + b.credit);
      expect((debits - credits).abs() < 0.01, isTrue);
      expect(
        trial.firstWhere((b) => b.code == Ledger.salesRevenue).credit,
        closeTo(400000, 0.01),
      );
    });

    test('refuses a payment of nothing', () async {
      final sem = await db.addSemester('2026/1', current: true);
      final student = await db.addStudent(
        registrationNo: '26/U/1',
        name: 'Ada',
      );
      await expectLater(
        db.takeFees(
          studentId: student,
          semesterId: sem,
          amount: 0,
          method: 'cash',
          operator: 'bursar',
        ),
        throwsArgumentError,
      );
    });
  });

  group('grading policy', () {
    test('grade points come from the bands, and the letter is the label', ()
        async {
      final policy = await db.policy();
      expect(policy.gradeFor(85), 'A');
      expect(policy.pointsFor(85), 5.0);
      expect(policy.gradeFor(72), 'B');
      expect(policy.pointsFor(72), 4.0);
      expect(policy.gradeFor(10), 'F');
      expect(policy.pointsFor(10), 0.0);
    });

    test('defaults to counting the best attempt', () async {
      expect((await db.policy()).retakeRule, CampusDatabase.retakeBest);
      await db.setRetakeRule(CampusDatabase.retakeLast);
      expect((await db.policy()).retakeRule, CampusDatabase.retakeLast);
    });
  });


  // ------------------------------------------------------------------------
  group('assessment split', () {
    test('seeds coursework and an examination inside the regulation',
        () async {
      final components = await db.components();
      final coursework = components.where((c) => c.isCoursework).toList();
      final exam = components.where((c) => !c.isCoursework).toList();

      // The regulation wants at least one test and one take-home assignment,
      // or two tests. One coursework row would not satisfy it.
      expect(coursework, hasLength(2));
      expect(
        coursework.fold<double>(0, (sum, c) => sum + c.weight),
        inInclusiveRange(30, 40),
      );
      expect(exam.single.weight, lessThanOrEqualTo(70));
      expect(
        components.fold<double>(0, (sum, c) => sum + c.weight),
        100.0,
      );
    });

    test('refuses coursework outside 30 to 40 per cent', () async {
      final components = await db.components();
      await expectLater(
        db.setComponents([
          components[0].copyWith(weight: 30),
          components[1].copyWith(weight: 30),
          components[2].copyWith(weight: 40),
        ]),
        throwsArgumentError,
      );
    });

    test('refuses an examination above 70 per cent', () async {
      final components = await db.components();
      await expectLater(
        db.setComponents([
          components[0].copyWith(weight: 10),
          components[1].copyWith(weight: 10),
          components[2].copyWith(weight: 80),
        ]),
        throwsArgumentError,
      );
    });

    test('refuses a split that does not add to 100', () async {
      final components = await db.components();
      // 30 coursework and 60 exam is legal on each rule separately and
      // nonsense together — marks out of 90.
      await expectLater(
        db.setComponents([
          components[0].copyWith(weight: 15),
          components[1].copyWith(weight: 15),
          components[2].copyWith(weight: 60),
        ]),
        throwsArgumentError,
      );
    });

    test('accepts 30 / 70, which is the other legal split', () async {
      final components = await db.components();
      await db.setComponents([
        components[0].copyWith(weight: 15),
        components[1].copyWith(weight: 15),
        components[2].copyWith(weight: 70),
      ]);
      final after = await db.components();
      expect(after.map((c) => c.weight), [15.0, 15.0, 70.0]);
    });
  });

  // ------------------------------------------------------------------------
  group('component marks', () {
    Future<(int enrolment, List<AssessmentComponent> components)> sit() async {
      final (student, course, sem1, _) = await campusSeed(db);
      final enrolment = await db.enrol(
        studentId: student,
        courseId: course,
        semesterId: sem1,
      );
      return (enrolment, await db.components());
    }

    test('a total is the weighted combination of its parts', () async {
      final (enrolment, components) = await sit();
      // 20 + 20 + 60. Test 80, Assignment 70, Exam 50:
      // (80*20 + 70*20 + 50*60) / 100 = 60.0
      for (final (component, score) in [
        (components[0], 80.0),
        (components[1], 70.0),
        (components[2], 50.0),
      ]) {
        await db.recordComponentScore(
          enrolmentId: enrolment,
          componentId: component.id,
          score: score,
        );
      }
      final scores = await db.componentScoresFor(enrolment);
      expect(scores, hasLength(3));
      expect(
        CampusDatabase.weightedTotal(components, scores),
        60.0,
      );
    });

    test('an unmarked examination is missing, not zero', () async {
      final (enrolment, components) = await sit();
      await db.recordComponentScore(
        enrolmentId: enrolment,
        componentId: components[0].id,
        score: 80,
      );
      await db.recordComponentScore(
        enrolmentId: enrolment,
        componentId: components[1].id,
        score: 70,
      );

      // Coursework in, exam not sat yet. 75, not 30 — a student is not
      // failing because the examination has not been marked.
      final scores = await db.componentScoresFor(enrolment);
      expect(CampusDatabase.weightedTotal(components, scores), 75.0);
    });

    test('nothing entered at all is null rather than zero', () async {
      final (_, components) = await sit();
      expect(CampusDatabase.weightedTotal(components, const {}), isNull);
    });

    test('changing the weights moves the totals already recorded', () async {
      final (enrolment, components) = await sit();
      for (final (component, score) in [
        (components[0], 90.0),
        (components[1], 90.0),
        (components[2], 40.0),
      ]) {
        await db.recordComponentScore(
          enrolmentId: enrolment,
          componentId: component.id,
          score: score,
        );
      }
      // 40/60: (90*20 + 90*20 + 40*60) / 100 = 60.0
      var rows = await db.enrolmentsOf(1);
      expect((rows.single['score'] as num).toDouble(), 60.0);

      // Move to 30/70 and the same marks are worth less, because the exam
      // now counts for more and this student sat it badly.
      await db.setComponents([
        components[0].copyWith(weight: 15),
        components[1].copyWith(weight: 15),
        components[2].copyWith(weight: 70),
      ]);
      rows = await db.enrolmentsOf(1);
      expect((rows.single['score'] as num).toDouble(), 55.0);

      // And the marks themselves survived the re-weighting. Replacing the
      // component rows instead of updating them would have cascaded them
      // away, and the total above would have gone null rather than moving.
      expect(await db.componentScoresFor(enrolment), hasLength(3));
    });
  });

  // ------------------------------------------------------------------------
  group('semester load', () {
    test('refuses a load above the maximum', () async {
      final (student, _, sem1, _) = await campusSeed(db);
      final programme = (await db.programmes()).single['id'] as int;

      // 28 credit units is the ceiling. Ten three-credit courses is 30.
      for (var i = 0; i < 10; i++) {
        final course = await db.addCourse(
          programmeId: programme,
          code: 'FILL$i',
          name: 'Filler $i',
          creditUnits: 3,
        );
        if (i < 9) {
          await db.enrol(
            studentId: student,
            courseId: course,
            semesterId: sem1,
          );
        } else {
          await expectLater(
            db.enrol(studentId: student, courseId: course, semesterId: sem1),
            throwsArgumentError,
          );
        }
      }
      expect(await db.loadFor(student, sem1), 27);
    });

    test('an audited course does not count toward the load', () async {
      final (student, _, sem1, _) = await campusSeed(db);
      final programme = (await db.programmes()).single['id'] as int;
      final audited = await db.addCourse(
        programmeId: programme,
        code: 'AUD1',
        name: 'German for Scientists',
        creditUnits: 3,
        category: 'audited',
      );
      await db.enrol(studentId: student, courseId: audited, semesterId: sem1);
      expect(await db.loadFor(student, sem1), 0);
    });

    test('the load policy cannot be set upside down', () async {
      await expectLater(
        db.setLoadPolicy(normalLoadMin: 25, normalLoadMax: 20),
        throwsArgumentError,
      );
      await expectLater(
        db.setLoadPolicy(normalLoadMax: 30, maxLoad: 28),
        throwsArgumentError,
      );
    });
  });

  // ------------------------------------------------------------------------
  group('retakes and progression', () {
    /// Sits [scores] on a fresh course, one per semester, and returns the
    /// student and the semesters used.
    Future<(int student, List<int> semesters)> failing(
      List<double> scores,
    ) async {
      final (student, course, sem1, sem2) = await campusSeed(db);
      final semesters = [sem1, sem2];
      for (var i = 2; i < scores.length; i++) {
        semesters.add(await db.addSemester('2027/${i - 1}'));
      }
      for (var i = 0; i < scores.length; i++) {
        final enrolment = await db.enrol(
          studentId: student,
          courseId: course,
          semesterId: semesters[i],
        );
        await db.recordScore(enrolment, scores[i]);
      }
      return (student, semesters);
    }

    test('a first failure is carried, with nothing else said', () async {
      final (student, _) = await failing([42]);
      final standing = await db.retakeStandingFor(student);
      expect(standing.outstanding, hasLength(1));
      expect(standing.warnings, isEmpty);
      expect(standing.discontinuing, isEmpty);
    });

    test('a second failure of the same course is a warning', () async {
      final (student, _) = await failing([42, 48]);
      final standing = await db.retakeStandingFor(student);
      expect(standing.warnings, hasLength(1));
      expect(standing.discontinuing, isEmpty);
    });

    test('a third failure discontinues, and says which course', () async {
      final (student, semesters) = await failing([42, 48, 40]);
      final standing = await db.retakeStandingFor(student);
      expect(standing.discontinuing, hasLength(1));

      final progression = await db.progressionFor(
        studentId: student,
        semesterId: semesters.last,
      );
      expect(progression.isDiscontinued, isTrue);
      expect(progression.reason, contains('third attempt'));
      expect(progression.reason, contains('CSC1101'));
    });

    test('a fourth sitting is refused rather than registered', () async {
      final (student, semesters) = await failing([42, 48, 40]);
      final course = (await db.courses()).first['id'] as int;
      final another = await db.addSemester('2028/1');
      expect(semesters, hasLength(3));
      await expectLater(
        db.enrol(studentId: student, courseId: course, semesterId: another),
        throwsArgumentError,
      );
    });

    test('passing the retake clears the carry', () async {
      final (student, _) = await failing([42, 65]);
      final standing = await db.retakeStandingFor(student);
      // Failed once, passed on the retake. Nothing is being carried, and
      // there is no warning — one failure is not two.
      expect(standing.outstanding, isEmpty);
      expect(standing.warnings, isEmpty);
    });

    test('an unmarked attempt is not a failure', () async {
      final (student, course, sem1, _) = await campusSeed(db);
      await db.enrol(studentId: student, courseId: course, semesterId: sem1);
      final standing = await db.retakeStandingFor(student);
      expect(standing.outstanding, isEmpty);
    });

    test('a sixth retake in one semester is refused', () async {
      final (student, _, sem1, sem2) = await campusSeed(db);
      final programme = (await db.programmes()).single['id'] as int;

      // Six courses failed in the first semester.
      final failed = <int>[];
      for (var i = 0; i < 6; i++) {
        final course = await db.addCourse(
          programmeId: programme,
          code: 'FAIL$i',
          name: 'Failed course $i',
          creditUnits: 1,
        );
        failed.add(course);
        final enrolment = await db.enrol(
          studentId: student,
          courseId: course,
          semesterId: sem1,
        );
        await db.recordScore(enrolment, 30);
      }
      final standing = await db.retakeStandingFor(student);
      expect(standing.outstanding, hasLength(6));

      // Five retakes register. The sixth does not: the cap is on how many
      // are sat *at a time*, so this one waits for the semester after.
      for (var i = 0; i < 5; i++) {
        await db.enrol(
          studentId: student,
          courseId: failed[i],
          semesterId: sem2,
        );
      }
      expect(
        await db.retakesRegistered(studentId: student, semesterId: sem2),
        5,
      );
      await expectLater(
        db.enrol(studentId: student, courseId: failed[5], semesterId: sem2),
        throwsArgumentError,
      );

      // And it is a cap per semester, not a permanent bar — the next one
      // takes it.
      final sem3 = await db.addSemester('2027/1');
      await db.enrol(
        studentId: student,
        courseId: failed[5],
        semesterId: sem3,
      );
    });

    test('a healthy CGPA with one failure is not probation', () async {
      final (student, course, sem1, sem2) = await campusSeed(db);
      final programme = (await db.programmes()).single['id'] as int;
      final strong = await db.addCourse(
        programmeId: programme,
        code: 'CSC1102',
        name: 'Discrete Mathematics',
        creditUnits: 4,
      );

      final failed = await db.enrol(
        studentId: student,
        courseId: course,
        semesterId: sem1,
      );
      final passed = await db.enrol(
        studentId: student,
        courseId: strong,
        semesterId: sem1,
      );
      await db.recordScore(failed, 44);
      await db.recordScore(passed, 88);
      expect(sem2, greaterThan(0));

      final progression = await db.progressionFor(
        studentId: student,
        semesterId: sem1,
      );
      // (1.0*4 + 5.0*4) / 8 = 3.0. Well above 2.0, so not probation — but
      // they are carrying a retake and the status says exactly that.
      expect(progression.cgpa, 3.0);
      expect(progression.status, CampusDatabase.statusRetake);
      expect(progression.outstandingRetakes, 1);
    });

    test('a CGPA below 2.0 is probationary progress', () async {
      final (student, course, sem1, _) = await campusSeed(db);
      final enrolment = await db.enrol(
        studentId: student,
        courseId: course,
        semesterId: sem1,
      );
      await db.recordScore(enrolment, 46);

      final progression = await db.progressionFor(
        studentId: student,
        semesterId: sem1,
      );
      expect(progression.status, CampusDatabase.statusProbation);
      expect(progression.reason, contains('below 2.0'));
    });

    test('three consecutive probations discontinues', () async {
      final (student, _, sem1, sem2) = await campusSeed(db);
      final programme = (await db.programmes()).single['id'] as int;
      final sem3 = await db.addSemester('2027/1');

      for (final (i, semester) in [sem1, sem2, sem3].indexed) {
        final course = await db.addCourse(
          programmeId: programme,
          code: 'WEAK$i',
          name: 'Weak $i',
          creditUnits: 3,
        );
        final enrolment = await db.enrol(
          studentId: student,
          courseId: course,
          semesterId: semester,
        );
        // 46 is an E: 1.5 points. Three of them keeps the CGPA under 2.0
        // without ever failing the same course twice.
        await db.recordScore(enrolment, 46);
      }

      final progression = await db.progressionFor(
        studentId: student,
        semesterId: sem3,
      );
      expect(progression.isDiscontinued, isTrue);
      expect(progression.reason, contains('consecutive'));
    });

    test('passing everything is normal progress', () async {
      final (student, course, sem1, _) = await campusSeed(db);
      final enrolment = await db.enrol(
        studentId: student,
        courseId: course,
        semesterId: sem1,
      );
      await db.recordScore(enrolment, 72);

      final progression = await db.progressionFor(
        studentId: student,
        semesterId: sem1,
      );
      expect(progression.isNormal, isTrue);
      expect(progression.reason, 'Passed every course registered for');
    });
  });

  // ------------------------------------------------------------------------
  group('award levels', () {
    Future<Transcript> graduate(String awardLevel) async {
      final faculty = await db.addFaculty('Graduate School');
      final department = await db.addDepartment(faculty, 'Computing');
      final programme = await db.addProgramme(
        departmentId: department,
        code: 'PG1',
        name: 'A postgraduate programme',
        awardLevel: awardLevel,
      );
      final course = await db.addCourse(
        programmeId: programme,
        code: 'PG1101',
        name: 'Research Methods',
        creditUnits: 4,
      );
      final semester = await db.addSemester('2026/1', current: true);
      final student = await db.addStudent(
        registrationNo: '26/X/1',
        name: 'A graduate student',
        programmeId: programme,
      );
      final enrolment = await db.enrol(
        studentId: student,
        courseId: course,
        semesterId: semester,
      );
      // A mark that would be a comfortable First on a bachelors.
      await db.recordScore(enrolment, 92);
      return (await db.transcriptFor(student))!;
    }

    test('a course below the pass mark earns no credit', () async {
      final (student, course, sem1, _) = await campusSeed(db);
      final programme = (await db.programmes()).single['id'] as int;
      final nearly = await db.addCourse(
        programmeId: programme,
        code: 'CSC1199',
        name: 'Nearly Passed',
        creditUnits: 3,
      );

      final passed = await db.enrol(
        studentId: student,
        courseId: course,
        semesterId: sem1,
      );
      final failed = await db.enrol(
        studentId: student,
        courseId: nearly,
        semesterId: sem1,
      );
      await db.recordScore(passed, 72);
      // 49 is an E. It scores 1.5 points and drags the GPA down, and it
      // earns no credit — a credit is earned at 50, grade D. Counting any
      // non-zero grade point as earned inflates the total a graduation
      // board checks.
      await db.recordScore(failed, 49);

      final transcript = (await db.transcriptFor(student))!;
      expect(transcript.creditsEarned, 4);
      // The failed course is still in the CGPA, which is the whole point of
      // the distinction: (4.0*4 + 1.5*3) / 7 = 2.93.
      expect(transcript.cgpa, 2.93);
    });

    test('a bachelors is classified', () async {
      final transcript = await graduate(CampusDatabase.awardBachelors);
      expect(transcript.cgpa, 5.0);
      expect(transcript.isClassified, isTrue);
      expect(transcript.classification, 'First Class');
    });

    test('a masters is not classified, and the transcript says why', () async {
      // This was a real bug. The classification getter answered for every
      // level, so a Masters transcript printed "First Class" — a distinction
      // the regulation does not grant.
      final transcript = await graduate(CampusDatabase.awardMasters);
      expect(transcript.cgpa, 5.0);
      expect(transcript.isClassified, isFalse);
      expect(transcript.classification, isNull);
      expect(transcript.classificationLine, 'Masters awards are not classified');
    });

    test('a PhD is not classified either', () async {
      final transcript = await graduate(CampusDatabase.awardPhd);
      expect(transcript.classification, isNull);
      expect(transcript.classificationLine, contains('not classified'));
    });

    test('an unknown award level is refused', () async {
      final faculty = await db.addFaculty('Science');
      final department = await db.addDepartment(faculty, 'Computing');
      await expectLater(
        db.addProgramme(
          departmentId: department,
          code: 'X',
          name: 'X',
          awardLevel: 'honorary',
        ),
        throwsArgumentError,
      );
    });
  });

  // ------------------------------------------------------------------------
  group('intakes and study modes', () {
    test('an intake is a row the university names', () async {
      // Makerere runs one intake a year, in August. Uganda Christian runs
      // three, called Advent, Easter and Trinity. Neither shape can be
      // hardcoded, so both have to be expressible.
      expect((await db.intakes()).single['name'], 'August');

      await db.addIntake('Advent', sortKey: 'a');
      await db.addIntake('Easter', sortKey: 'b');
      await db.addIntake('Trinity', sortKey: 'c', current: true);
      expect(await db.intakes(), hasLength(4));
      expect((await db.currentIntake())!['name'], 'Trinity');
    });

    test('a student joins an intake and a mode', () async {
      final intake = await db.addIntake('May', sortKey: 'm', current: true);
      final student = await db.addStudent(
        registrationNo: '26/E/1',
        name: 'An evening student',
        studyMode: CampusDatabase.modeEvening,
      );
      final rows = await db.students();
      final row = rows.firstWhere((r) => r['id'] == student);
      expect(row['intake_id'], intake);
      expect(row['intake'], 'May');
      expect(row['study_mode'], CampusDatabase.modeEvening);
    });

    test('the same programme runs across several modes at once', () async {
      await db.addStudent(
        registrationNo: '26/D/1',
        name: 'Day',
        studyMode: CampusDatabase.modeDay,
      );
      await db.addStudent(
        registrationNo: '26/W/1',
        name: 'Weekend',
        studyMode: CampusDatabase.modeWeekend,
      );
      await db.addStudent(
        registrationNo: '26/X/1',
        name: 'Distance',
        studyMode: CampusDatabase.modeDistance,
      );
      final modes = (await db.students()).map((r) => r['study_mode']).toSet();
      expect(modes, {'day', 'weekend', 'distance'});
    });

    test('an unknown study mode is refused', () async {
      await expectLater(
        db.addStudent(
          registrationNo: '26/Z/1',
          name: 'Z',
          studyMode: 'correspondence',
        ),
        throwsArgumentError,
      );
    });
  });

  // ------------------------------------------------------------------------
  group('photographs', () {
    test('a student can be given a photograph, and have it taken away',
        () async {
      // Optional throughout, and blank is the normal case: a campus that
      // photographs nobody must work exactly as it does now.
      final id = await db.addStudent(registrationNo: 'REG001', name: 'Grace Nakato');
      expect((await db.students()).single['photo_path'], isNull);

      await db.setStudentPhoto(id, '/photos/student_$id.png');
      expect((await db.students()).single['photo_path'], '/photos/student_$id.png');

      await db.setStudentPhoto(id, null);
      expect((await db.students()).single['photo_path'], isNull);
    });

    test('the fees desk gets the photograph in the list it searches', () async {
      // Or every row on the desk would need a second query to draw one tile.
      final id = await db.addStudent(registrationNo: 'REG001', name: 'Grace Nakato');
      await db.setStudentPhoto(id, '/photos/student_$id.png');
      expect((await db.students(query: 'Grace')).single['photo_path'],
          '/photos/student_$id.png');
    });

    test('a v2 campus gains photographs without losing its register',
        () async {
      final id = await db.addStudent(
        registrationNo: 'REG001',
        name: 'Grace Nakato',
        phone: '0771111111',
      );

      final raw = await db.db;
      await raw.execute('ALTER TABLE students DROP COLUMN photo_path');
      await raw.execute('PRAGMA user_version = 2');
      await db.close();

      // Reopening runs the migration for real.
      final back = (await db.students()).single;
      expect(back['name'], 'Grace Nakato',
          reason: 'the register that existed before the upgrade must survive');
      expect(back['phone'], '0771111111');
      expect(back['photo_path'], isNull);

      await db.setStudentPhoto(id, '/photos/student_$id.png');
      expect((await db.students()).single['photo_path'], '/photos/student_$id.png');
    });
  });

  group('grade scale', () {
    test('is the published Makerere scale, A+ to F', () async {
      final policy = await db.policy();
      expect(policy.bands.map((b) => b.name), [
        'A+', 'A', 'B+', 'B', 'C+', 'C', 'D+', 'D', 'E', 'E-', 'F',
      ]);
      // A+ and A are both worth 5.0 — the scale tops out, and only the
      // letter distinguishes 95 from 85.
      expect(policy.pointsFor(95), 5.0);
      expect(policy.pointsFor(85), 5.0);
      expect(policy.gradeFor(95), 'A+');
      expect(policy.gradeFor(85), 'A');
      // The pass mark is 50, grade D.
      expect(policy.gradeFor(50), 'D');
      expect(policy.pointsFor(50), 2.0);
      expect(policy.gradeFor(49), 'E');
      expect(policy.pointsFor(49), 1.5);
      expect(policy.gradeFor(42), 'E-');
      expect(policy.pointsFor(42), 1.0);
      expect(policy.gradeFor(39), 'F');
    });

    test('carries the interpretation the regulation prints beside it',
        () async {
      final policy = await db.policy();
      expect(policy.interpretationFor(52), 'Marginal pass');
      expect(policy.interpretationFor(47), 'Marginal fail');
      expect(policy.interpretationFor(42), 'Clear fail');
      expect(policy.interpretationFor(10), 'Bad fail');
    });
  });

  // ------------------------------------------------------------------------
  group('schema migration to v2', () {
    test('a v1 university keeps its results and gains the regulations',
        () async {
      final path = '${tmp.path}/legacy_v1.db';
      final legacy = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (d, _) async {
            await PosCoreSchema.create(d, productSalt: 'campus_manager');
            await d.execute(
              'CREATE TABLE faculties('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'name TEXT NOT NULL UNIQUE)',
            );
            await d.execute(
              'CREATE TABLE departments('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'faculty_id INTEGER NOT NULL REFERENCES faculties(id),'
              'name TEXT NOT NULL)',
            );
            await d.execute(
              'CREATE TABLE programmes('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'department_id INTEGER NOT NULL REFERENCES departments(id),'
              'code TEXT NOT NULL UNIQUE,'
              'name TEXT NOT NULL,'
              'years INTEGER NOT NULL DEFAULT 3,'
              'fee_per_semester REAL NOT NULL DEFAULT 0)',
            );
            await d.execute(
              'CREATE TABLE courses('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'programme_id INTEGER REFERENCES programmes(id),'
              'code TEXT NOT NULL UNIQUE,'
              'name TEXT NOT NULL,'
              'credit_units INTEGER NOT NULL DEFAULT 3,'
              'year_of_study INTEGER NOT NULL DEFAULT 1)',
            );
            await d.execute(
              'CREATE TABLE semesters('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'name TEXT NOT NULL UNIQUE,'
              'sort_key TEXT NOT NULL,'
              'current INTEGER NOT NULL DEFAULT 0)',
            );
            await d.execute(
              'CREATE TABLE students('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'registration_no TEXT NOT NULL UNIQUE,'
              'name TEXT NOT NULL,'
              "phone TEXT NOT NULL DEFAULT '',"
              "email TEXT NOT NULL DEFAULT '',"
              'programme_id INTEGER REFERENCES programmes(id),'
              'year_of_study INTEGER NOT NULL DEFAULT 1,'
              'active INTEGER NOT NULL DEFAULT 1,'
              'created_at TEXT NOT NULL)',
            );
            await d.execute(
              'CREATE TABLE enrolments('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'student_id INTEGER NOT NULL REFERENCES students(id),'
              'course_id INTEGER NOT NULL REFERENCES courses(id),'
              'semester_id INTEGER NOT NULL REFERENCES semesters(id),'
              'attempt INTEGER NOT NULL DEFAULT 1,'
              'score REAL,'
              'enrolled_at TEXT NOT NULL,'
              'UNIQUE(student_id, course_id, semester_id))',
            );
            await d.execute(
              'CREATE TABLE fee_payments('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'student_id INTEGER NOT NULL REFERENCES students(id),'
              'semester_id INTEGER REFERENCES semesters(id),'
              'receipt_no TEXT NOT NULL,'
              'amount REAL NOT NULL,'
              'method TEXT NOT NULL,'
              'operator TEXT NOT NULL,'
              'at TEXT NOT NULL)',
            );
            await d.execute(
              'CREATE TABLE grade_bands('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'name TEXT NOT NULL,'
              'min_score REAL NOT NULL,'
              'points REAL NOT NULL,'
              'sort_order INTEGER NOT NULL DEFAULT 0)',
            );
            await d.execute(
              'CREATE TABLE policy('
              'id INTEGER PRIMARY KEY CHECK(id = 1),'
              "retake_rule TEXT NOT NULL DEFAULT 'best',"
              'pass_mark REAL NOT NULL DEFAULT 50)',
            );

            await d.insert('policy', {'id': 1, 'retake_rule': 'best'});
            // The nine bands v1 shipped: no A+, no E-, E at 1.0.
            const old = [
              ('A', 80.0, 5.0), ('B+', 75.0, 4.5), ('B', 70.0, 4.0),
              ('C+', 65.0, 3.5), ('C', 60.0, 3.0), ('D+', 55.0, 2.5),
              ('D', 50.0, 2.0), ('E', 45.0, 1.0), ('F', 0.0, 0.0),
            ];
            for (var i = 0; i < old.length; i++) {
              await d.insert('grade_bands', {
                'name': old[i].$1,
                'min_score': old[i].$2,
                'points': old[i].$3,
                'sort_order': i,
              });
            }

            await d.insert('faculties', {'name': 'Science'});
            await d.insert('departments', {'faculty_id': 1, 'name': 'CS'});
            await d.insert('programmes', {
              'department_id': 1,
              'code': 'BSC-CS',
              'name': 'BSc Computer Science',
            });
            await d.insert('courses', {
              'programme_id': 1,
              'code': 'CSC1101',
              'name': 'Structured Programming',
              'credit_units': 4,
            });
            await d.insert('semesters', {
              'name': '2026/1',
              'sort_key': '2026/1',
              'current': 1,
            });
            await d.insert('students', {
              'registration_no': '25/U/1',
              'name': 'Ada Byron',
              'programme_id': 1,
              'active': 1,
              'created_at': DateTime.now().toIso8601String(),
            });
            await d.insert('enrolments', {
              'student_id': 1,
              'course_id': 1,
              'semester_id': 1,
              'attempt': 1,
              'score': 72,
              'enrolled_at': DateTime.now().toIso8601String(),
            });
          },
        ),
      );
      await legacy.close();

      CampusDatabase.debugDatabasePath = path;

      // A semester of results is a student's academic record. Losing a row of
      // it would be silent and unrecoverable.
      final transcript = (await db.transcriptFor(1))!;
      expect(transcript.semesters['2026/1'], hasLength(1));
      expect(transcript.cgpa, 4.0);

      // The regulations arrive with sensible defaults rather than zeroes.
      final policy = await db.policy();
      expect(policy.maxRetakes, 5);
      expect(policy.maxLoad, 28);
      expect(policy.probationCgpa, 2.0);
      expect(await db.components(), hasLength(3));
      expect(await db.intakes(), hasLength(1));

      // An unedited scale is corrected to the published one.
      expect(policy.bands.first.name, 'A+');
      expect(policy.pointsFor(47), 1.5);

      // Existing rows take the new columns' defaults, so an upgraded
      // university reads as bachelors on day mode rather than as null.
      expect(transcript.awardLevel, CampusDatabase.awardBachelors);
      expect(transcript.isClassified, isTrue);
      expect((await db.students()).single['study_mode'], 'day');
    });

    test('a scale the university edited is left alone', () async {
      final path = '${tmp.path}/edited_v1.db';
      final legacy = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (d, _) async {
            await PosCoreSchema.create(d, productSalt: 'campus_manager');
            await d.execute(
              'CREATE TABLE faculties('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'name TEXT NOT NULL UNIQUE)',
            );
            await d.execute(
              'CREATE TABLE departments('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'faculty_id INTEGER NOT NULL,'
              'name TEXT NOT NULL)',
            );
            await d.execute(
              'CREATE TABLE programmes('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'department_id INTEGER NOT NULL,'
              'code TEXT NOT NULL UNIQUE,'
              'name TEXT NOT NULL,'
              'years INTEGER NOT NULL DEFAULT 3,'
              'fee_per_semester REAL NOT NULL DEFAULT 0)',
            );
            await d.execute(
              'CREATE TABLE courses('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'programme_id INTEGER,'
              'code TEXT NOT NULL UNIQUE,'
              'name TEXT NOT NULL,'
              'credit_units INTEGER NOT NULL DEFAULT 3,'
              'year_of_study INTEGER NOT NULL DEFAULT 1)',
            );
            await d.execute(
              'CREATE TABLE semesters('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'name TEXT NOT NULL UNIQUE,'
              'sort_key TEXT NOT NULL,'
              'current INTEGER NOT NULL DEFAULT 0)',
            );
            await d.execute(
              'CREATE TABLE students('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'registration_no TEXT NOT NULL UNIQUE,'
              'name TEXT NOT NULL,'
              "phone TEXT NOT NULL DEFAULT '',"
              "email TEXT NOT NULL DEFAULT '',"
              'programme_id INTEGER,'
              'year_of_study INTEGER NOT NULL DEFAULT 1,'
              'active INTEGER NOT NULL DEFAULT 1,'
              'created_at TEXT NOT NULL)',
            );
            await d.execute(
              'CREATE TABLE enrolments('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'student_id INTEGER NOT NULL,'
              'course_id INTEGER NOT NULL,'
              'semester_id INTEGER NOT NULL,'
              'attempt INTEGER NOT NULL DEFAULT 1,'
              'score REAL,'
              'enrolled_at TEXT NOT NULL,'
              'UNIQUE(student_id, course_id, semester_id))',
            );
            await d.execute(
              'CREATE TABLE fee_payments('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'student_id INTEGER NOT NULL,'
              'semester_id INTEGER,'
              'receipt_no TEXT NOT NULL,'
              'amount REAL NOT NULL,'
              'method TEXT NOT NULL,'
              'operator TEXT NOT NULL,'
              'at TEXT NOT NULL)',
            );
            await d.execute(
              'CREATE TABLE grade_bands('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'name TEXT NOT NULL,'
              'min_score REAL NOT NULL,'
              'points REAL NOT NULL,'
              'sort_order INTEGER NOT NULL DEFAULT 0)',
            );
            await d.execute(
              'CREATE TABLE policy('
              'id INTEGER PRIMARY KEY CHECK(id = 1),'
              "retake_rule TEXT NOT NULL DEFAULT 'best',"
              'pass_mark REAL NOT NULL DEFAULT 50)',
            );
            await d.insert('policy', {'id': 1, 'retake_rule': 'best'});
            // A university that grades on four bands of its own.
            const mine = [
              ('Distinction', 70.0, 5.0),
              ('Credit', 60.0, 4.0),
              ('Pass', 50.0, 3.0),
              ('Fail', 0.0, 0.0),
            ];
            for (var i = 0; i < mine.length; i++) {
              await d.insert('grade_bands', {
                'name': mine[i].$1,
                'min_score': mine[i].$2,
                'points': mine[i].$3,
                'sort_order': i,
              });
            }
          },
        ),
      );
      await legacy.close();

      CampusDatabase.debugDatabasePath = path;

      // A university that set its own bands has made a decision. A migration
      // correcting the shipped default must not overrule it.
      final policy = await db.policy();
      expect(policy.bands.map((b) => b.name), [
        'Distinction',
        'Credit',
        'Pass',
        'Fail',
      ]);
    });
  });

  group('core schema', () {
    test('the first manager can sign in with this product salt', () async {
      final d = await db.db;
      final rows = await d.query('staff');
      expect(rows, hasLength(1));
      expect(
        rows.first['password_hash'],
        PosCoreSchema.hashPassword(CampusDatabase.productSalt, 'manager'),
      );
      // Salted per product, so the same password on School and Campus does not
      // produce the same hash.
      expect(
        rows.first['password_hash'],
        isNot(PosCoreSchema.hashPassword('school_manager', 'manager')),
      );
    });
  });
}
