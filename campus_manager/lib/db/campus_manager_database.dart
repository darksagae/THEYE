import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// Campus Management's database.
///
/// The eight tables every THEYE till has — staff, shifts, drawer, expenses,
/// audit, and the three ledger tables — come from [PosCoreSchema.create]. Only
/// what makes this a university is written out here.
///
/// **Why this is not `school_manager` with a third setting.** A school has
/// classes a student belongs to; a university has enrolments in courses per
/// semester, which is a many-to-many with no equivalent in `students.class_id`.
/// A school averages scores; a university weights them by credit units, so a
/// three-credit fail costs three times a one-credit fail. A school issues one
/// term's report card; a university issues a transcript spanning every
/// semester the student has sat. Forcing that into `classes` and `marks` would
/// mean classes that are not classes and averages that are not GPAs, and would
/// make the school product worse in order to serve a university badly. The
/// reasoning is written up in `build/RESEARCH/school-levels.md`.
class CampusDatabase {
  CampusDatabase._();
  static final CampusDatabase instance = CampusDatabase._();

  static const productSalt = 'campus_manager';

  /// Bumped whenever a table changes. Every bump needs a step in `_upgrade`
  /// *and* the same DDL in [_create].
  static const schemaVersion = 1;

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
      debugDatabasePath ?? await TheyeStorage.databaseFile('campus.db'),
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onCreate: _create,
        onOpen: (d) => d.execute('PRAGMA foreign_keys = ON'),
      ),
    );
  }

  Future<void> _create(Database d, int version) async {
    await PosCoreSchema.create(d, productSalt: productSalt);

    // Faculty -> department -> programme. Three levels because that is what a
    // university actually has, and because an owner statement of a different
    // kind — the faculty's own numbers — falls out of it later.
    await d.execute('''
      CREATE TABLE faculties(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE)
    ''');

    await d.execute('''
      CREATE TABLE departments(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        faculty_id INTEGER NOT NULL REFERENCES faculties(id) ON DELETE CASCADE,
        name TEXT NOT NULL,
        UNIQUE(faculty_id, name))
    ''');

    await d.execute('''
      CREATE TABLE programmes(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        department_id INTEGER NOT NULL
          REFERENCES departments(id) ON DELETE CASCADE,
        code TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        years INTEGER NOT NULL DEFAULT 3,
        fee_per_semester REAL NOT NULL DEFAULT 0)
    ''');

    // A course carries its credit units, and that is the whole difference
    // between this product and a school's `subjects`. Everything downstream —
    // GPA, CGPA, the transcript, a fee billed per credit — is weighted by this
    // column.
    await d.execute('''
      CREATE TABLE courses(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        programme_id INTEGER REFERENCES programmes(id) ON DELETE CASCADE,
        code TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        credit_units INTEGER NOT NULL DEFAULT 3,
        year_of_study INTEGER NOT NULL DEFAULT 1)
    ''');

    // `sort_key` is what makes a transcript come out in the order a student
    // sat things, rather than alphabetically. '2026/1' sorts before '2026/2'
    // and both before '2027/1'.
    await d.execute('''
      CREATE TABLE semesters(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        sort_key TEXT NOT NULL,
        current INTEGER NOT NULL DEFAULT 0)
    ''');

    // No class_id. A student belongs to a programme and a year of study, and
    // what they are actually studying lives in `enrolments`.
    await d.execute('''
      CREATE TABLE students(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        registration_no TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        phone TEXT NOT NULL DEFAULT '',
        email TEXT NOT NULL DEFAULT '',
        programme_id INTEGER REFERENCES programmes(id),
        year_of_study INTEGER NOT NULL DEFAULT 1,
        active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL)
    ''');

    // The many-to-many a school does not have. `attempt` is what makes a
    // retake expressible: the same student sits the same course twice, in two
    // semesters, and both rows are real.
    await d.execute('''
      CREATE TABLE enrolments(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        student_id INTEGER NOT NULL REFERENCES students(id) ON DELETE CASCADE,
        course_id INTEGER NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
        semester_id INTEGER NOT NULL REFERENCES semesters(id),
        attempt INTEGER NOT NULL DEFAULT 1,
        score REAL,
        enrolled_at TEXT NOT NULL,
        UNIQUE(student_id, course_id, semester_id))
    ''');

    await d.execute('''
      CREATE TABLE fee_payments(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        student_id INTEGER NOT NULL REFERENCES students(id),
        semester_id INTEGER REFERENCES semesters(id),
        receipt_no TEXT NOT NULL,
        amount REAL NOT NULL,
        method TEXT NOT NULL CHECK(method IN ('cash','mobile','bank')),
        operator TEXT NOT NULL,
        at TEXT NOT NULL)
    ''');

    // Grade points, not letters. A university's average is the weighted mean
    // of these, so they are the number that matters and the letter is the
    // label on it.
    await d.execute('''
      CREATE TABLE grade_bands(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        min_score REAL NOT NULL,
        points REAL NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0)
    ''');

    await d.execute('''
      CREATE TABLE policy(
        id INTEGER PRIMARY KEY CHECK(id = 1),
        retake_rule TEXT NOT NULL
          CHECK(retake_rule IN ('best','last')) DEFAULT 'best',
        pass_mark REAL NOT NULL DEFAULT 50)
    ''');

    await d.execute(
      'CREATE INDEX idx_enrolments_student ON enrolments(student_id)',
    );
    await d.execute(
      'CREATE INDEX idx_enrolments_semester ON enrolments(semester_id)',
    );

    await d.insert('policy', {
      'id': 1,
      'retake_rule': retakeBest,
      'pass_mark': 50,
    });
    for (var i = 0; i < defaultBands.length; i++) {
      await d.insert('grade_bands', {
        'name': defaultBands[i].name,
        'min_score': defaultBands[i].minScore,
        'points': defaultBands[i].points,
        'sort_order': i,
      });
    }
  }

  // ---------------------------------------------------------------- policy

  static const retakeBest = 'best';
  static const retakeLast = 'last';

  /// The five-point scale most East African universities use. Editable, for
  /// the same reason the school's bands are: this is an institution's own
  /// regulation, not a fact about the world.
  static const defaultBands = <CampusGradeBand>[
    CampusGradeBand('A', 80, 5.0),
    CampusGradeBand('B+', 75, 4.5),
    CampusGradeBand('B', 70, 4.0),
    CampusGradeBand('C+', 65, 3.5),
    CampusGradeBand('C', 60, 3.0),
    CampusGradeBand('D+', 55, 2.5),
    CampusGradeBand('D', 50, 2.0),
    CampusGradeBand('E', 45, 1.0),
    CampusGradeBand('F', 0, 0.0),
  ];

  Future<CampusPolicy> policy() async {
    final d = await db;
    final rows = await d.query('policy', limit: 1);
    final bandRows = await d.query('grade_bands', orderBy: 'sort_order');
    return CampusPolicy(
      retakeRule: rows.isEmpty
          ? retakeBest
          : rows.first['retake_rule'] as String,
      passMark: rows.isEmpty
          ? 50
          : (rows.first['pass_mark'] as num).toDouble(),
      bands: [
        for (final row in bandRows)
          CampusGradeBand(
            row['name'] as String,
            (row['min_score'] as num).toDouble(),
            (row['points'] as num).toDouble(),
          ),
      ],
    );
  }

  Future<void> setRetakeRule(String rule) async {
    if (rule != retakeBest && rule != retakeLast) {
      throw ArgumentError('A retake counts the best attempt or the last one');
    }
    await (await db).update('policy', {'retake_rule': rule}, where: 'id = 1');
  }

  // ------------------------------------------------------------- structure

  Future<int> addFaculty(String name) async {
    if (name.trim().isEmpty) throw ArgumentError('A faculty needs a name');
    return (await db).insert('faculties', {'name': name.trim()});
  }

  Future<int> addDepartment(int facultyId, String name) async {
    if (name.trim().isEmpty) throw ArgumentError('A department needs a name');
    return (await db).insert('departments', {
      'faculty_id': facultyId,
      'name': name.trim(),
    });
  }

  Future<int> addProgramme({
    required int departmentId,
    required String code,
    required String name,
    int years = 3,
    double feePerSemester = 0,
  }) async {
    if (code.trim().isEmpty) throw ArgumentError('A programme needs a code');
    if (name.trim().isEmpty) throw ArgumentError('A programme needs a name');
    if (years < 1) throw ArgumentError('A programme lasts at least a year');
    if (feePerSemester < 0) throw ArgumentError('A fee cannot be negative');
    return (await db).insert('programmes', {
      'department_id': departmentId,
      'code': code.trim().toUpperCase(),
      'name': name.trim(),
      'years': years,
      'fee_per_semester': feePerSemester,
    });
  }

  Future<int> addCourse({
    int? programmeId,
    required String code,
    required String name,
    int creditUnits = 3,
    int yearOfStudy = 1,
  }) async {
    if (code.trim().isEmpty) throw ArgumentError('A course needs a code');
    if (name.trim().isEmpty) throw ArgumentError('A course needs a name');
    // Zero credits would make a course weightless in the GPA while still
    // appearing on the transcript — a course nobody can fail.
    if (creditUnits < 1) {
      throw ArgumentError('A course carries at least one credit unit');
    }
    return (await db).insert('courses', {
      'programme_id': programmeId,
      'code': code.trim().toUpperCase(),
      'name': name.trim(),
      'credit_units': creditUnits,
      'year_of_study': yearOfStudy,
    });
  }

  Future<int> addSemester(String name, {String? sortKey, bool current = false})
  async {
    if (name.trim().isEmpty) throw ArgumentError('A semester needs a name');
    final d = await db;
    if (current) await d.update('semesters', {'current': 0});
    return d.insert('semesters', {
      'name': name.trim(),
      'sort_key': (sortKey ?? name).trim(),
      'current': current ? 1 : 0,
    });
  }

  Future<List<Map<String, Object?>>> faculties() async =>
      (await db).query('faculties', orderBy: 'name');

  Future<List<Map<String, Object?>>> programmes() async => (await db).rawQuery(
    '''SELECT p.*, d.name AS department, f.name AS faculty
       FROM programmes p
       JOIN departments d ON d.id = p.department_id
       JOIN faculties f ON f.id = d.faculty_id
       ORDER BY f.name, d.name, p.code''',
  );

  Future<List<Map<String, Object?>>> courses({int? programmeId}) async =>
      (await db).query(
        'courses',
        where: programmeId == null ? null : 'programme_id = ?',
        whereArgs: programmeId == null ? null : [programmeId],
        orderBy: 'year_of_study, code',
      );

  Future<List<Map<String, Object?>>> semesters() async =>
      (await db).query('semesters', orderBy: 'sort_key DESC');

  Future<Map<String, Object?>?> currentSemester() async {
    final rows = await (await db).query(
      'semesters',
      where: 'current = 1',
      limit: 1,
    );
    if (rows.isNotEmpty) return rows.first;
    final any = await semesters();
    return any.isEmpty ? null : any.first;
  }

  // -------------------------------------------------------------- students

  Future<int> addStudent({
    required String registrationNo,
    required String name,
    int? programmeId,
    int yearOfStudy = 1,
    String phone = '',
    String email = '',
  }) async {
    if (registrationNo.trim().isEmpty) {
      throw ArgumentError('A student needs a registration number');
    }
    if (name.trim().isEmpty) throw ArgumentError('A student needs a name');
    return (await db).insert('students', {
      'registration_no': registrationNo.trim().toUpperCase(),
      'name': name.trim(),
      'programme_id': programmeId,
      'year_of_study': yearOfStudy,
      'phone': phone.trim(),
      'email': email.trim(),
      'active': 1,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<Map<String, Object?>>> students({String? query}) async =>
      (await db).rawQuery(
        '''SELECT s.*, p.code AS programme_code, p.name AS programme_name,
                  p.fee_per_semester
           FROM students s
           LEFT JOIN programmes p ON p.id = s.programme_id
           WHERE s.active = 1
             AND (? = '' OR s.name LIKE ? OR s.registration_no LIKE ?)
           ORDER BY s.name''',
        [query ?? '', '%${query ?? ''}%', '%${query ?? ''}%'],
      );

  // ------------------------------------------------------------- enrolment

  /// Puts a student on a course for a semester.
  ///
  /// [attempt] is worked out here rather than passed in: it is one more than
  /// however many times this student has already sat this course. Letting a
  /// caller supply it would eventually produce two "attempt 1" rows and a
  /// transcript that cannot say which came first.
  Future<int> enrol({
    required int studentId,
    required int courseId,
    required int semesterId,
  }) async {
    final d = await db;

    final existing = await d.rawQuery(
      'SELECT COUNT(*) AS n FROM enrolments '
      'WHERE student_id = ? AND course_id = ?',
      [studentId, courseId],
    );
    final attempt = ((existing.first['n'] ?? 0) as int) + 1;

    final sameSemester = await d.query(
      'enrolments',
      where: 'student_id = ? AND course_id = ? AND semester_id = ?',
      whereArgs: [studentId, courseId, semesterId],
      limit: 1,
    );
    if (sameSemester.isNotEmpty) {
      throw ArgumentError('Already enrolled on that course this semester');
    }

    return d.insert('enrolments', {
      'student_id': studentId,
      'course_id': courseId,
      'semester_id': semesterId,
      'attempt': attempt,
      'enrolled_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> recordScore(int enrolmentId, double? score) async {
    if (score != null && (score < 0 || score > 100)) {
      throw ArgumentError('A score must be between 0 and 100');
    }
    await (await db).update(
      'enrolments',
      {'score': score},
      where: 'id = ?',
      whereArgs: [enrolmentId],
    );
  }

  /// Enrolments for a student, newest semester first, with everything a
  /// transcript line needs.
  Future<List<Map<String, Object?>>> enrolmentsOf(
    int studentId, {
    int? semesterId,
  }) async => (await db).rawQuery(
    '''SELECT e.id, e.attempt, e.score, e.semester_id,
              c.id AS course_id, c.code, c.name, c.credit_units,
              s.name AS semester, s.sort_key
       FROM enrolments e
       JOIN courses c ON c.id = e.course_id
       JOIN semesters s ON s.id = e.semester_id
       WHERE e.student_id = ?
         ${semesterId == null ? '' : 'AND e.semester_id = ?'}
       ORDER BY s.sort_key, c.code''',
    semesterId == null ? [studentId] : [studentId, semesterId],
  );

  /// Who is on a course this semester, for entering results.
  Future<List<Map<String, Object?>>> courseRegister({
    required int courseId,
    required int semesterId,
  }) async => (await db).rawQuery(
    '''SELECT e.id AS enrolment_id, e.score, e.attempt,
              st.id AS student_id, st.name, st.registration_no
       FROM enrolments e
       JOIN students st ON st.id = e.student_id
       WHERE e.course_id = ? AND e.semester_id = ?
       ORDER BY st.name''',
    [courseId, semesterId],
  );

  // ------------------------------------------------------------ transcript

  /// Everything a transcript prints, with the GPA already worked out.
  Future<Transcript?> transcriptFor(int studentId) async {
    final d = await db;
    final rows = await d.rawQuery(
      '''SELECT s.id, s.name, s.registration_no, s.year_of_study,
                p.code AS programme_code, p.name AS programme_name,
                f.name AS faculty
         FROM students s
         LEFT JOIN programmes p ON p.id = s.programme_id
         LEFT JOIN departments dep ON dep.id = p.department_id
         LEFT JOIN faculties f ON f.id = dep.faculty_id
         WHERE s.id = ?''',
      [studentId],
    );
    if (rows.isEmpty) return null;

    final policy = await this.policy();
    final enrolments = await enrolmentsOf(studentId);

    // Grouped by semester, in the order they were sat.
    final bySemester = <String, List<TranscriptLine>>{};
    for (final row in enrolments) {
      final score = (row['score'] as num?)?.toDouble();
      bySemester.putIfAbsent(row['semester'] as String, () => []).add((
        code: row['code'] as String,
        name: row['name'] as String,
        creditUnits: row['credit_units'] as int,
        attempt: row['attempt'] as int,
        score: score,
        grade: score == null ? '' : policy.gradeFor(score),
        points: score == null ? null : policy.pointsFor(score),
      ));
    }

    return Transcript(
      studentName: rows.first['name'] as String,
      registrationNo: rows.first['registration_no'] as String,
      programme: [
        (rows.first['programme_code'] ?? '') as String,
        (rows.first['programme_name'] ?? '') as String,
      ].where((s) => s.isNotEmpty).join(' — '),
      faculty: (rows.first['faculty'] ?? '') as String,
      yearOfStudy: rows.first['year_of_study'] as int,
      semesters: bySemester,
      retakeRule: policy.retakeRule,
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
      ['FEE-$stamp-%'],
    );
    final n = ((rows.first['n'] ?? 0) as int) + 1;
    return 'FEE-$stamp-${n.toString().padLeft(4, '0')}';
  }

  /// What a student owes for a semester: the programme's fee, less anything
  /// already paid against that semester.
  ///
  /// Per semester rather than a running total, because that is how a bursar is
  /// asked the question — a student is cleared for *this* semester or is not.
  Future<double> outstandingFor(int studentId, int semesterId) async {
    final d = await db;
    final fee = await d.rawQuery(
      '''SELECT COALESCE(p.fee_per_semester, 0) AS fee
         FROM students s LEFT JOIN programmes p ON p.id = s.programme_id
         WHERE s.id = ?''',
      [studentId],
    );
    final paid = await d.rawQuery(
      'SELECT COALESCE(SUM(amount), 0) AS t FROM fee_payments '
      'WHERE student_id = ? AND semester_id = ?',
      [studentId, semesterId],
    );
    if (fee.isEmpty) return 0;
    return ((fee.first['fee'] ?? 0) as num).toDouble() -
        ((paid.first['t'] ?? 0) as num).toDouble();
  }

  /// Takes fees and posts them to the books in one step, so the two can never
  /// disagree.
  Future<String> takeFees({
    required int studentId,
    required int semesterId,
    required double amount,
    required String method,
    required String operator,
  }) async {
    if (amount <= 0) throw ArgumentError('Amount must be greater than zero');
    final d = await db;
    final receiptNo = await nextReceiptNo();

    await d.insert('fee_payments', {
      'student_id': studentId,
      'semester_id': semesterId,
      'receipt_no': receiptNo,
      'amount': amount,
      'method': method,
      'operator': operator,
      'at': DateTime.now().toIso8601String(),
    });

    await Ledger.post(
      type: 'fee',
      ref: receiptNo,
      memo: 'Tuition',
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

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}

/// One row of the university's grading regulation.
class CampusGradeBand {
  const CampusGradeBand(this.name, this.minScore, this.points);

  final String name;
  final double minScore;

  /// Grade points. The number a GPA is actually made of; the letter is the
  /// label on it.
  final double points;
}

class CampusPolicy {
  const CampusPolicy({
    required this.retakeRule,
    required this.passMark,
    required this.bands,
  });

  final String retakeRule;
  final double passMark;
  final List<CampusGradeBand> bands;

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
}

typedef TranscriptLine = ({
  String code,
  String name,
  int creditUnits,
  int attempt,
  double? score,
  String grade,
  double? points,
});

/// A student's whole academic record.
class Transcript {
  const Transcript({
    required this.studentName,
    required this.registrationNo,
    required this.programme,
    required this.faculty,
    required this.yearOfStudy,
    required this.semesters,
    required this.retakeRule,
  });

  final String studentName;
  final String registrationNo;
  final String programme;
  final String faculty;
  final int yearOfStudy;

  /// Semester name -> its lines, in the order they were sat.
  final Map<String, List<TranscriptLine>> semesters;

  final String retakeRule;

  /// Credit-weighted mean of grade points. **Not** a mean of scores.
  ///
  /// This is the one calculation the whole product turns on, and the one most
  /// often got wrong: a three-credit fail has to cost three times what a
  /// one-credit fail costs, or a student can pass a degree by doing well in
  /// the small courses. Unmarked enrolments are skipped entirely rather than
  /// counted as zero — a course still being taught is not a fail.
  static double gpa(Iterable<TranscriptLine> lines) {
    var weighted = 0.0;
    var credits = 0;
    for (final line in lines) {
      final points = line.points;
      if (points == null) continue;
      weighted += points * line.creditUnits;
      credits += line.creditUnits;
    }
    if (credits == 0) return 0;
    return (weighted / credits * 100).roundToDouble() / 100;
  }

  double gpaFor(String semester) => gpa(semesters[semester] ?? const []);

  /// Cumulative GPA across every semester, after retakes are resolved.
  double get cgpa => gpa(countedLines);

  /// Every line, with retakes collapsed to the one the institution's policy
  /// says counts.
  ///
  /// A retaken course appears **twice on the transcript and once in the
  /// CGPA** — that is the whole point of the distinction. Silently averaging
  /// both attempts is the classic bug here, and it produces a number that
  /// matches neither the regulation nor what the student was told.
  List<TranscriptLine> get countedLines {
    final best = <String, TranscriptLine>{};
    for (final lines in semesters.values) {
      for (final line in lines) {
        if (line.points == null) continue;
        final existing = best[line.code];
        if (existing == null) {
          best[line.code] = line;
          continue;
        }
        best[line.code] = retakeRule == CampusDatabase.retakeLast
            ? (line.attempt > existing.attempt ? line : existing)
            : (line.points! > existing.points! ? line : existing);
      }
    }
    return best.values.toList();
  }

  int get creditsEarned => countedLines
      .where((l) => (l.points ?? 0) > 0)
      .fold(0, (sum, l) => sum + l.creditUnits);

  /// Class of degree from the CGPA, on the 5-point scale.
  String get classification {
    final score = cgpa;
    if (score >= 4.4) return 'First Class';
    if (score >= 3.6) return 'Second Class, Upper Division';
    if (score >= 2.8) return 'Second Class, Lower Division';
    if (score >= 2.0) return 'Pass';
    return 'Not yet classified';
  }
}
