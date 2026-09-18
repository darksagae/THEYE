// A developer seed script, not shipped code: printing is how it reports.
// ignore_for_file: avoid_print

import 'dart:math';

import 'package:campus_manager/db/campus_manager_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// Fills a fresh install with a university that looks like one.
///
/// Run with `flutter test tool/seed_demo.dart` — the plain Dart SDK cannot
/// compile Flutter sources, so this rides in on the test harness.
void main() {
  test('seed', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    TheyeStorage.configure('CampusManager');

    final config = PosConfig.instance;
    await config.load();
    config.profile
      ..companyName = 'Nakawa Institute of Technology'
      ..address = 'Plot 21, Jinja Road, Kampala'
      ..phonePrimary = '0700456789'
      ..email = 'registrar@nakawatech.ac.ug'
      ..currency = 'UGX'
      ..taxId = '1000987654'
      ..setupComplete = true;
    await config.save();
    await config.importLoginImage(
      '../docs/demo_photos/campus_manager/login.jpg',
    );

    final db = CampusDatabase.instance;
    Ledger.configure(
      database: () => db.db,
      vatRate: () => config.profile.vatRate,
    );

    final rng = Random(21);

    // Three intakes, which is what a private university runs. Makerere runs
    // one, in August — which is exactly why these are rows the operator
    // names rather than a fixed list in the code.
    final intakes = <String, int>{
      for (final row in await db.intakes())
        row['name'] as String: row['id'] as int,
    };
    for (final (name, key) in const [
      ('January', 'a'),
      ('May', 'b'),
      ('August', 'c'),
    ]) {
      // A fresh install already has one seeded intake. Adding the same name
      // again would collide, so the two that are missing are the two added.
      intakes[name] ??= await db.addIntake(name, sortKey: key);
    }

    final science = await db.addFaculty('Science and Technology');
    final business = await db.addFaculty('Business');
    final computing = await db.addDepartment(science, 'Computer Science');
    final engineering = await db.addDepartment(science, 'Engineering');
    final accounting = await db.addDepartment(business, 'Accounting');

    final bscCs = await db.addProgramme(
      departmentId: computing,
      code: 'BSC-CS',
      name: 'Bachelor of Science in Computer Science',
      years: 3,
      feePerSemester: 1500000,
    );
    final bEng = await db.addProgramme(
      departmentId: engineering,
      code: 'BENG-CIV',
      name: 'Bachelor of Civil Engineering',
      years: 4,
      feePerSemester: 1800000,
    );
    final bCom = await db.addProgramme(
      departmentId: accounting,
      code: 'BCOM',
      name: 'Bachelor of Commerce',
      years: 3,
      feePerSemester: 1200000,
    );

    // A postgraduate programme, so the "higher degrees are not classified"
    // rule is visible in the app rather than only in a test. Its students
    // earn CGPAs that would be a comfortable First on a bachelors, and their
    // transcripts carry no class at all.
    final mscIt = await db.addProgramme(
      departmentId: computing,
      code: 'MSC-IT',
      name: 'Master of Science in Information Technology',
      years: 2,
      feePerSemester: 2600000,
      awardLevel: CampusDatabase.awardMasters,
    );
    final dipBus = await db.addProgramme(
      departmentId: accounting,
      code: 'DIP-BA',
      name: 'Diploma in Business Administration',
      years: 2,
      feePerSemester: 900000,
      awardLevel: CampusDatabase.awardDiploma,
    );

    // Credit units deliberately vary: a transcript where every course is worth
    // three credits cannot show that weighting does anything.
    final courses = <int>[];
    for (final (code, name, credits, year) in const [
      ('CSC1101', 'Structured Programming', 4, 1),
      ('CSC1102', 'Computer Literacy', 2, 1),
      ('MTH1101', 'Discrete Mathematics', 3, 1),
      ('CSC1201', 'Data Structures', 4, 1),
      ('CSC2101', 'Database Systems', 3, 2),
      ('CSC2102', 'Operating Systems', 3, 2),
      ('CSC2201', 'Software Engineering', 4, 2),
      ('BUS1101', 'Communication Skills', 1, 1),
    ]) {
      courses.add(
        await db.addCourse(
          programmeId: bscCs,
          code: code,
          name: name,
          creditUnits: credits,
          yearOfStudy: year,
        ),
      );
    }
    for (final (code, name, credits) in const [
      ('ACC1101', 'Principles of Accounting', 4),
      ('ACC1102', 'Business Law', 3),
    ]) {
      await db.addCourse(
        programmeId: bCom,
        code: code,
        name: name,
        creditUnits: credits,
      );
    }
    await db.addCourse(
      programmeId: bEng,
      code: 'CIV1101',
      name: 'Engineering Drawing',
      creditUnits: 4,
    );

    // An audited course: on the transcript, off the GPA and off the load.
    // Seeded so that rule is visible rather than theoretical.
    final audited = await db.addCourse(
      programmeId: bscCs,
      code: 'LAN1101',
      name: 'French for Scientists',
      creditUnits: 3,
      category: 'audited',
    );
    await db.addCourse(
      programmeId: bscCs,
      code: 'CSC1103',
      name: 'Introduction to Statistics',
      creditUnits: 3,
      category: 'elective',
    );

    final mscCourses = <int>[];
    for (final (code, name, credits) in const [
      ('MIT7101', 'Research Methods', 4),
      ('MIT7102', 'Advanced Databases', 4),
      ('MIT7103', 'Information Security', 3),
    ]) {
      mscCourses.add(
        await db.addCourse(
          programmeId: mscIt,
          code: code,
          name: name,
          creditUnits: credits,
        ),
      );
    }
    await db.addCourse(
      programmeId: dipBus,
      code: 'DBA1101',
      name: 'Business Communication',
      creditUnits: 3,
    );

    final semester1 = await db.addSemester('2026/1');
    final semester2 = await db.addSemester('2026/2', current: true);

    const names = [
      'Ada Byron', 'Grace Hopper', 'Moses Kato', 'Sarah Nakato',
      'Peter Odongo', 'Miriam Achan', 'Joel Sserunjogi', 'Ruth Nabwire',
      'Ken Obonyo', 'Diana Amuge', 'Paul Wafula', 'Esther Nalubega',
      'Ivan Mukasa', 'Brenda Atim', 'Tom Lubega', 'Faith Nansubuga',
    ];
    final programmes = [bscCs, bscCs, bscCs, bEng, bCom];

    // The same programme runs across several modes at once, and the mode
    // belongs to the student. Weekend and evening students are reading the
    // same courses as the day ones.
    const modes = [
      CampusDatabase.modeDay,
      CampusDatabase.modeDay,
      CampusDatabase.modeEvening,
      CampusDatabase.modeWeekend,
      CampusDatabase.modeDistance,
    ];
    final intakeIds = intakes.values.toList();

    final students = <int>[];
    for (var i = 0; i < names.length; i++) {
      students.add(
        await db.addStudent(
          registrationNo: '26/U/${1000 + i}',
          name: names[i],
          programmeId: programmes[i % programmes.length],
          yearOfStudy: 1 + rng.nextInt(2),
          phone: '07${rng.nextInt(90000000) + 10000000}',
          intakeId: intakeIds[i % intakeIds.length],
          studyMode: modes[i % modes.length],
        ),
      );
    }

    // Only the computer-science students get a full record, because those are
    // the ones with a course list worth transcribing.
    final csCourses = courses.take(4).toList();
    final components = await db.components();
    var retakes = 0;
    var enrolments = 0;

    /// Marks a sitting the way a lecturer does: coursework first, then the
    /// examination. [examSat] false leaves the exam unmarked, which is the
    /// ordinary mid-semester state and must not read as a fail.
    Future<void> mark(int enrolment, double target, {bool examSat = true}) async {
      for (final component in components) {
        if (!examSat && !component.isCoursework) continue;
        // Scatter the parts around the target so the breakdown looks like
        // marking rather than the same number three times.
        final spread = (rng.nextInt(13) - 6).toDouble();
        await db.recordComponentScore(
          enrolmentId: enrolment,
          componentId: component.id,
          score: (target + spread).clamp(0, 100).toDouble(),
        );
      }
    }

    for (final (index, student) in students.indexed) {
      if (index % programmes.length > 2) continue;

      for (final course in csCourses) {
        final id = await db.enrol(
          studentId: student,
          courseId: course,
          semesterId: semester1,
        );
        enrolments++;
        // A spread, with a few genuine fails so retakes have something to be.
        final score = (35 + rng.nextInt(60)).toDouble();
        await mark(id, score);

        // Anything under the pass mark is sat again next semester. That is
        // what makes the transcript show a course twice and count it once.
        final total = (await db.enrolmentsOf(student, semesterId: semester1))
            .firstWhere((e) => e['id'] == id)['score'];
        if ((total as num?) != null && total! < 50) {
          final resit = await db.enrol(
            studentId: student,
            courseId: course,
            semesterId: semester2,
          );
          await mark(resit, (58 + rng.nextInt(28)).toDouble());
          retakes++;
          enrolments++;
        }
      }

      // One student in three audits a language. No credit unit, no GPA
      // weight, and it still appears on the transcript.
      if (index % 3 == 0) {
        await db.enrol(
          studentId: student,
          courseId: audited,
          semesterId: semester2,
        );
        enrolments++;
      }

      // Second-semester courses, most marked, a couple left pending so the
      // "not marked yet" state is visible rather than theoretical.
      for (final course in courses.skip(4).take(3)) {
        final id = await db.enrol(
          studentId: student,
          courseId: course,
          semesterId: semester2,
        );
        enrolments++;
        // A fifth left with the examination unmarked: coursework is in, the
        // exam has not been sat, and the mark shown is the coursework rather
        // than a fail.
        await mark(
          id,
          (45 + rng.nextInt(50)).toDouble(),
          examSat: rng.nextInt(5) != 0,
        );
      }

      // Fees: some cleared, some part paid, one or two untouched, so the desk
      // shows a real spread rather than all-zero or all-cleared.
      final roll = rng.nextInt(10);
      if (roll > 1) {
        final owed = await db.outstandingFor(student, semester1);
        final pay = roll >= 7 ? owed : owed * (0.3 + rng.nextDouble() * 0.5);
        await db.takeFees(
          studentId: student,
          semesterId: semester1,
          amount: (pay / 1000).roundToDouble() * 1000,
          method: ['cash', 'mobile', 'bank'][rng.nextInt(3)],
          operator: 'bursar',
        );
      }
    }

    // Three postgraduates, so the unclassified-award rule is visible in the
    // running app.
    final postgraduates = <int>[];
    for (final (i, name) in const ['Agnes Kirabo', 'Simon Wanjala', 'Rita Aol']
        .indexed) {
      final student = await db.addStudent(
        registrationNo: '26/M/${200 + i}',
        name: name,
        programmeId: mscIt,
        yearOfStudy: 1,
        phone: '07${rng.nextInt(90000000) + 10000000}',
        intakeId: intakes['August'],
        studyMode: i == 0
            ? CampusDatabase.modeEvening
            : CampusDatabase.modeWeekend,
      );
      postgraduates.add(student);
      for (final course in mscCourses) {
        final id = await db.enrol(
          studentId: student,
          courseId: course,
          semesterId: semester1,
        );
        enrolments++;
        // Comfortably a First on a bachelors — and no class at all here.
        await mark(id, (82 + rng.nextInt(14)).toDouble());
      }
    }

    // One student deliberately on the wrong side of every rule, because a
    // seed where everybody passes cannot show what probation, a warning or a
    // discontinuation look like.
    final struggling = await db.addStudent(
      registrationNo: '26/U/9001',
      name: 'Julius Etoku',
      programmeId: bscCs,
      yearOfStudy: 2,
      phone: '0770000001',
      intakeId: intakes['January'],
      studyMode: CampusDatabase.modeEvening,
    );
    final semester3 = await db.addSemester('2027/1');
    for (final (i, semester) in [semester1, semester2, semester3].indexed) {
      final enrolment = await db.enrol(
        studentId: struggling,
        courseId: csCourses.first,
        semesterId: semester,
      );
      enrolments++;
      // Three sittings of the same course, all failed. Warning at the
      // second, discontinuation at the third.
      await mark(enrolment, (30 + i * 4).toDouble());
    }

    final standing = await db.retakeStandingFor(struggling);
    final progression = await db.progressionFor(
      studentId: struggling,
      semesterId: semester3,
    );

    print(
      'Campus seeded: ${students.length + postgraduates.length + 1} students '
      '(${postgraduates.length} on an unclassified Masters), '
      '$enrolments enrolments, $retakes retakes, three intakes and four '
      'study modes. Marks are entered per component: '
      '${components.map((c) => '${c.name} ${c.weight.round()}%').join(', ')}. '
      'One student is deliberately at ${progression.label.toLowerCase()} — '
      '${progression.reason} — with '
      '${standing.warnings.length} warning(s) on record.',
    );
    await db.close();
  });
}
