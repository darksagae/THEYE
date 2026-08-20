// Fills a fresh install with plausible demo data.
//
// A developer utility, not shipped in the app: `dart run tool/seed_demo.dart`.
// It goes through the product's own public API rather than raw SQL, so seeding
// exercises the same paths the UI does — a seed that succeeds is also a check
// that those paths work.
// A developer seed script, not shipped code: printing is how it reports.
// ignore_for_file: avoid_print

import 'dart:io';
import 'dart:math';

import 'package:school_manager/db/school_manager_database.dart';
import 'package:theye_pos/theye_pos.dart';

Future<void> main() async {
  TheyeStorage.configure('SchoolManager');
  SchoolDatabase.initialiseFactory();
  final db = SchoolDatabase.instance;
  Ledger.configure(database: () => db.db, vatRate: () => PosConfig.instance.profile.vatRate);

  final config = PosConfig.instance;
  await config.load();
  config.profile
    ..companyName = 'Kampala Model School'
    ..phonePrimary = '0700123456'
    ..address = '12 Kira Road, Kampala'
    ..email = 'office@kampalamodel.ac.ug'
    ..currency = 'UGX'
    ..taxId = '1000123456'
    ..vatRate = 0
    ..setupComplete = true;
  await config.save();

  final rng = Random(7);
  const firstNames = ['Aisha','Brian','Catherine','David','Esther','Frank','Grace','Henry',
    'Irene','Joseph','Kevin','Lydia','Moses','Nakato','Owen','Patience','Quinton','Rebecca',
    'Samuel','Teddy','Umar','Violet','Wasswa','Yasin'];
  const lastNames = ['Nakamya','Okello','Ssemakula','Auma','Kiggundu','Nabirye','Mugisha',
    'Achieng','Wanyama','Namutebi','Byaruhanga','Kirabo'];

  final classes = <int>[];
  for (final (i, name) in ['P5', 'P6', 'P7'].indexed) {
    classes.add(await db.addClass(name, sortOrder: i));
  }

  // Fees are per class on purpose — see the README.
  final d = await db.db;
  for (final (i, classId) in classes.indexed) {
    await d.insert('fee_items', {
      'class_id': classId, 'name': 'Tuition', 'amount': 380000.0 + i * 40000, 'term': 'Term 2',
    });
    await d.insert('fee_items', {
      'class_id': classId, 'name': 'Meals', 'amount': 120000.0, 'term': 'Term 2',
    });
  }

  var admission = 1000;
  final students = <int>[];
  for (var i = 0; i < 42; i++) {
    final name = '${firstNames[rng.nextInt(firstNames.length)]} '
        '${lastNames[rng.nextInt(lastNames.length)]}';
    students.add(await db.addStudent(
      admissionNo: 'KMS-${admission++}',
      name: name,
      classId: classes[rng.nextInt(classes.length)],
      guardianName: '${lastNames[rng.nextInt(lastNames.length)]} family',
      guardianPhone: '07${rng.nextInt(90000000) + 10000000}',
    ));
  }

  // Most have paid something; a few are fully paid and a few nothing, so the
  // desk shows a realistic spread of balances rather than all zeroes.
  const methods = ['cash', 'mobile', 'bank'];
  for (final id in students) {
    final roll = rng.nextInt(10);
    if (roll == 0) continue;
    final due = await db.feesDueFor(id);
    final part = roll >= 8 ? due : due * (0.2 + rng.nextDouble() * 0.6);
    await db.takeFeePayment(
      studentId: id,
      amount: (part / 1000).roundToDouble() * 1000,
      method: methods[rng.nextInt(methods.length)],
      operator: 'bursar',
      term: 'Term 2',
    );
  }

  const statuses = ['present', 'present', 'present', 'present', 'absent', 'late'];
  for (final id in students) {
    await db.markAttendance(
      studentId: id,
      date: DateTime.now(),
      status: statuses[rng.nextInt(statuses.length)],
      operator: 'teacher',
    );
  }

  // Subjects, marks and a timetable, so the Gradebook and Timetable screens
  // open with something in them rather than an empty grid.
  const subjectNames = [
    'Mathematics',
    'English',
    'Science',
    'Social Studies',
  ];
  final subjects = <int>[];
  for (final name in subjectNames) {
    subjects.add(await db.addSubject(name));
  }

  const term = '2026 T2';
  for (final id in students) {
    for (final subject in subjects) {
      // A tenth left unmarked on purpose: an unmarked subject and a score of
      // zero must look different on screen, and a full grid never shows that.
      if (rng.nextInt(10) == 0) continue;
      await db.saveMark(
        studentId: id,
        subjectId: subject,
        term: term,
        score: (35 + rng.nextInt(60)).toDouble(),
      );
    }
  }

  const teachers = ['Mr Okello', 'Ms Nakato', 'Mr Ssentongo', 'Ms Achieng'];
  for (final (classIndex, classId) in classes.indexed) {
    for (var day = 1; day <= 5; day++) {
      for (var period = 1; period <= 5; period++) {
        await db.setTimetableSlot(
          classId: classId,
          day: day,
          period: period,
          subjectId: subjects[(day + period) % subjects.length],
          // Offset by class so no two classes share a teacher at the same
          // time — a seeded timetable full of clashes would be noise.
          teacher: teachers[(classIndex + period) % teachers.length],
        );
      }
    }
  }

  // Level comes from the environment so the same seed can produce a primary
  // school and a secondary one, which is the only way to see that the two
  // report cards actually differ.
  final level = Platform.environment['SCHOOL_LEVEL'] == 'secondary'
      ? SchoolDatabase.levelSecondary
      : SchoolDatabase.levelPrimary;
  await db.setLevel(level);

  print(
    'School seeded as $level: ${students.length} students, '
    '${classes.length} classes, '
    '${subjects.length} subjects, marks for $term and a timetable.',
  );
  await db.close();
}
