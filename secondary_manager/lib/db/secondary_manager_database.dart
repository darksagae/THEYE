import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// Secondary Management's database.
///
/// The eight tables every THEYE till has come from [PosCoreSchema.create].
/// What is written out here is a secondary school, and the shape of it is
/// driven by one fact that took real research to establish:
///
/// **A Ugandan secondary school runs two different assessment regimes at the
/// same time, and both are mid-transition.**
///
///  * **O-level (S1–S4)** has been on the New Lower Secondary Curriculum since
///    2020. Assessment is 20% school-based plus 80% UNEB examination. Grades
///    are achievement levels A–E. Divisions and aggregates were removed
///    outright. Project Work is a separate mandatory component and its absence
///    invalidates the whole result.
///  * **A-level (S5–S6)** moved to the aligned/abridged curriculum with the S5
///    entrants of 2025, so 2026 is the first UACE sat under it. Papers dropped
///    to **two per subject**. But continuous assessment has *not* arrived
///    here — A-level is still 100% examination — and grading is still the old
///    points system, A=6 down to F=0.
///  * **A-level grading changes again in 2028**, to A–E with descriptors and a
///    20% coursework component.
///
/// So: level lives on the class, not the install. Grade scales and assessment
/// components are rows an operator edits, never constants. Marks belong to a
/// **paper**, because the paper count is per subject and has just moved.
///
/// The full write-up is `build/RESEARCH/uganda-secondary.md`.
class SecondaryDatabase {
  SecondaryDatabase._();
  static final SecondaryDatabase instance = SecondaryDatabase._();

  static const productSalt = 'secondary_manager';

  /// Bumped whenever a table changes. Every bump needs a step in [_upgrade]
  /// *and* the same DDL in [_create].
  ///
  ///  * **2** — the learner's own particulars: date of birth, gender,
  ///    nationality and the Learner Identification Number.
  static const schemaVersion = 2;

  Database? _db;

  /// Overrides the database location. For tests: [TheyeStorage] resolves to a
  /// real, stable, user-visible folder by design.
  static String? debugDatabasePath;

