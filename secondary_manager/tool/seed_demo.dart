// Fills a fresh install with a plausible secondary school.
//
// A developer utility, not shipped in the app. It goes through the product's
// own public API rather than raw SQL, so a seed that succeeds is also a check
// that the paths the UI uses work.
//
// Run it with `flutter test tool/seed_demo.dart` — the plain Dart SDK cannot
// compile Flutter sources, and the Flutter binding is also what lets this
// generate placeholder photographs (see `_photoBytes`).
//
// The school it builds runs **S1 to S6 at once**, which is the whole reason
// this product exists: O-level on 20/80 with achievement levels and A-level on
// 100% examination with points, in the same building, on the same day.
//
// A developer seed script, not shipped code: printing is how it reports.
// ignore_for_file: avoid_print

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:secondary_manager/db/secondary_manager_database.dart';
import 'package:theye_pos/theye_pos.dart';

Future<void> main() async {
  // The binding gives us a canvas, which is what draws the demo photographs.
  TestWidgetsFlutterBinding.ensureInitialized();

  TheyeStorage.configure('SecondaryManager');
  SecondaryDatabase.initialiseFactory();
  final db = SecondaryDatabase.instance;
  Ledger.configure(
    database: () => db.db,
    vatRate: () => PosConfig.instance.profile.vatRate,
  );

  final config = PosConfig.instance;
  await config.load();
  config.profile
    ..companyName = 'St Andrew\'s Secondary School'
    ..phonePrimary = '0392001234'
    ..address = 'Plot 24 Kyabakadde Road, Mukono'
    ..email = 'office@standrews.ac.ug'
    ..currency = 'UGX'
    ..taxId = '1000456789'
    ..vatRate = 0
    ..setupComplete = true;
  await config.save();
  await config.importLoginImage(
    '../docs/demo_photos/secondary_manager/login.jpg',
  );

  final rng = Random(11);

  // ------------------------------------------------------------------ terms
  final terms = <String, int>{};
  for (final (i, name) in ['Term 1 2026', 'Term 2 2026', 'Term 3 2026']
      .indexed) {
    terms[name] = await db.addTerm(
      name,
      sortKey: '2026-${i + 1}',
      current: name == 'Term 2 2026',
    );
  }
  final term = terms['Term 2 2026']!;

  // ---------------------------------------------------------------- classes
  final classes = <String, ({int id, String level})>{};
  for (final (i, (name, level)) in const [
    ('S1 East', SecondaryDatabase.levelO),
    ('S2 West', SecondaryDatabase.levelO),
    ('S3 North', SecondaryDatabase.levelO),
    ('S4 North', SecondaryDatabase.levelO),
    ('S5 Sciences', SecondaryDatabase.levelA),
    ('S6 Sciences', SecondaryDatabase.levelA),
    ('S6 Arts', SecondaryDatabase.levelA),
  ].indexed) {
    classes[name] = (
      id: await db.addClass(
        name,
        level: level,
        yearGroup: i + 1,
        sortOrder: i,
      ),
      level: level,
    );
  }

  // --------------------------------------------------------------- subjects
  //
  // O-level under the competency-based curriculum. Seven compulsory at S3-S4,
  // the rest elective. A school offers twelve of the twenty that exist; this
  // is a believable twelve.
  final oSubjects = <String, int>{};
  for (final (code, name, compulsory) in const [
    ('ENG', 'English', true),
    ('MAT', 'Mathematics', true),
    ('BIO', 'Biology', true),
    ('CHE', 'Chemistry', true),
    ('PHY', 'Physics', true),
    ('HPE', 'History and Political Education', true),
    ('GEO', 'Geography', true),
    ('ENT', 'Entrepreneurship', false),
    ('AGR', 'Agriculture', false),
    ('ICT', 'Information and Communications Technology', false),
    ('CRE', 'Christian Religious Education', false),
    ('ART', 'Art and Design', false),
  ]) {
    oSubjects[code] = await db.addSubject(
      code: code,
      name: name,
      level: SecondaryDatabase.levelO,
      compulsory: compulsory,
    );
  }

  // A-level. **Two papers each**, because the abridged curriculum cut every
  // subject to two for the 2026 UACE — Biology went from three. Subsidiaries
  // are one paper and worth a single point across their whole range.
  final aSubjects = <String, int>{};
  for (final (code, name) in const [
    ('BIO', 'Biology'),
    ('CHE', 'Chemistry'),
    ('PHY', 'Physics'),
    ('MAT', 'Mathematics'),
    ('ECO', 'Economics'),
    ('GEO', 'Geography'),
    ('HIS', 'History'),
    ('LIT', 'Literature in English'),
  ]) {
    aSubjects[code] = await db.addSubject(
      code: code,
      name: name,
      level: SecondaryDatabase.levelA,
      papers: 2,
    );
  }
  for (final (code, name) in const [
    ('GP', 'General Paper'),
    ('SMA', 'Subsidiary Mathematics'),
    ('SICT', 'Subsidiary ICT'),
  ]) {
    aSubjects[code] = await db.addSubject(
      code: code,
      name: name,
      level: SecondaryDatabase.levelA,
    );
  }

  // ----------------------------------------------------------- combinations
  final combinations = <String, int>{};
  for (final (code, name, principals) in const [
    ('PCM', 'Physics, Chemistry, Mathematics', ['PHY', 'CHE', 'MAT']),
    ('PCB', 'Physics, Chemistry, Biology', ['PHY', 'CHE', 'BIO']),
    ('HEG', 'History, Economics, Geography', ['HIS', 'ECO', 'GEO']),
    ('HEL', 'History, Economics, Literature', ['HIS', 'ECO', 'LIT']),
  ]) {
    final id = await db.addCombination(code, name: name);
    combinations[code] = id;
    for (final subject in principals) {
      await db.addCombinationSubject(
        combinationId: id,
        subjectId: aSubjects[subject]!,
        role: SecondaryDatabase.rolePrincipal,
      );
    }
    // General Paper and one subsidiary go with every combination.
    for (final subject in ['GP', code.startsWith('P') ? 'SICT' : 'SMA']) {
      await db.addCombinationSubject(
        combinationId: id,
        subjectId: aSubjects[subject]!,
        role: SecondaryDatabase.roleSubsidiary,
      );
    }
  }

  // --------------------------------------------------------------- teachers
  final teachers = <int>[];
  for (final name in const [
    'Mr Okello Samuel',
    'Ms Nabirye Grace',
    'Mr Ssentongo Peter',
    'Ms Achieng Doreen',
    'Mr Byaruhanga Alex',
    'Ms Namutebi Sarah',
    'Mr Wanyama Joseph',
    'Ms Kirabo Patience',
  ]) {
    teachers.add(await db.addTeacher(
      name,
      phone: '07${rng.nextInt(90000000) + 10000000}',
    ));
  }

  // Photographs on three of the eight. **The point of seeding a mix** is that
  // the initials fallback gets seen rather than assumed — a demo where
  // everybody has a photo hides the case that matters.
  for (final (i, id) in teachers.take(3).toList().indexed) {
    await _attachPhoto(
      db: db,
      basename: 'teacher_$id',
      seed: i,
      apply: (path) => db.setTeacherPhoto(id, path),
    );
  }

  // --------------------------------------------------------------- students
  const firstNames = [
    'Aisha', 'Brian', 'Catherine', 'David', 'Esther', 'Frank', 'Grace',
    'Henry', 'Irene', 'Joseph', 'Kevin', 'Lydia', 'Moses', 'Nakato', 'Owen',
    'Patience', 'Rebecca', 'Samuel', 'Teddy', 'Umar', 'Violet', 'Wasswa',
  ];
  const lastNames = [
    'Nakamya', 'Okello', 'Ssemakula', 'Auma', 'Kiggundu', 'Nabirye',
    'Mugisha', 'Achieng', 'Wanyama', 'Namutebi', 'Byaruhanga', 'Kirabo',
  ];

  var admission = 2600;
  var lin = 41200000;
  final students = <({int id, String className, String level})>[];
  for (final entry in classes.entries) {
    final howMany = entry.value.level == SecondaryDatabase.levelA ? 7 : 9;
    // S1 is around thirteen, S6 around eighteen. Ages that read wrong on a
    // register are the fastest way to notice a date has been stored or parsed
    // the wrong way round.
    final year = int.parse(RegExp(r'\d').firstMatch(entry.key)!.group(0)!);
    final typicalAge = 12 + year;
    for (var i = 0; i < howMany; i++) {
      final born = DateTime(
        2026 - typicalAge - rng.nextInt(2),
        1 + rng.nextInt(12),
        1 + rng.nextInt(28),
      );
      final id = await db.addStudent(
        admissionNo: 'SAS-${admission++}',
        name: '${firstNames[rng.nextInt(firstNames.length)]} '
            '${lastNames[rng.nextInt(lastNames.length)]}',
        classId: entry.value.id,
        // One in nine has no Learner Identification Number yet, which is the
        // normal state of a recent admission and the case the panel has to
        // show as blank rather than as a gap.
        lin: i % 9 == 0 ? '' : 'U${lin++}',
        dateOfBirth: '${born.year}-'
            '${born.month.toString().padLeft(2, '0')}-'
            '${born.day.toString().padLeft(2, '0')}',
        gender: SecondaryDatabase.genders[rng.nextInt(2)],
        // A boarding school near the Kenyan border has a few learners who are
        // not Ugandan, and a register that assumes one nationality gets them
        // wrong.
        country: rng.nextInt(11) == 0
            ? const ['Kenya', 'Rwanda', 'South Sudan'][rng.nextInt(3)]
            : 'Uganda',
        guardianName: '${lastNames[rng.nextInt(lastNames.length)]} family',
        guardianPhone: '07${rng.nextInt(90000000) + 10000000}',
      );
      students.add((
        id: id,
        className: entry.key,
        level: entry.value.level,
      ));
    }
  }

  // Photographs on four students out of fifty-odd, for the same reason.
  for (final (i, student) in students.take(4).toList().indexed) {
    await _attachPhoto(
      db: db,
      basename: 'student_${student.id}',
      seed: i + 3,
      apply: (path) => db.setStudentPhoto(student.id, path),
    );
  }

  // --------------------------------------------- subjects taken, and marks
  final oComponents = await db.componentsFor(SecondaryDatabase.levelO);
  final aExam = (await db.componentsFor(SecondaryDatabase.levelA)).single;

  final oCompulsory = ['ENG', 'MAT', 'BIO', 'CHE', 'PHY', 'HPE', 'GEO'];
  const oElectives = ['ENT', 'AGR', 'ICT', 'CRE', 'ART'];
  final combinationCodes = combinations.keys.toList();

  var withoutProjectWork = 0;
  for (final student in students) {
    if (student.level == SecondaryDatabase.levelO) {
      // Seven compulsory plus one elective: eight, the minimum a UCE
      // candidate must sit.
      final taken = [
        ...oCompulsory,
        oElectives[rng.nextInt(oElectives.length)],
      ];
      for (final code in taken) {
        final subjectId = oSubjects[code]!;
        await db.takeSubject(
          studentId: student.id,
          subjectId: subjectId,
          role: oCompulsory.contains(code)
              ? SecondaryDatabase.roleCore
              : SecondaryDatabase.roleElective,
        );
        for (final component in oComponents) {
          // One mark in twelve left unrecorded. An unmarked component and a
          // score of zero must look different on screen, and a full grid
          // never shows that.
          if (rng.nextInt(12) == 0) continue;
          await db.saveMark(
            studentId: student.id,
            subjectId: subjectId,
            termId: term,
            componentId: component.id,
            score: (38 + rng.nextInt(56)).toDouble(),
          );
        }
      }

      // Project work on all but two. Those two are the Result 2 case, and
      // seeing it is the point.
      if (withoutProjectWork < 2 && student.className == 'S4 North') {
        withoutProjectWork++;
      } else {
        await db.saveProjectWork(
          studentId: student.id,
          termId: term,
          score: (50 + rng.nextInt(45)).toDouble(),
          title: const [
            'A rainwater tank for the school kitchen',
            'Mapping the swamp behind the playing field',
            'A solar dryer for maize',
            'A reading corner for S1',
          ][rng.nextInt(4)],
        );
      }
    } else {
      final code = combinationCodes[rng.nextInt(combinationCodes.length)];
      await db.takeCombination(
        studentId: student.id,
        combinationId: combinations[code]!,
      );

      for (final subject in await db.subjectsOf(student.id)) {
        final papers = subject['papers'] as int;
        for (var paper = 1; paper <= papers; paper++) {
          if (rng.nextInt(14) == 0) continue;
          await db.saveMark(
            studentId: student.id,
            subjectId: subject['id'] as int,
            termId: term,
            componentId: aExam.id,
            paper: paper,
            score: (34 + rng.nextInt(58)).toDouble(),
          );
        }
      }
    }
  }

  // ------------------------------------------------------------------ fees
  for (final entry in classes.entries) {
    final isA = entry.value.level == SecondaryDatabase.levelA;
    for (final (name, amount) in [
      ('Tuition', isA ? 980000.0 : 720000.0),
      ('Boarding', 460000.0),
      ('Development fund', 120000.0),
    ]) {
      await db.addFeeItem(
        classId: entry.value.id,
        termId: term,
        name: name,
        amount: amount,
      );
    }
  }

  const methods = ['cash', 'mobile', 'bank'];
  for (final student in students) {
    final roll = rng.nextInt(10);
    if (roll == 0) continue; // A few have paid nothing at all.
    final due = await db.feesDueFor(student.id, termId: term);
    final part = roll >= 8 ? due : due * (0.25 + rng.nextDouble() * 0.6);
    await db.takeFeePayment(
      studentId: student.id,
      amount: (part / 1000).roundToDouble() * 1000,
      method: methods[rng.nextInt(methods.length)],
      operator: 'bursar',
      termId: term,
    );
  }

  // ------------------------------------------------------------- attendance
  const statuses = [
    'present', 'present', 'present', 'present', 'present', 'absent', 'late',
  ];
  for (final student in students) {
    await db.markAttendance(
      studentId: student.id,
      date: DateTime.now(),
      status: statuses[rng.nextInt(statuses.length)],
      operator: 'teacher',
    );
  }

  // -------------------------------------------------------------- timetable
  //
  // Lessons only: break and lunch are periods too, and timetabling into them
  // is exactly what the screen refuses to do.
  final lessonPeriods = (await db.periods())
      .where((p) => p['kind'] == 'lesson')
      .toList();

  var slotsFilled = 0;
  for (final (classIndex, entry) in classes.entries.indexed) {
    final pool = (entry.value.level == SecondaryDatabase.levelA
            ? aSubjects
            : oSubjects)
        .values
        .toList();

    for (var day = 1; day <= 5; day++) {
      for (final (periodIndex, period) in lessonPeriods.indexed) {
        // Two free periods a week per class, because a real timetable has
        // gaps and a full one hides how an empty cell looks.
        if ((day * 7 + periodIndex) % 13 == 0) continue;

        await db.setTimetableSlot(
          classId: entry.value.id,
          day: day,
          periodId: period['id'] as int,
          subjectId: pool[(day * 3 + periodIndex + classIndex) % pool.length],
          // Offset by class so no two classes hold the same teacher at the
          // same time. A seeded timetable full of clashes would be noise.
          teacherId: teachers[(classIndex + periodIndex * 3 + day) %
              teachers.length],
          room: periodIndex.isEven ? 'Room ${classIndex + 1}' : '',
        );
        slotsFilled++;
      }
    }
  }

  print(
    'Seeded ${config.profile.companyName}: '
    '${students.length} students across ${classes.length} classes '
    '(O-level and A-level together), ${teachers.length} teachers, '
    '${oSubjects.length} O-level and ${aSubjects.length} A-level subjects, '
    '${combinations.length} combinations, marks for Term 2 2026, '
    '$withoutProjectWork S4 candidates deliberately without project work, '
    '$slotsFilled timetable periods, and photographs on 3 teachers and '
    '4 students so the initials fallback is visible on the rest.',
  );
  await db.close();
}

