// Fills a fresh install with plausible demo data.
//
// A developer utility, not shipped in the app: `dart run tool/seed_demo.dart`.
// It goes through the product's own public API rather than raw SQL, so seeding
// exercises the same paths the UI does — a seed that succeeds is also a check
// that those paths work.
// A developer seed script, not shipped code: printing is how it reports.
// ignore_for_file: avoid_print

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
  await config.importLoginImage(
    '../docs/demo_photos/school_manager/login.jpg',
  );

  final rng = Random(7);
  // Name and gender together, so the register does not read as nonsense. A
  // demo where Brian is recorded female is one a head teacher stops trusting
  // on the first screen, whatever the rest of it does.
  const firstNames = <(String, String)>[
    ('Aisha', 'Female'), ('Brian', 'Male'), ('Catherine', 'Female'),
    ('David', 'Male'), ('Esther', 'Female'), ('Frank', 'Male'),
    ('Grace', 'Female'), ('Henry', 'Male'), ('Irene', 'Female'),
    ('Joseph', 'Male'), ('Kevin', 'Male'), ('Lydia', 'Female'),
    ('Moses', 'Male'), ('Nakato', 'Female'), ('Owen', 'Male'),
    ('Patience', 'Female'), ('Quinton', 'Male'), ('Rebecca', 'Female'),
    ('Samuel', 'Male'), ('Teddy', 'Female'), ('Umar', 'Male'),
    ('Violet', 'Female'), ('Wasswa', 'Male'), ('Yasin', 'Male'),
  ];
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
  var lin = 31200000;
  final students = <int>[];
  for (var i = 0; i < 42; i++) {
    final first = firstNames[rng.nextInt(firstNames.length)];
    final name = '${first.$1} ${lastNames[rng.nextInt(lastNames.length)]}';
    // Age follows the class, because it does: a P5 is about eleven and a P7
    // about thirteen. Ages scattered at random across a register are the
    // fastest way to make somebody distrust every other number on the screen.
    final classIndex = rng.nextInt(classes.length);
    final born = DateTime(
      2026 - (11 + classIndex) - rng.nextInt(2),
      1 + rng.nextInt(12),
      1 + rng.nextInt(28),
    );
    students.add(await db.addStudent(
      admissionNo: 'KMS-${admission++}',
      name: name,
      classId: classes[classIndex],
      // One in seven has no Learner Identification Number yet, which is the
      // normal state of a recent admission and the case the register has to
      // show as blank rather than as a gap.
      lin: i % 7 == 0 ? '' : 'U${lin++}',
      dateOfBirth: '${born.year}-'
          '${born.month.toString().padLeft(2, '0')}-'
          '${born.day.toString().padLeft(2, '0')}',
      gender: first.$2,
      country: rng.nextInt(13) == 0 ? 'South Sudan' : 'Uganda',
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

  print(
    'Primary school seeded: ${students.length} pupils, '
    '${classes.length} classes, '
    '${subjects.length} subjects, marks for $term and a timetable.',
  );
  await db.close();
}