  static void initialiseFactory() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  Future<Database> get db async {
    final existing = _db;
    if (existing != null) return existing;

    initialiseFactory();
    return _db = await databaseFactory.openDatabase(
      debugDatabasePath ?? await TheyeStorage.databaseFile('secondary.db'),
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onCreate: _create,
        onUpgrade: _upgrade,
        onOpen: (d) => d.execute('PRAGMA foreign_keys = ON'),
      ),
    );
  }

  // --------------------------------------------------------------- constants

  static const levelO = 'o';
  static const levelA = 'a';

  /// Roles a subject plays for a *student*, not properties of the subject.
  ///
  /// The same subject is a principal for one A-level student and a subsidiary
  /// for another, so this belongs on the link and not on `subjects`.
  static const roleCore = 'core';
  static const roleElective = 'elective';
  static const rolePrincipal = 'principal';
  static const roleSubsidiary = 'subsidiary';

  /// Why a candidate did not qualify. Named rather than implied, because a
  /// result slip that says "Result 2" without saying which rule failed is no
  /// use to a head teacher.
  static const reasonTooFewSubjects = 'Sat fewer than the required subjects';
  static const reasonMissingCompulsory = 'Missing a compulsory subject';
  static const reasonNoProjectWork = 'No Project Work score';
  static const reasonNothingAtD = 'Nothing at grade D or better';

  Future<void> _create(Database d, int version) async {
    await PosCoreSchema.create(d, productSalt: productSalt);

    // Level is on the class. One school teaches S1–S4 on the new curriculum
    // and S5–S6 on the aligned one, simultaneously, and will for years.
    await d.execute('''
      CREATE TABLE classes(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        level TEXT NOT NULL CHECK(level IN ('o','a')),
        year_group INTEGER NOT NULL DEFAULT 1,
        sort_order INTEGER NOT NULL DEFAULT 0)
    ''');

    // Teachers are records, not typed names, so a timetable clash is checked
    // by identity and a teacher's own timetable falls out of the same data.
    await d.execute('''
      CREATE TABLE teachers(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        phone TEXT NOT NULL DEFAULT '',
        photo_path TEXT,
        active INTEGER NOT NULL DEFAULT 1)
    ''');

    // `lin` is the **Learner Identification Number** — the number the ministry's
    // education management information system issues a learner, which follows
    // them from primary through to university and is what a UNEB registration
    // is matched against. It is stored as free text and never validated into a
    // shape: the format is the ministry's to change, and a school holding a
    // number the software refuses to accept is a school that cannot register
    // its candidates.
    await d.execute('''
      CREATE TABLE students(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        admission_no TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        class_id INTEGER REFERENCES classes(id),
        lin TEXT NOT NULL DEFAULT '',
        date_of_birth TEXT NOT NULL DEFAULT '',
        gender TEXT NOT NULL DEFAULT '',
        country TEXT NOT NULL DEFAULT '',
        guardian_name TEXT NOT NULL DEFAULT '',
        guardian_phone TEXT NOT NULL DEFAULT '',
        photo_path TEXT,
        active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL)
    ''');

    // `papers` is the column the abridged A-level curriculum moved. Biology
    // went from three papers to two in 2026; a subject that stores one mark
    // cannot record either shape correctly.
    await d.execute('''
      CREATE TABLE subjects(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL,
        name TEXT NOT NULL,
        level TEXT NOT NULL CHECK(level IN ('o','a')),
        compulsory INTEGER NOT NULL DEFAULT 0,
        papers INTEGER NOT NULL DEFAULT 1 CHECK(papers >= 1),
        -- Unique per level, not across the school. Biology is taught at both
        -- levels in the same building and is coded BIO in both, but they are
        -- not the same subject: S4 Biology is 80/20 with a single paper set,
        -- S6 Biology is 100% examination over two papers. A school-wide
        -- unique code would let a school enter one of them and not the other.
        UNIQUE(code, level))
    ''');

    // A-level combinations. Sets today; the validity rules are backlog.
    await d.execute('''
      CREATE TABLE combinations(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL DEFAULT '')
    ''');
    await d.execute('''
      CREATE TABLE combination_subjects(
        combination_id INTEGER NOT NULL
          REFERENCES combinations(id) ON DELETE CASCADE,
        subject_id INTEGER NOT NULL REFERENCES subjects(id) ON DELETE CASCADE,
        role TEXT NOT NULL DEFAULT 'principal',
        PRIMARY KEY(combination_id, subject_id))
    ''');

    await d.execute('''
      CREATE TABLE student_subjects(
        student_id INTEGER NOT NULL REFERENCES students(id) ON DELETE CASCADE,
        subject_id INTEGER NOT NULL REFERENCES subjects(id) ON DELETE CASCADE,
        role TEXT NOT NULL DEFAULT 'core'
          CHECK(role IN ('core','elective','principal','subsidiary')),
        PRIMARY KEY(student_id, subject_id))
    ''');

    // Terms are entities, not the free-text column the primary product uses.
    await d.execute('''
      CREATE TABLE terms(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        sort_key TEXT NOT NULL,
        current INTEGER NOT NULL DEFAULT 0)
    ''');

    // The weights, as data. O-level: CA 20 + Exam 80. A-level: Exam 100, until
    // 2028 gives it a coursework component too — at which point this is a row,
    // not a release.
    await d.execute('''
      CREATE TABLE assessment_components(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        level TEXT NOT NULL CHECK(level IN ('o','a')),
        name TEXT NOT NULL,
        weight REAL NOT NULL CHECK(weight > 0),
        sort_order INTEGER NOT NULL DEFAULT 0,
        UNIQUE(level, name))
    ''');

    // One row per student, per subject, per paper, per component, per term.
    await d.execute('''
      CREATE TABLE marks(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        student_id INTEGER NOT NULL REFERENCES students(id) ON DELETE CASCADE,
        subject_id INTEGER NOT NULL REFERENCES subjects(id) ON DELETE CASCADE,
        term_id INTEGER NOT NULL REFERENCES terms(id) ON DELETE CASCADE,
        component_id INTEGER NOT NULL
          REFERENCES assessment_components(id) ON DELETE CASCADE,
        paper INTEGER NOT NULL DEFAULT 1,
        score REAL NOT NULL,
        UNIQUE(student_id, subject_id, term_id, component_id, paper))
    ''');

    // Project Work is not a subject. It is assessed on its own, reported as a
    // standalone component on the certificate, and its absence invalidates the
    // whole UCE result rather than costing one grade.
    await d.execute('''
      CREATE TABLE project_work(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        student_id INTEGER NOT NULL REFERENCES students(id) ON DELETE CASCADE,
        term_id INTEGER NOT NULL REFERENCES terms(id) ON DELETE CASCADE,
        title TEXT NOT NULL DEFAULT '',
        score REAL NOT NULL,
        UNIQUE(student_id, term_id))
    ''');

    await d.execute('''
      CREATE TABLE grade_scales(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        level TEXT NOT NULL CHECK(level IN ('o','a')),
        name TEXT NOT NULL,
        active INTEGER NOT NULL DEFAULT 0)
    ''');
    await d.execute('''
      CREATE TABLE grade_bands(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        scale_id INTEGER NOT NULL REFERENCES grade_scales(id) ON DELETE CASCADE,
        name TEXT NOT NULL,
        min_score REAL NOT NULL,
        points REAL NOT NULL DEFAULT 0,
        descriptor TEXT NOT NULL DEFAULT '',
        sort_order INTEGER NOT NULL DEFAULT 0)
    ''');

    // Periods carry real times and a kind, so Break and Lunch draw as bands
    // across the whole timetable rather than as lessons nobody teaches.
    await d.execute('''
      CREATE TABLE periods(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        number INTEGER NOT NULL UNIQUE,
        starts_at TEXT NOT NULL,
        ends_at TEXT NOT NULL,
        kind TEXT NOT NULL DEFAULT 'lesson'
          CHECK(kind IN ('lesson','break','lunch')))
    ''');

    await d.execute('''
      CREATE TABLE timetable(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        class_id INTEGER NOT NULL REFERENCES classes(id) ON DELETE CASCADE,
        day INTEGER NOT NULL CHECK(day BETWEEN 1 AND 7),
        period_id INTEGER NOT NULL REFERENCES periods(id) ON DELETE CASCADE,
        subject_id INTEGER NOT NULL REFERENCES subjects(id) ON DELETE CASCADE,
        teacher_id INTEGER REFERENCES teachers(id) ON DELETE SET NULL,
        room TEXT NOT NULL DEFAULT '',
        UNIQUE(class_id, day, period_id))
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

    await d.execute('''
      CREATE TABLE attendance(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        student_id INTEGER NOT NULL REFERENCES students(id) ON DELETE CASCADE,
        on_date TEXT NOT NULL,
        status TEXT NOT NULL CHECK(status IN ('present','absent','late')),
        operator TEXT NOT NULL,
        UNIQUE(student_id, on_date))
    ''');

    await d.execute('''
      CREATE TABLE policy(
        id INTEGER PRIMARY KEY CHECK(id = 1),
        min_uce_subjects INTEGER NOT NULL DEFAULT 8,
        uce_pass_grade TEXT NOT NULL DEFAULT 'D',
        principals_counted INTEGER NOT NULL DEFAULT 3)
    ''');

    await d.execute('CREATE INDEX idx_students_class ON students(class_id)');
    await d.execute(
      'CREATE INDEX idx_marks_student ON marks(student_id, term_id)',
    );
    await d.execute(
      'CREATE INDEX idx_timetable_teacher ON timetable(teacher_id, day)',
    );

    await _seed(d);
  }

  /// Carries an existing school forward.
  ///
  /// Every step adds; none rewrites. A school that has been entering marks all
  /// term must find every one of them still there after an update, and the way
  /// to guarantee that is never to touch the rows.
  static Future<void> _upgrade(Database d, int from, int to) async {
    if (from < 2) {
      // Four particulars a register has always been asked for and this one
      // could not hold. Blank on an existing student rather than guessed:
      // inventing a nationality is worse than leaving the field empty.
      for (final column in const [
        'lin TEXT NOT NULL DEFAULT \'\'',
        'date_of_birth TEXT NOT NULL DEFAULT \'\'',
        'gender TEXT NOT NULL DEFAULT \'\'',
        'country TEXT NOT NULL DEFAULT \'\'',
      ]) {
        await d.execute('ALTER TABLE students ADD COLUMN $column');
      }
    }
  }

  /// Seeds what the curriculum currently *is*, all of it editable afterwards.
  static Future<void> _seed(Database d) async {
    await d.insert('policy', {'id': 1});

    // O-level: 20% school-based, 80% UNEB. A-level: 100% examination, because
    // continuous assessment has not reached UACE yet.
    for (final (level, name, weight, order) in const [
      (levelO, 'Continuous Assessment', 20.0, 0),
      (levelO, 'End of Cycle Examination', 80.0, 1),
      (levelA, 'Examination', 100.0, 0),
    ]) {
      await d.insert('assessment_components', {
        'level': level,
        'name': name,
        'weight': weight,
        'sort_order': order,
      });
    }

    await _seedScale(d, levelO, 'UNEB achievement levels (A–E)', achievement,
        active: true);
    await _seedScale(d, levelA, 'UACE principal (A–F)', uacePrincipal,
        active: true);
    await _seedScale(d, levelA, 'UACE subsidiary', uaceSubsidiary);

    // A plain school day. Times and breaks are the first thing an operator
    // edits, which is why they are rows.
    for (final (number, from, to, kind) in const [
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
    ]) {
      await d.insert('periods', {
        'number': number,
        'starts_at': from,
        'ends_at': to,
        'kind': kind,
      });
    }
  }

  static Future<void> _seedScale(
    Database d,
    String level,
    String name,
    List<SecondaryGradeBand> bands, {
    bool active = false,
  }) async {
    final scaleId = await d.insert('grade_scales', {
      'level': level,
      'name': name,
      'active': active ? 1 : 0,
    });
    for (var i = 0; i < bands.length; i++) {
      await d.insert('grade_bands', {
        'scale_id': scaleId,
        'name': bands[i].name,
        'min_score': bands[i].minScore,
        'points': bands[i].points,
        'descriptor': bands[i].descriptor,
        'sort_order': i,
      });
    }
  }

  /// O-level achievement levels.
  ///
  /// The thresholds are the **school's own**, not UNEB's. UNEB publishes no
  /// fixed percentage boundaries for A–E — grades come out of a standard-
  /// setting process per subject per year — so these are a sensible starting
  /// point for internal marking and nothing more. Saying so matters: a school
  /// told these were UNEB's would use them to predict a result they cannot
  /// predict.
  static const achievement = <SecondaryGradeBand>[
    SecondaryGradeBand('A', 80, 5, 'Exceptional'),
    SecondaryGradeBand('B', 70, 4, 'Outstanding'),
    SecondaryGradeBand('C', 60, 3, 'Satisfactory'),
    SecondaryGradeBand('D', 50, 2, 'Basic'),
    SecondaryGradeBand('E', 0, 1, 'Elementary'),
  ];

  /// A-level principal subjects, still on the points system for 2026 and until
  /// the 2028 reform.
  static const uacePrincipal = <SecondaryGradeBand>[
    SecondaryGradeBand('A', 80, 6, 'Principal pass'),
    SecondaryGradeBand('B', 70, 5, 'Principal pass'),
    SecondaryGradeBand('C', 60, 4, 'Principal pass'),
    SecondaryGradeBand('D', 50, 3, 'Principal pass'),
    SecondaryGradeBand('E', 40, 2, 'Minimum principal pass'),
    SecondaryGradeBand('O', 35, 1, 'Subsidiary pass'),
    SecondaryGradeBand('F', 0, 0, 'Fail'),
  ];

  /// General Paper and Subsidiary Maths/ICT. One point for anything from a
  /// distinction to a pass, zero for a fail — the whole scale is worth a
  /// single point.
  static const uaceSubsidiary = <SecondaryGradeBand>[
    SecondaryGradeBand('D1', 85, 1, 'Distinction'),
    SecondaryGradeBand('D2', 80, 1, 'Distinction'),
    SecondaryGradeBand('C3', 75, 1, 'Credit'),
    SecondaryGradeBand('C4', 70, 1, 'Credit'),
    SecondaryGradeBand('C5', 65, 1, 'Credit'),
    SecondaryGradeBand('C6', 60, 1, 'Credit'),
    SecondaryGradeBand('P7', 50, 1, 'Pass'),
    SecondaryGradeBand('P8', 40, 1, 'Pass'),
    SecondaryGradeBand('F9', 0, 0, 'Fail'),
  ];

  // ---------------------------------------------------------------- classes

  Future<int> addClass(
    String name, {
    required String level,
    int yearGroup = 1,
    int sortOrder = 0,
  }) async {
    if (name.trim().isEmpty) throw ArgumentError('A class needs a name');
    if (level != levelO && level != levelA) {
      throw ArgumentError('A secondary class is O-level or A-level');
    }
    return (await db).insert('classes', {
      'name': name.trim(),
      'level': level,
      'year_group': yearGroup,
      'sort_order': sortOrder,
    });
  }

  Future<List<Map<String, Object?>>> classes({String? level}) async =>
      (await db).query(
        'classes',
        where: level == null ? null : 'level = ?',
        whereArgs: level == null ? null : [level],
        orderBy: 'sort_order, name',
      );

  // --------------------------------------------------------------- teachers

  Future<int> addTeacher(String name, {String phone = ''}) async {
    if (name.trim().isEmpty) throw ArgumentError('A teacher needs a name');
    return (await db).insert('teachers', {
      'name': name.trim(),
      'phone': phone.trim(),
      'active': 1,
    });
  }

  Future<List<Map<String, Object?>>> teachers() async =>
      (await db).query('teachers', where: 'active = 1', orderBy: 'name');

  /// Photos are optional everywhere. The path is stored, never the bytes, and
  /// a person without one falls back to their initials — never a bundled
  /// silhouette, for the same reason no product ships a logo.
  Future<void> setTeacherPhoto(int teacherId, String? path) async =>
      (await db).update(
        'teachers',
        {'photo_path': path},
        where: 'id = ?',
        whereArgs: [teacherId],
      );

  Future<void> setStudentPhoto(int studentId, String? path) async =>
      (await db).update(
        'students',
        {'photo_path': path},
        where: 'id = ?',
        whereArgs: [studentId],
      );

  // --------------------------------------------------------------- students

  /// Gender is stored as typed, not as a code.
  ///
  /// The register offers Female and Male because those are the two the ministry
  /// returns ask for, but the column takes any text and blank is allowed — a
  /// school entering a hundred admissions on paper should never be stopped by
  /// this field, and a learner whose form is blank is recorded as blank.
  static const genders = ['Female', 'Male'];

  Future<int> addStudent({
    required String admissionNo,
    required String name,
    int? classId,
    String lin = '',
    String dateOfBirth = '',
    String gender = '',
    String country = '',
    String guardianName = '',
    String guardianPhone = '',
  }) async {
    if (admissionNo.trim().isEmpty) {
      throw ArgumentError('A student needs an admission number');
    }
    if (name.trim().isEmpty) throw ArgumentError('A student needs a name');
    return (await db).insert('students', {
      'admission_no': admissionNo.trim().toUpperCase(),
      'name': name.trim(),
      'class_id': classId,
      'lin': lin.trim().toUpperCase(),
      'date_of_birth': _asIsoDate(dateOfBirth),
      'gender': gender.trim(),
      'country': country.trim(),
      'guardian_name': guardianName.trim(),
      'guardian_phone': guardianPhone.trim(),
      'active': 1,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  /// Edits a student in place.
  ///
  /// Every field is optional and only what is passed is written, so editing a
  /// phone number cannot blank a date of birth — which is precisely what a
  /// whole-row update does when the dialog that built it did not know about a
  /// column.
  Future<void> updateStudent(
    int studentId, {
    String? admissionNo,
    String? name,
    int? classId,
    bool clearClass = false,
    String? lin,
    String? dateOfBirth,
    String? gender,
    String? country,
    String? guardianName,
    String? guardianPhone,
  }) async {
    if (admissionNo != null && admissionNo.trim().isEmpty) {
      throw ArgumentError('A student needs an admission number');
    }
    if (name != null && name.trim().isEmpty) {
      throw ArgumentError('A student needs a name');
    }
    final values = <String, Object?>{
      if (admissionNo != null) 'admission_no': admissionNo.trim().toUpperCase(),
      if (name != null) 'name': name.trim(),
      if (clearClass) 'class_id': null else if (classId != null)
        'class_id': classId,
      if (lin != null) 'lin': lin.trim().toUpperCase(),
      if (dateOfBirth != null) 'date_of_birth': _asIsoDate(dateOfBirth),
      if (gender != null) 'gender': gender.trim(),
      if (country != null) 'country': country.trim(),
      if (guardianName != null) 'guardian_name': guardianName.trim(),
      if (guardianPhone != null) 'guardian_phone': guardianPhone.trim(),
    };
    if (values.isEmpty) return;
    await (await db).update(
      'students',
      values,
      where: 'id = ?',
      whereArgs: [studentId],
    );
  }

  /// Dates go in as `YYYY-MM-DD` and come back sortable.
  ///
  /// A school will type `14/03/2009` because that is how a birth certificate
  /// reads, and storing that verbatim gives a column that sorts by day of the
  /// month. Anything that does not parse is kept exactly as typed rather than
  /// dropped: a date nobody can parse is still a date somebody wrote down.
  static String _asIsoDate(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return '';
    if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) return text;
    final slashed = RegExp(r'^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})$')
        .firstMatch(text);
    if (slashed != null) {
      final day = slashed.group(1)!.padLeft(2, '0');
      final month = slashed.group(2)!.padLeft(2, '0');
      return '${slashed.group(3)}-$month-$day';
    }
    return text;
  }

  /// Whole years, on today's date. Null when there is no usable date of birth —
  /// never zero, which would read as a newborn.
  static int? ageFrom(String? dateOfBirth, {DateTime? on}) {
    if (dateOfBirth == null || dateOfBirth.isEmpty) return null;
    final born = DateTime.tryParse(dateOfBirth);
    if (born == null) return null;
    final today = on ?? DateTime.now();
    var years = today.year - born.year;
    final hadBirthday =
        today.month > born.month ||
        (today.month == born.month && today.day >= born.day);
    if (!hadBirthday) years--;
    return years < 0 ? null : years;
  }

  /// The register, filtered.
  ///
  /// [classId] is the filter the register is actually used through: a school
  /// of six hundred is not a list anybody scrolls, and "S4 North" is how a
  /// class teacher thinks of the thirty they are looking for.
  Future<List<Map<String, Object?>>> students({
    String? query,
    String? level,
    int? classId,
  }) async => (await db).rawQuery(
    '''SELECT s.*, c.name AS class_name, c.level
       FROM students s LEFT JOIN classes c ON c.id = s.class_id
       WHERE s.active = 1
         AND (? = '' OR s.name LIKE ? OR s.admission_no LIKE ? OR s.lin LIKE ?)
         ${level == null ? '' : 'AND c.level = ?'}
         ${classId == null ? '' : 'AND s.class_id = ?'}
       ORDER BY s.name''',
    [
      query ?? '',
      '%${query ?? ''}%',
      '%${query ?? ''}%',
      '%${query ?? ''}%',
      if (level != null) level,
      if (classId != null) classId,
    ],
  );

  /// One student, with their class and their fee position for a term.
  ///
  /// Everything the profile panel shows in a single call, because a panel that
  /// fires five queries per selection is a panel that flickers through five
  /// states on every click.
  Future<StudentProfile?> studentProfile(int studentId, {int? termId}) async {
    final rows = await (await db).rawQuery(
      '''SELECT s.*, c.name AS class_name, c.level
         FROM students s LEFT JOIN classes c ON c.id = s.class_id
         WHERE s.id = ?''',
      [studentId],
    );
    if (rows.isEmpty) return null;
    final row = rows.first;

    final term = termId ?? (await currentTerm())?['id'] as int?;
    final billed = await feesDueFor(studentId, termId: term);
    final paid = await feesPaidBy(studentId, termId: term);

    return StudentProfile(
      id: studentId,
      name: (row['name'] ?? '') as String,
      admissionNo: (row['admission_no'] ?? '') as String,
      lin: (row['lin'] ?? '') as String,
      dateOfBirth: (row['date_of_birth'] ?? '') as String,
      gender: (row['gender'] ?? '') as String,
      country: (row['country'] ?? '') as String,
      guardianName: (row['guardian_name'] ?? '') as String,
      guardianPhone: (row['guardian_phone'] ?? '') as String,
      photoPath: row['photo_path'] as String?,
      classId: row['class_id'] as int?,
      className: (row['class_name'] ?? '') as String,
      level: (row['level'] ?? levelO) as String,
      subjectsTaken: (await subjectsOf(studentId)).length,
      feesBilled: billed,
      feesPaid: paid,
    );
  }

  // --------------------------------------------------------------- subjects

  Future<int> addSubject({
    required String code,
    required String name,
    required String level,
    bool compulsory = false,
    int papers = 1,
  }) async {
    if (code.trim().isEmpty) throw ArgumentError('A subject needs a code');
    if (name.trim().isEmpty) throw ArgumentError('A subject needs a name');
    if (level != levelO && level != levelA) {
      throw ArgumentError('A subject is O-level or A-level');
    }
    // Zero papers would leave a subject with nowhere to record a mark.
    if (papers < 1) throw ArgumentError('A subject has at least one paper');
    return (await db).insert('subjects', {
      'code': code.trim().toUpperCase(),
      'name': name.trim(),
      'level': level,
      'compulsory': compulsory ? 1 : 0,
      'papers': papers,
    });
  }

  Future<List<Map<String, Object?>>> subjects({String? level}) async =>
      (await db).query(
        'subjects',
        where: level == null ? null : 'level = ?',
        whereArgs: level == null ? null : [level],
        orderBy: 'compulsory DESC, name',
      );

  /// Changes how many papers a subject is examined in.
  ///
  /// Exists because this actually happened: the abridged A-level curriculum
  /// cut every subject to two papers for 2026, and Biology went from three to
  /// two. Marks already recorded against a paper that no longer exists are
  /// **kept**, not deleted — they are last year's real results.
  Future<void> setSubjectPapers(int subjectId, int papers) async {
    if (papers < 1) throw ArgumentError('A subject has at least one paper');
    await (await db).update(
      'subjects',
      {'papers': papers},
      where: 'id = ?',
      whereArgs: [subjectId],
    );
  }

  Future<void> takeSubject({
    required int studentId,
    required int subjectId,
    String role = roleCore,
  }) async {
    const roles = {roleCore, roleElective, rolePrincipal, roleSubsidiary};
    if (!roles.contains(role)) throw ArgumentError('Unknown subject role');
    await (await db).insert('student_subjects', {
      'student_id': studentId,
      'subject_id': subjectId,
      'role': role,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, Object?>>> subjectsOf(int studentId) async =>
      (await db).rawQuery(
        '''SELECT sub.*, ss.role
           FROM student_subjects ss
           JOIN subjects sub ON sub.id = ss.subject_id
           WHERE ss.student_id = ?
           ORDER BY ss.role, sub.name''',
        [studentId],
      );

  /// Puts a whole A-level combination on a student in one step.
  Future<void> takeCombination({
    required int studentId,
    required int combinationId,
  }) async {
    final rows = await (await db).query(
      'combination_subjects',
      where: 'combination_id = ?',
      whereArgs: [combinationId],
    );
    for (final row in rows) {
      await takeSubject(
        studentId: studentId,
        subjectId: row['subject_id'] as int,
        role: row['role'] as String,
      );
    }
  }

  Future<int> addCombination(String code, {String name = ''}) async {
    if (code.trim().isEmpty) throw ArgumentError('A combination needs a code');
    return (await db).insert('combinations', {
      'code': code.trim().toUpperCase(),
      'name': name.trim(),
    });
  }

  Future<void> addCombinationSubject({
    required int combinationId,
    required int subjectId,
    String role = rolePrincipal,
  }) async => (await db).insert('combination_subjects', {
    'combination_id': combinationId,
    'subject_id': subjectId,
    'role': role,
  }, conflictAlgorithm: ConflictAlgorithm.replace);

  Future<List<Map<String, Object?>>> combinations() async =>
      (await db).rawQuery(
        '''SELECT c.*, COUNT(cs.subject_id) AS subject_count
           FROM combinations c
           LEFT JOIN combination_subjects cs ON cs.combination_id = c.id
           GROUP BY c.id ORDER BY c.code''',
      );

  // ------------------------------------------------------------------ terms

  Future<int> addTerm(String name, {String? sortKey, bool current = false})
  async {
    if (name.trim().isEmpty) throw ArgumentError('A term needs a name');
    final d = await db;
    if (current) await d.update('terms', {'current': 0});
    return d.insert('terms', {
      'name': name.trim(),
      'sort_key': (sortKey ?? name).trim(),
      'current': current ? 1 : 0,
    });
  }

  /// Chronological, oldest first.
  ///
  /// A term selector that reads "Term 3, Term 2, Term 1" from left to right
  /// makes a bursar hesitate every single time. Newest-first would only pay
  /// off once a school has years of history, and by then the current term is
  /// preselected anyway.
  Future<List<Map<String, Object?>>> terms() async =>
      (await db).query('terms', orderBy: 'sort_key');

  Future<Map<String, Object?>?> currentTerm() async {
    final rows = await (await db).query(
      'terms',
      where: 'current = 1',
      limit: 1,
    );
    if (rows.isNotEmpty) return rows.first;
    // Nothing marked current: the latest term is the best guess.
    final any = await terms();
    return any.isEmpty ? null : any.last;
  }

  // ------------------------------------------------------------- components

  Future<List<AssessmentComponent>> componentsFor(String level) async {
    final rows = await (await db).query(
      'assessment_components',
      where: 'level = ?',
      whereArgs: [level],
      orderBy: 'sort_order',
    );
    return [
      for (final row in rows)
        AssessmentComponent(
          id: row['id'] as int,
          name: row['name'] as String,
          weight: (row['weight'] as num).toDouble(),
        ),
    ];
  }

  /// Changes a component's weight.
  ///
  /// The 2028 A-level reform is a coursework component at 20% and an
  /// examination at 80%. When it lands, that is two rows edited here — not a
  /// release.
  Future<void> setComponentWeight(int componentId, double weight) async {
    if (weight <= 0 || weight > 100) {
      throw ArgumentError('A weight outside 0–100 is a typo');
    }
    await (await db).update(
      'assessment_components',
      {'weight': weight},
      where: 'id = ?',
      whereArgs: [componentId],
    );
  }

  Future<int> addComponent({
    required String level,
    required String name,
    required double weight,
  }) async {
    if (weight <= 0 || weight > 100) {
      throw ArgumentError('A weight outside 0–100 is a typo');
    }
    return (await db).insert('assessment_components', {
      'level': level,
      'name': name.trim(),
      'weight': weight,
      'sort_order': 99,
    });
  }

  // ------------------------------------------------------------------ marks

  Future<void> saveMark({
    required int studentId,
    required int subjectId,
    required int termId,
    required int componentId,
    required double score,
    int paper = 1,
  }) async {
    if (score < 0 || score > 100) {
      throw ArgumentError('A score must be between 0 and 100');
    }
    if (paper < 1) throw ArgumentError('Papers are numbered from 1');
    await (await db).insert('marks', {
      'student_id': studentId,
      'subject_id': subjectId,
      'term_id': termId,
      'component_id': componentId,
      'paper': paper,
      'score': score,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Writes a screenful of marks in one transaction.
  ///
  /// The grid is typed across a whole class before anybody looks up, and the
  /// save has to be all-or-nothing: thirty rows half-written because the
  /// twenty-first was a typo is worse than nothing written at all. A null
  /// value **clears** that mark rather than storing a zero, which is how a
  /// mark entered against the wrong student is taken back.
  Future<int> saveMarks({
    required int termId,
    required int componentId,
    required int paper,
    required Map<(int studentId, int subjectId), double?> marks,
  }) async {
    if (paper < 1) throw ArgumentError('Papers are numbered from 1');
    for (final score in marks.values) {
      if (score != null && (score < 0 || score > 100)) {
        throw ArgumentError('A score must be between 0 and 100');
      }
    }

    final d = await db;
    var written = 0;
    await d.transaction((txn) async {
      for (final entry in marks.entries) {
        final (studentId, subjectId) = entry.key;
        if (entry.value == null) {
          written += await txn.delete(
            'marks',
            where:
                'student_id = ? AND subject_id = ? AND term_id = ? '
                'AND component_id = ? AND paper = ?',
            whereArgs: [studentId, subjectId, termId, componentId, paper],
          );
        } else {
          await txn.insert('marks', {
            'student_id': studentId,
            'subject_id': subjectId,
            'term_id': termId,
            'component_id': componentId,
            'paper': paper,
            'score': entry.value,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
          written++;
        }
      }
    });
    return written;
  }

  Future<void> deleteMark({
    required int studentId,
    required int subjectId,
    required int termId,
    required int componentId,
    int paper = 1,
  }) async => (await db).delete(
    'marks',
    where:
        'student_id = ? AND subject_id = ? AND term_id = ? '
        'AND component_id = ? AND paper = ?',
    whereArgs: [studentId, subjectId, termId, componentId, paper],
  );

  Future<List<Map<String, Object?>>> marksFor({
    required int studentId,
    required int termId,
  }) async => (await db).query(
    'marks',
    where: 'student_id = ? AND term_id = ?',
    whereArgs: [studentId, termId],
  );

  // ----------------------------------------------------------- project work

  Future<void> saveProjectWork({
    required int studentId,
    required int termId,
    required double score,
    String title = '',
  }) async {
    if (score < 0 || score > 100) {
      throw ArgumentError('A score must be between 0 and 100');
    }
    await (await db).insert('project_work', {
      'student_id': studentId,
      'term_id': termId,
      'title': title.trim(),
      'score': score,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<Map<String, Object?>?> projectWorkFor(int studentId, int termId)
  async {
    final rows = await (await db).query(
      'project_work',
      where: 'student_id = ? AND term_id = ?',
      whereArgs: [studentId, termId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  // ----------------------------------------------------------- grade scales

  Future<GradeScale> activeScale(String level, {String? named}) async {
    final d = await db;
    final scales = await d.query(
      'grade_scales',
      where: named == null ? 'level = ? AND active = 1' : 'level = ? AND name = ?',
      whereArgs: named == null ? [level] : [level, named],
      limit: 1,
    );
    if (scales.isEmpty) {
      return const GradeScale(id: 0, name: 'None', bands: []);
    }
    return GradeScale(
      id: scales.first['id'] as int,
      name: scales.first['name'] as String,
      bands: await bandsOf(scales.first['id'] as int),
    );
  }

  /// The subsidiary scale, looked up by level rather than by the active flag —
  /// General Paper and Sub-Maths are graded on their own ladder alongside the
  /// principal one, not instead of it.
  Future<GradeScale> subsidiaryScale() async {
    final d = await db;
    final scales = await d.query(
      'grade_scales',
      where: "level = ? AND name LIKE '%subsidiary%'",
      whereArgs: [levelA],
      limit: 1,
    );
    if (scales.isEmpty) return activeScale(levelA);
    return GradeScale(
      id: scales.first['id'] as int,
      name: scales.first['name'] as String,
      bands: await bandsOf(scales.first['id'] as int),
    );
  }

  Future<List<SecondaryGradeBand>> bandsOf(int scaleId) async {
    final rows = await (await db).query(
      'grade_bands',
      where: 'scale_id = ?',
      whereArgs: [scaleId],
      orderBy: 'sort_order',
    );
    return [
      for (final row in rows)
        SecondaryGradeBand(
          row['name'] as String,
          (row['min_score'] as num).toDouble(),
          (row['points'] as num).toDouble(),
          (row['descriptor'] ?? '') as String,
        ),
    ];
  }

  Future<List<Map<String, Object?>>> gradeScales({String? level}) async =>
      (await db).query(
        'grade_scales',
        where: level == null ? null : 'level = ?',
        whereArgs: level == null ? null : [level],
        orderBy: 'level, name',
      );

  Future<void> setBandMinimum(int scaleId, String name, double minScore) async {
    if (minScore < 0 || minScore > 100) {
      throw ArgumentError('A threshold outside 0–100 is a typo');
    }
    final bands = await bandsOf(scaleId);
    final index = bands.indexWhere((b) => b.name == name);
    if (index < 0) throw ArgumentError('No band called "$name"');

    final above = index == 0 ? 100.0 : bands[index - 1].minScore;
    final below = index == bands.length - 1 ? -1.0 : bands[index + 1].minScore;
    if (minScore >= above || minScore <= below) {
      throw ArgumentError(
        'That would overlap the band above or below it. '
        'Keep thresholds in descending order.',
      );
    }
    await (await db).update(
      'grade_bands',
      {'min_score': minScore},
      where: 'scale_id = ? AND name = ?',
      whereArgs: [scaleId, name],
    );
  }

  // -------------------------------------------------------------- timetable

  Future<List<Map<String, Object?>>> periods() async =>
      (await db).query('periods', orderBy: 'number');

  Future<int> addPeriod({
    required int number,
    required String startsAt,
    required String endsAt,
    String kind = 'lesson',
  }) async {
    if (startsAt.compareTo(endsAt) >= 0) {
      throw ArgumentError('A period has to end after it starts');
    }
    return (await db).insert('periods', {
      'number': number,
      'starts_at': startsAt,
      'ends_at': endsAt,
      'kind': kind,
    });
  }

  Future<void> setPeriodTimes(
    int periodId, {
    required String startsAt,
    required String endsAt,
    String? kind,
  }) async {
    if (startsAt.compareTo(endsAt) >= 0) {
      throw ArgumentError('A period has to end after it starts');
    }
    await (await db).update(
      'periods',
      {'starts_at': startsAt, 'ends_at': endsAt, if (kind != null) 'kind': kind},
      where: 'id = ?',
      whereArgs: [periodId],
    );
  }

  Future<List<Map<String, Object?>>> timetableFor(int classId) async =>
      (await db).rawQuery(
        '''SELECT t.*, sub.name AS subject_name, sub.code AS subject_code,
                  tea.name AS teacher_name, p.number AS period_number
           FROM timetable t
           JOIN subjects sub ON sub.id = t.subject_id
           JOIN periods p ON p.id = t.period_id
           LEFT JOIN teachers tea ON tea.id = t.teacher_id
           WHERE t.class_id = ?
           ORDER BY t.day, p.number''',
        [classId],
      );

  /// One teacher's own timetable — the sheet they are actually handed.
  ///
  /// Falls straight out of the same rows now that teachers are records rather
  /// than typed names, which is most of the reason they became records.
  Future<List<Map<String, Object?>>> timetableForTeacher(int teacherId) async =>
      (await db).rawQuery(
        '''SELECT t.*, sub.name AS subject_name, sub.code AS subject_code,
                  c.name AS class_name, p.number AS period_number
           FROM timetable t
           JOIN subjects sub ON sub.id = t.subject_id
           JOIN classes c ON c.id = t.class_id
           JOIN periods p ON p.id = t.period_id
           WHERE t.teacher_id = ?
           ORDER BY t.day, p.number''',
        [teacherId],
      );

  /// The class this teacher is already in at that time, if any.
  ///
  /// A timetable's one hard constraint, and the one thing a paper timetable
  /// cannot check for itself: each class's page looks right on its own, and
  /// the clash only appears on the morning it happens.
  Future<String?> teacherClash({
    required int teacherId,
    required int day,
    required int periodId,
    required int exceptClassId,
  }) async {
    final rows = await (await db).rawQuery(
      '''SELECT c.name FROM timetable t JOIN classes c ON c.id = t.class_id
         WHERE t.teacher_id = ? AND t.day = ? AND t.period_id = ?
           AND t.class_id <> ? LIMIT 1''',
      [teacherId, day, periodId, exceptClassId],
    );
    return rows.isEmpty ? null : rows.first['name'] as String;
  }

  Future<void> setTimetableSlot({
    required int classId,
    required int day,
    required int periodId,
    required int subjectId,
    int? teacherId,
    String room = '',
  }) async {
    final period = await (await db).query(
      'periods',
      where: 'id = ?',
      whereArgs: [periodId],
      limit: 1,
    );
    if (period.isEmpty) throw ArgumentError('No such period');
    if (period.first['kind'] != 'lesson') {
      // Nobody teaches through lunch. Blocking it here rather than hiding the
      // row keeps break times visible on the printed timetable, which is what
      // they are there for.
      throw ArgumentError('That period is a ${period.first['kind']}');
    }
    await (await db).insert('timetable', {
      'class_id': classId,
      'day': day,
      'period_id': periodId,
      'subject_id': subjectId,
      'teacher_id': teacherId,
      'room': room.trim(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> clearTimetableSlot({
    required int classId,
    required int day,
    required int periodId,
  }) async => (await db).delete(
    'timetable',
    where: 'class_id = ? AND day = ? AND period_id = ?',
    whereArgs: [classId, day, periodId],
  );

  // -------------------------------------------------------------- reporting

  /// Everything one result slip needs, with the arithmetic already done.
  ///
  /// Returns null when the student has no marks at all this term — a partial
  /// term is not a result, and printing one would be inventing a document.
  Future<ResultSlip?> resultSlipFor({
    required int studentId,
    required int termId,
  }) async {
    final d = await db;

    final rows = await d.rawQuery(
      '''SELECT s.id, s.name, s.admission_no, s.photo_path,
                c.name AS class_name, c.level
         FROM students s LEFT JOIN classes c ON c.id = s.class_id
         WHERE s.id = ?''',
      [studentId],
    );
    if (rows.isEmpty) return null;
    final level = (rows.first['level'] ?? levelO) as String;

    final term = await d.query(
      'terms',
      where: 'id = ?',
      whereArgs: [termId],
      limit: 1,
    );

    final components = await componentsFor(level);
    final principalScale = await activeScale(level);
    final subsidiary = level == levelA ? await subsidiaryScale() : null;
    final policy = await this.policy();

    final marks = await marksFor(studentId: studentId, termId: termId);
    if (marks.isEmpty) return null;

    final taken = await subjectsOf(studentId);

    final lines = <ResultLine>[];
    for (final subject in taken) {
      final subjectId = subject['id'] as int;
      final mine = marks.where((m) => m['subject_id'] == subjectId).toList();
      if (mine.isEmpty) continue;

      final role = (subject['role'] ?? roleCore) as String;
      final papers = subject['papers'] as int;

      // Papers first, then components. A subject's mark for a component is the
      // mean of its papers — Biology's two papers must not be averaged as if
      // there were still three, which is why the count is read from the
      // subject rather than assumed.
      final perComponent = <int, double>{};
      for (final component in components) {
        final scores = mine
            .where((m) => m['component_id'] == component.id)
            .map((m) => (m['score'] as num).toDouble())
            .toList();
        if (scores.isEmpty) continue;
        perComponent[component.id] =
            scores.reduce((a, b) => a + b) / scores.length;
      }
      if (perComponent.isEmpty) continue;

      final weighted = weightedMark(components, perComponent);
      final scale = role == roleSubsidiary && subsidiary != null
          ? subsidiary
          : principalScale;

      lines.add((
        subject: subject['name'] as String,
        code: subject['code'] as String,
        role: role,
        papersExpected: papers,
        papersMarked: mine.map((m) => m['paper']).toSet().length,
        components: {
          for (final component in components)
            if (perComponent[component.id] case final score?)
              component.name: score,
        },
        mark: weighted,
        grade: scale.gradeFor(weighted),
        points: scale.pointsFor(weighted),
      ));
    }

    final project = await projectWorkFor(studentId, termId);

    return ResultSlip(
      studentName: rows.first['name'] as String,
      admissionNo: rows.first['admission_no'] as String,
      className: (rows.first['class_name'] ?? '') as String,
      photoPath: rows.first['photo_path'] as String?,
      level: level,
      termName: term.isEmpty ? '' : term.first['name'] as String,
      lines: lines,
      projectWorkScore: project == null
          ? null
          : (project['score'] as num).toDouble(),
      projectWorkTitle: (project?['title'] ?? '') as String,
      minSubjects: policy.minUceSubjects,
      passGrade: policy.ucePassGrade,
      principalsCounted: policy.principalsCounted,
      compulsoryMissing: await _missingCompulsory(studentId, level),
    );
  }

  /// A class placed in order, for one term.
  ///
  /// **What "in order" means differs by level, and the difference is not
  /// cosmetic.** An O-level class is ordered by average mark, because the
  /// competency curriculum removed the aggregate and there is nothing else to
  /// order by. An A-level class is ordered by UACE points, which is the number
  /// the whole level is read for. Ordering both by the same number would put a
  /// meaningless figure at the top of one of them.
  ///
  /// Ties **share a position** — two students on 68.4 are both second, and the
  /// next is fourth. Breaking a tie arbitrarily invents a difference between
  /// two identical results, and the student who came out lower would be right
  /// to ask why.
  ///
  /// Students with no marks are returned with a null position rather than
  /// dropped. A class list that quietly loses the four candidates nobody has
  /// marked yet is how those four stay unmarked.
  Future<List<RankedResult>> classRanking({
    required int classId,
    required int termId,
  }) async {
    final roll = await students(classId: classId);

    final rows = <({
      int studentId,
      String name,
      String admissionNo,
      String? photoPath,
      ResultSlip? slip,
    })>[];
    for (final student in roll) {
      final id = student['id'] as int;
      rows.add((
        studentId: id,
        name: (student['name'] ?? '') as String,
        admissionNo: (student['admission_no'] ?? '') as String,
        photoPath: student['photo_path'] as String?,
        slip: await resultSlipFor(studentId: id, termId: termId),
      ));
    }

    double? scoreOf(ResultSlip? slip) => slip == null
        ? null
        : slip.isALevel
        ? slip.uacePoints.toDouble()
        : slip.average;

    final ranked = rows.where((r) => r.slip != null).toList()
      ..sort((a, b) => scoreOf(b.slip)!.compareTo(scoreOf(a.slip)!));
    final unranked = rows.where((r) => r.slip == null).toList()
      ..sort((a, b) => a.name.compareTo(b.name));

    final out = <RankedResult>[];
    var position = 0;
    double? previous;
    for (final (index, row) in ranked.indexed) {
      final score = scoreOf(row.slip)!;
      // Competition ranking: equal scores share a place and the next one skips.
      if (previous == null || score != previous) position = index + 1;
      previous = score;
      out.add((
        studentId: row.studentId,
        name: row.name,
        admissionNo: row.admissionNo,
        photoPath: row.photoPath,
        slip: row.slip,
        score: score,
        position: position,
      ));
    }
    for (final row in unranked) {
      out.add((
        studentId: row.studentId,
        name: row.name,
        admissionNo: row.admissionNo,
        photoPath: row.photoPath,
        slip: null,
        score: null,
        position: null,
      ));
    }
    return out;
  }

  /// The one-glance figures, for a term.
  ///
  /// Deliberately a mix of the three things a head teacher is answerable for —
  /// who is here, what has been marked, and what has been paid — rather than
  /// six variations on enrolment. The awkward numbers are on it on purpose:
  /// unmarked papers and missing project work are what turn into a Result 2
  /// in November, and they are invisible until somebody prints a slip.
  Future<SchoolSummary> dashboardSummary({int? termId}) async {
    final d = await db;
    final term = termId ?? (await currentTerm())?['id'] as int?;
    final termRow = term == null
        ? null
        : (await d.query('terms', where: 'id = ?', whereArgs: [term], limit: 1))
              .firstOrNull;

    Future<int> count(String sql, [List<Object?> args = const []]) async =>
        ((await d.rawQuery(sql, args)).first.values.first ?? 0) as int;
    Future<double> sum(String sql, [List<Object?> args = const []]) async =>
        (((await d.rawQuery(sql, args)).first.values.first ?? 0) as num)
            .toDouble();

    final byLevel = await d.rawQuery(
      '''SELECT c.level AS level, COUNT(*) AS n
         FROM students s JOIN classes c ON c.id = s.class_id
         WHERE s.active = 1 GROUP BY c.level''',
    );
    var oLevel = 0, aLevel = 0;
    for (final row in byLevel) {
      if (row['level'] == levelA) {
        aLevel = row['n'] as int;
      } else {
        oLevel = row['n'] as int;
      }
    }

    final today = DateTime.now();
    final day = DateTime(today.year, today.month, today.day).toIso8601String();
    final attendance = await d.rawQuery(
      'SELECT status, COUNT(*) AS n FROM attendance WHERE on_date = ? '
      'GROUP BY status',
      [day],
    );
    final roll = {
      for (final row in attendance) row['status'] as String: row['n'] as int,
    };

    // Billed is per student, not per class: a fee item of 720,000 against S4
    // North is 720,000 owed by each of the thirty in it.
    final billed = term == null
        ? 0.0
        : await sum(
            '''SELECT COALESCE(SUM(f.amount), 0)
               FROM fee_items f
               JOIN students s ON s.class_id = f.class_id AND s.active = 1
               WHERE f.term_id = ?''',
            [term],
          );
    final collected = term == null
        ? 0.0
        : await sum(
            'SELECT COALESCE(SUM(amount), 0) FROM fee_payments WHERE term_id = ?',
            [term],
          );

    return (
      termName: (termRow?['name'] ?? '') as String,
      termId: term,
      students: oLevel + aLevel + await count(
        'SELECT COUNT(*) FROM students WHERE active = 1 AND class_id IS NULL',
      ),
      oLevelStudents: oLevel,
      aLevelStudents: aLevel,
      classes: await count('SELECT COUNT(*) FROM classes'),
      teachers: await count('SELECT COUNT(*) FROM teachers WHERE active = 1'),
      subjects: await count('SELECT COUNT(*) FROM subjects'),
      presentToday: roll['present'] ?? 0,
      absentToday: roll['absent'] ?? 0,
      lateToday: roll['late'] ?? 0,
      marksEntered: term == null
          ? 0
          : await count('SELECT COUNT(*) FROM marks WHERE term_id = ?', [term]),
      feesBilled: billed,
      feesCollected: collected,
      // O-level candidates who have been marked this term but have no Project
      // Work score. Every one of them is a Result 2 waiting to happen, and the
      // rule that does it is invisible on any screen except a printed slip.
      withoutProjectWork: term == null
          ? 0
          : await count(
              '''SELECT COUNT(DISTINCT s.id)
                 FROM students s
                 JOIN classes c ON c.id = s.class_id AND c.level = ?
                 JOIN marks m ON m.student_id = s.id AND m.term_id = ?
                 WHERE s.active = 1 AND s.id NOT IN (
                   SELECT student_id FROM project_work WHERE term_id = ?)''',
              [levelO, term, term],
            ),
    );
  }

  Future<List<String>> _missingCompulsory(int studentId, String level) async {
    final rows = await (await db).rawQuery(
      '''SELECT sub.name FROM subjects sub
         WHERE sub.level = ? AND sub.compulsory = 1
           AND sub.id NOT IN (
             SELECT subject_id FROM student_subjects WHERE student_id = ?)
         ORDER BY sub.name''',
      [level, studentId],
    );
    return [for (final row in rows) row['name'] as String];
  }

  /// Combines component scores by their weights.
  ///
  /// A **missing component is missing, not zero.** The weights of whatever is
  /// present are re-normalised, so an O-level subject whose continuous
  /// assessment has not been submitted reports the exam mark it actually has
  /// rather than 80% of it. Scoring the gap as zero would fail a whole cohort
  /// on a clerical delay.
  static double weightedMark(
    List<AssessmentComponent> components,
    Map<int, double> scores,
  ) {
    var weighted = 0.0;
    var totalWeight = 0.0;
    for (final component in components) {
      final score = scores[component.id];
      if (score == null) continue;
      weighted += score * component.weight;
      totalWeight += component.weight;
    }
    if (totalWeight == 0) return 0;
    return (weighted / totalWeight * 100).roundToDouble() / 100;
  }

  Future<SecondaryPolicy> policy() async {
    final rows = await (await db).query('policy', limit: 1);
    if (rows.isEmpty) {
      return const SecondaryPolicy(
        minUceSubjects: 8,
        ucePassGrade: 'D',
        principalsCounted: 3,
      );
    }
    return SecondaryPolicy(
      minUceSubjects: rows.first['min_uce_subjects'] as int,
      ucePassGrade: rows.first['uce_pass_grade'] as String,
      principalsCounted: rows.first['principals_counted'] as int,
    );
  }

  // ------------------------------------------------------------------ fees

  Future<String> nextReceiptNo() async {
    final d = await db;
    final t = DateTime.now();
    final stamp =
        '${t.year}${t.month.toString().padLeft(2, '0')}'
        '${t.day.toString().padLeft(2, '0')}';
    final rows = await d.rawQuery(
      'SELECT COUNT(*) AS n FROM fee_payments WHERE receipt_no LIKE ?',
      ['RCP-$stamp-%'],
    );
    final n = ((rows.first['n'] ?? 0) as int) + 1;
    return 'RCP-$stamp-${n.toString().padLeft(4, '0')}';
  }

  Future<int> addFeeItem({
    int? classId,
    int? termId,
    required String name,
    required double amount,
  }) async {
    if (amount < 0) throw ArgumentError('A fee cannot be negative');
    return (await db).insert('fee_items', {
      'class_id': classId,
      'term_id': termId,
      'name': name.trim(),
      'amount': amount,
    });
  }

  Future<double> feesDueFor(int studentId, {int? termId}) async {
    final rows = await (await db).rawQuery(
      '''SELECT COALESCE(SUM(f.amount), 0) AS due
         FROM fee_items f
         JOIN students s ON s.class_id = f.class_id
         WHERE s.id = ? ${termId == null ? '' : 'AND f.term_id = ?'}''',
      [studentId, if (termId != null) termId],
    );
    return ((rows.first['due'] ?? 0) as num).toDouble();
  }

  Future<double> feesPaidBy(int studentId, {int? termId}) async {
    final rows = await (await db).rawQuery(
      'SELECT COALESCE(SUM(amount), 0) AS paid FROM fee_payments '
      'WHERE student_id = ? ${termId == null ? '' : 'AND term_id = ?'}',
      [studentId, if (termId != null) termId],
    );
    return ((rows.first['paid'] ?? 0) as num).toDouble();
  }

  Future<double> balanceFor(int studentId, {int? termId}) async =>
      await feesDueFor(studentId, termId: termId) -
      await feesPaidBy(studentId, termId: termId);

  Future<String> takeFeePayment({
    required int studentId,
    required double amount,
    required String method,
    required String operator,
    int? termId,
  }) async {
    if (amount <= 0) throw ArgumentError('Amount must be greater than zero');
    final d = await db;
    final receiptNo = await nextReceiptNo();

    await d.insert('fee_payments', {
      'student_id': studentId,
      'term_id': termId,
      'receipt_no': receiptNo,
      'amount': amount,
      'method': method,
      'operator': operator,
      'at': DateTime.now().toIso8601String(),
    });

    await Ledger.post(
      type: 'fee',
      ref: receiptNo,
      memo: 'School fees',
      operator: operator,
      lines: [
        {
          'account': Ledger.channelAccount(method),
          'debit': amount,
          'credit': 0.0,
        },
        {'account': Ledger.salesRevenue, 'debit': 0.0, 'credit': amount},
      ],
    );

    await PosCoreSchema.audit(
      d,
      operator: operator,
      action: 'fee-payment',
      details: '$receiptNo, student $studentId, $amount',
    );
    return receiptNo;
  }

  // ------------------------------------------------------------- attendance

  Future<void> markAttendance({
    required int studentId,
    required DateTime date,
    required String status,
    required String operator,
  }) async {
    final day = DateTime(date.year, date.month, date.day).toIso8601String();
    await (await db).insert('attendance', {
      'student_id': studentId,
      'on_date': day,
      'status': status,
      'operator': operator,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, Object?>>> attendanceOn(
    DateTime date, {
    int? classId,
  }) async {
    final day = DateTime(date.year, date.month, date.day).toIso8601String();
    return (await db).rawQuery(
      '''SELECT s.id, s.name, s.admission_no, s.photo_path, a.status
         FROM students s
         LEFT JOIN attendance a ON a.student_id = s.id AND a.on_date = ?
         WHERE s.active = 1 ${classId == null ? '' : 'AND s.class_id = ?'}
         ORDER BY s.name''',
      [day, if (classId != null) classId],
    );
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}

/// One row of a grading scale.
class SecondaryGradeBand {
  const SecondaryGradeBand(
    this.name,
    this.minScore,
    this.points, [
    this.descriptor = '',
  ]);

  final String name;
  final double minScore;

  /// Points, where the scale has them. A-level principals run 6 down to 0;
  /// subsidiaries are worth 1 or nothing.
  final double points;

  /// "Exceptional", "Minimum principal pass". The descriptor is half the point
  /// of a competency scale — a bare letter says nothing about competence.
  final String descriptor;
}

class GradeScale {
  const GradeScale({
    required this.id,
    required this.name,
    required this.bands,
  });

  final int id;
  final String name;
  final List<SecondaryGradeBand> bands;

  String gradeFor(double score) {
    for (final band in bands) {
      if (score >= band.minScore) return band.name;
    }
    return bands.isEmpty ? score.round().toString() : bands.last.name;
  }

  double pointsFor(double score) {
    for (final band in bands) {
      if (score >= band.minScore) return band.points;
    }
    return 0;
  }

  String descriptorFor(double score) {
    for (final band in bands) {
      if (score >= band.minScore) return band.descriptor;
    }
    return '';
  }
}

class AssessmentComponent {
  const AssessmentComponent({
    required this.id,
    required this.name,
    required this.weight,
  });

  final int id;
  final String name;
  final double weight;
}

class SecondaryPolicy {
  const SecondaryPolicy({
    required this.minUceSubjects,
    required this.ucePassGrade,
    required this.principalsCounted,
  });

  /// Eight, under the current curriculum. A rule, not a constant, because it
  /// is exactly the sort of thing that moves.
  final int minUceSubjects;
  final String ucePassGrade;
  final int principalsCounted;
}

/// One student's particulars, and where they stand on fees.
class StudentProfile {
  const StudentProfile({
    required this.id,
    required this.name,
    required this.admissionNo,
    required this.lin,
    required this.dateOfBirth,
    required this.gender,
    required this.country,
    required this.guardianName,
    required this.guardianPhone,
    required this.photoPath,
    required this.classId,
    required this.className,
    required this.level,
    required this.subjectsTaken,
    required this.feesBilled,
    required this.feesPaid,
  });

  final int id;
  final String name;
  final String admissionNo;

  /// Learner Identification Number — the ministry's number for this learner,
  /// as issued. Blank until a school has it, which is the normal state for a
  /// new admission.
  final String lin;

  /// `YYYY-MM-DD` where it parsed, otherwise whatever was typed.
  final String dateOfBirth;
  final String gender;
  final String country;
  final String guardianName;
  final String guardianPhone;
  final String? photoPath;
  final int? classId;
  final String className;
  final String level;
  final int subjectsTaken;

  final double feesBilled;
  final double feesPaid;

  int? get age => SecondaryDatabase.ageFrom(dateOfBirth);

  double get feesBalance => feesBilled - feesPaid;

  bool get isALevel => level == SecondaryDatabase.levelA;

  /// "Paid", "Part paid", "Unpaid", "Overpaid", or "Nothing billed".
  ///
  /// **Nothing billed is its own answer.** A student in a class with no fee
  /// items has not paid, but calling that "Unpaid" points a bursar at the
  /// student when the thing that is missing is the fee structure.
  String get feeStatus {
    if (feesBilled <= 0) return feesPaid > 0 ? 'Overpaid' : 'Nothing billed';
    if (feesPaid <= 0) return 'Unpaid';
    if (feesPaid >= feesBilled) {
      return feesPaid > feesBilled ? 'Overpaid' : 'Paid';
    }
    return 'Part paid';
  }

  bool get owes => feesBalance > 0;
}

/// A term's figures for the whole school.
typedef SchoolSummary = ({
  String termName,
  int? termId,
  int students,
  int oLevelStudents,
  int aLevelStudents,
  int classes,
  int teachers,
  int subjects,
  int presentToday,
  int absentToday,
  int lateToday,
  int marksEntered,
  double feesBilled,
  double feesCollected,
  int withoutProjectWork,
});

/// One line of a ranked class list.
///
/// [position] and [score] are null for a student with no marks this term —
/// present on the list, not placed on it.
typedef RankedResult = ({
  int studentId,
  String name,
  String admissionNo,
  String? photoPath,
  ResultSlip? slip,
  double? score,
  int? position,
});

typedef ResultLine = ({
  String subject,
  String code,
  String role,
  int papersExpected,
  int papersMarked,
  Map<String, double> components,
  double mark,
  String grade,
  double points,
});

/// One term's results for one student, with every rule already applied.
class ResultSlip {
  const ResultSlip({
    required this.studentName,
    required this.admissionNo,
    required this.className,
    required this.photoPath,
    required this.level,
    required this.termName,
    required this.lines,
    required this.projectWorkScore,
    required this.projectWorkTitle,
    required this.minSubjects,
    required this.passGrade,
    required this.principalsCounted,
    required this.compulsoryMissing,
  });

  final String studentName;
  final String admissionNo;
  final String className;
  final String? photoPath;
  final String level;
  final String termName;
  final List<ResultLine> lines;

  /// Null when no project work has been recorded — which is not the same as a
  /// score of zero, and is the difference between Result 1 and Result 2.
  final double? projectWorkScore;
  final String projectWorkTitle;

  final int minSubjects;
  final String passGrade;
  final int principalsCounted;
  final List<String> compulsoryMissing;

  bool get isOLevel => level == SecondaryDatabase.levelO;
  bool get isALevel => level == SecondaryDatabase.levelA;

  /// **No aggregate and no division, at either level.** Both were removed from
  /// UCE with the competency-based curriculum, and A-level never had them.
  /// A primary-school card carries them; this one never does.
  Null get aggregate => null;

  /// Why the candidate would not qualify for a UCE certificate, in the order a
  /// head teacher would check them. Empty means Result 1.
  ///
  /// O-level only. A-level qualification is a points question, not a rules
  /// question, and reporting a UCE rule on a UACE slip would be nonsense.
  List<String> get failedRules {
    if (!isOLevel) return const [];
    final reasons = <String>[];
    if (lines.length < minSubjects) {
      reasons.add(
        '${SecondaryDatabase.reasonTooFewSubjects} '
        '(${lines.length} of $minSubjects)',
      );
    }
    if (compulsoryMissing.isNotEmpty) {
      reasons.add(
        '${SecondaryDatabase.reasonMissingCompulsory}: '
        '${compulsoryMissing.join(', ')}',
      );
    }
    if (projectWorkScore == null) {
      reasons.add(SecondaryDatabase.reasonNoProjectWork);
    }
    if (!lines.any((l) => l.grade.compareTo(passGrade) <= 0)) {
      reasons.add(SecondaryDatabase.reasonNothingAtD);
    }
    return reasons;
  }

  /// "Result 1" or "Result 2".
  ///
  /// Result 1 is *qualified*, not "first grade" — a misreading widespread
  /// enough that the result slip spells it out.
  String get resultCode => failedRules.isEmpty ? 'Result 1' : 'Result 2';

  String get resultMeaning => failedRules.isEmpty
      ? 'Qualified for the certificate'
      : 'Did not qualify for the certificate';

  /// UACE points: the best [principalsCounted] principals plus every
  /// subsidiary. A-level only.
  int get uacePoints {
    if (!isALevel) return 0;
    final principals =
        lines
            .where((l) => l.role != SecondaryDatabase.roleSubsidiary)
            .map((l) => l.points.round())
            .toList()
          ..sort((a, b) => b.compareTo(a));
    final subsidiaries = lines
        .where((l) => l.role == SecondaryDatabase.roleSubsidiary)
        .fold<int>(0, (sum, l) => sum + l.points.round());
    return principals.take(principalsCounted).fold<int>(0, (a, b) => a + b) +
        subsidiaries;
  }

  /// How many principal passes — grade E or better, which is where the
  /// minimum principal pass sits. Most degree programmes want at least two.
  int get principalPasses => lines
      .where(
        (l) =>
            l.role != SecondaryDatabase.roleSubsidiary &&
            l.points >= 2 &&
            l.grade != 'O',
      )
      .length;

  double get average => lines.isEmpty
      ? 0
      : lines.map((l) => l.mark).reduce((a, b) => a + b) / lines.length;

  /// Subjects where a paper is still unmarked. Surfaced rather than silently
  /// averaged, because a Biology mark from one of two papers is not a Biology
  /// mark.
  List<String> get incompleteSubjects => [
    for (final line in lines)
      if (line.papersMarked < line.papersExpected)
        '${line.subject} (${line.papersMarked} of ${line.papersExpected} papers)',
  ];
}