/// Writes a generated placeholder portrait and hangs it on somebody.
///
/// **Generated, never bundled.** The repository ships no artwork and no stock
/// photography — the same rule the company logo follows — so the demo draws
/// its own coloured tiles at seed time. They are obviously not photographs of
/// anybody, which is the correct thing for a demo to be.
Future<void> _attachPhoto({
  required SecondaryDatabase db,
  required String basename,
  required int seed,
  required Future<void> Function(String path) apply,
}) async {
  final bytes = await _photoBytes(seed);
  final scratch = File(
    '${Directory.systemTemp.path}/theye_seed_$basename.png',
  );
  await scratch.writeAsBytes(bytes);

  final stored = await PhotoStore.import(
    sourcePath: scratch.path,
    basename: basename,
  );
  if (scratch.existsSync()) scratch.deleteSync();
  if (stored != null) await apply(stored);
}

Future<Uint8List> _photoBytes(int seed) async {
  const size = 192.0;
  const palette = [
    Color(0xFF3B6FD4),
    Color(0xFF2FA37A),
    Color(0xFFB4643C),
    Color(0xFF7A4FB0),
    Color(0xFFB03C5A),
    Color(0xFF3C8FB0),
    Color(0xFF8A7A2F),
  ];
  final colour = palette[seed % palette.length];

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const rect = Rect.fromLTWH(0, 0, size, size);

  canvas.drawRect(rect, Paint()..color = colour);
  // A head-and-shoulders silhouette in a lighter tone of the same colour, so
  // the tile reads as a portrait at 40 pixels without pretending to be one.
  final light = Paint()..color = Colors.white.withValues(alpha: 0.30);
  canvas.drawCircle(const Offset(size / 2, size * 0.36), size * 0.17, light);
  canvas.drawOval(
    Rect.fromCenter(
      center: const Offset(size / 2, size * 0.92),
      width: size * 0.62,
      height: size * 0.66,
    ),
    light,
  );

  final image = await recorder.endRecording().toImage(
    size.toInt(),
    size.toInt(),
  );
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}
