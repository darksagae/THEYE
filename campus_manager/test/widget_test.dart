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
}) => (
  code: code,
  name: code,
  creditUnits: creditUnits,
  attempt: attempt,
  score: 0,
  grade: '',
  points: points,
);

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
      // 45 is an E (1.0), 72 is a B (4.0). Best-attempt is the default.
      expect(transcript.gpaFor('2026/1'), 1.0);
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
