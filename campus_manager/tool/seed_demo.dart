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

    final db = CampusDatabase.instance;
    Ledger.configure(
      database: () => db.db,
      vatRate: () => config.profile.vatRate,
    );

    final rng = Random(21);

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

    final semester1 = await db.addSemester('2026/1');
    final semester2 = await db.addSemester('2026/2', current: true);

    const names = [
      'Ada Byron', 'Grace Hopper', 'Moses Kato', 'Sarah Nakato',
      'Peter Odongo', 'Miriam Achan', 'Joel Sserunjogi', 'Ruth Nabwire',
      'Ken Obonyo', 'Diana Amuge', 'Paul Wafula', 'Esther Nalubega',
      'Ivan Mukasa', 'Brenda Atim', 'Tom Lubega', 'Faith Nansubuga',
    ];
    final programmes = [bscCs, bscCs, bscCs, bEng, bCom];

    final students = <int>[];
    for (var i = 0; i < names.length; i++) {
      students.add(
        await db.addStudent(
          registrationNo: '26/U/${1000 + i}',
          name: names[i],
          programmeId: programmes[i % programmes.length],
          yearOfStudy: 1 + rng.nextInt(2),
          phone: '07${rng.nextInt(90000000) + 10000000}',
        ),
      );
    }

    // Only the computer-science students get a full record, because those are
    // the ones with a course list worth transcribing.
    final csCourses = courses.take(4).toList();
    var retakes = 0;
    var enrolments = 0;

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
        final score = 35 + rng.nextInt(60);
        await db.recordScore(id, score.toDouble());

        // Anything under the pass mark is sat again next semester. That is
        // what makes the transcript show a course twice and count it once.
        if (score < 50) {
          final resit = await db.enrol(
            studentId: student,
            courseId: course,
            semesterId: semester2,
          );
          await db.recordScore(resit, (52 + rng.nextInt(30)).toDouble());
          retakes++;
          enrolments++;
        }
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
        if (rng.nextInt(5) != 0) {
          await db.recordScore(id, (45 + rng.nextInt(50)).toDouble());
        }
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

    print(
      'Campus seeded: ${students.length} students, $enrolments enrolments, '
      '$retakes retakes across two semesters.',
    );
    await db.close();
  });
}
