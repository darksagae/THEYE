import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// School Management's database.
///
/// The eight tables every THEYE till has — staff, shifts, drawer, expenses,
/// audit, and the three ledger tables — come from [PosCoreSchema.create]. Only
/// what makes this a school is written out here.
class SchoolDatabase {
  SchoolDatabase._();
  static final SchoolDatabase instance = SchoolDatabase._();

  static const productSalt = 'school_manager';

  /// Bumped whenever a table changes. Every bump needs a step in [_upgrade]
  /// *and* the same DDL in [_create] — a school that upgrades and a school
  /// installed fresh must end up with identical schemas.
  static const schemaVersion = 2;

  /// How many teaching periods a day has. Six is the common shape; changing it
  /// is safe because the timetable stores the period number rather than a
  /// fixed set of columns.
  static const periodsPerDay = 8;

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
      debugDatabasePath ?? await TheyeStorage.databaseFile('school.db'),
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onCreate: _create,
        onUpgrade: _upgrade,
        onOpen: (d) => d.execute('PRAGMA foreign_keys = ON'),
      ),
    );
  }

  Future<void> _create(Database d, int version) async {
    await PosCoreSchema.create(d, productSalt: productSalt);

    await d.execute('''
      CREATE TABLE classes(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        sort_order INTEGER NOT NULL DEFAULT 0)
    ''');

    await d.execute('''
      CREATE TABLE students(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        admission_no TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        class_id INTEGER REFERENCES classes(id),
        guardian_name TEXT NOT NULL DEFAULT '',
        guardian_phone TEXT NOT NULL DEFAULT '',
        active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL)
    ''');

    // What a class is charged per term. The fee a student owes is the sum of
    // the items for their class, not a number typed per student, so changing a
    // fee changes it everywhere at once.
    await d.execute('''
      CREATE TABLE fee_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        class_id INTEGER REFERENCES classes(id) ON DELETE CASCADE,
        name TEXT NOT NULL,
        amount REAL NOT NULL,
        term TEXT NOT NULL DEFAULT '')
    ''');

    await d.execute('''
      CREATE TABLE fee_payments(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        student_id INTEGER NOT NULL REFERENCES students(id),
        receipt_no TEXT NOT NULL,
        amount REAL NOT NULL,
        method TEXT NOT NULL CHECK(method IN ('cash','mobile','bank')),
        term TEXT NOT NULL DEFAULT '',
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
      CREATE TABLE subjects(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE)
    ''');

    await d.execute('''
      CREATE TABLE marks(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        student_id INTEGER NOT NULL REFERENCES students(id) ON DELETE CASCADE,
        subject_id INTEGER NOT NULL REFERENCES subjects(id) ON DELETE CASCADE,
        term TEXT NOT NULL,
        score REAL NOT NULL,
        UNIQUE(student_id, subject_id, term))
    ''');

    await _createTimetable(d);

    await d.execute('CREATE INDEX idx_students_class ON students(class_id)');
    await d.execute(
      'CREATE INDEX idx_payments_student ON fee_payments(student_id)',
    );
  }

  /// v1 -> v2: the timetable.
  ///
  /// A ladder of `if`s rather than a switch, so a machine two versions behind
  /// walks every step in order. Never a drop-and-recreate: by the time an
  /// upgrade runs there is a term of fees and attendance in here.
  Future<void> _upgrade(Database d, int from, int to) async {
    if (from < 2) await _createTimetable(d);
  }

  /// One row per filled slot. Empty periods are absent rather than stored as
  /// nulls, so a school that teaches four periods on Friday simply has four
  /// rows for Friday.
  ///
  /// `UNIQUE(class_id, day, period)` is what makes assigning a slot an upsert:
  /// dropping a subject onto an occupied period replaces it instead of
  /// silently doubling it up.
  static Future<void> _createTimetable(Database d) async {
    await d.execute('''
      CREATE TABLE timetable(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        class_id INTEGER NOT NULL REFERENCES classes(id) ON DELETE CASCADE,
        day INTEGER NOT NULL CHECK(day BETWEEN 1 AND 7),
        period INTEGER NOT NULL CHECK(period >= 1),
        subject_id INTEGER NOT NULL REFERENCES subjects(id) ON DELETE CASCADE,
        teacher TEXT NOT NULL DEFAULT '',
        UNIQUE(class_id, day, period))
    ''');
    await d.execute(
      'CREATE INDEX idx_timetable_teacher ON timetable(teacher, day, period)',
    );
  }

  /// Per-day receipt numbers, matching the other products' convention:
  /// `RCP-20260818-0007`.
  Future<String> nextReceiptNo() async {
    final d = await db;
    final today = DateTime.now();
    final stamp =
        '${today.year}${today.month.toString().padLeft(2, '0')}'
        '${today.day.toString().padLeft(2, '0')}';
    final rows = await d.rawQuery(
      "SELECT COUNT(*) AS n FROM fee_payments WHERE receipt_no LIKE ?",
      ['RCP-$stamp-%'],
    );
    final n = ((rows.first['n'] ?? 0) as int) + 1;
    return 'RCP-$stamp-${n.toString().padLeft(4, '0')}';
  }

  // --------------------------------------------------------------- classes

  Future<List<Map<String, Object?>>> classes() async =>
      (await db).query('classes', orderBy: 'sort_order, name');

  Future<int> addClass(String name, {int sortOrder = 0}) async =>
      (await db).insert('classes', {'name': name.trim(), 'sort_order': sortOrder});

  // -------------------------------------------------------------- students

  Future<List<Map<String, Object?>>> students({String? query}) async {
    final d = await db;
    return d.rawQuery(
      '''SELECT s.*, c.name AS class_name FROM students s
         LEFT JOIN classes c ON c.id = s.class_id
         WHERE s.active = 1 AND (? = '' OR s.name LIKE ? OR s.admission_no LIKE ?)
         ORDER BY s.name''',
      [query ?? '', '%${query ?? ''}%', '%${query ?? ''}%'],
    );
  }

  Future<int> addStudent({
    required String admissionNo,
    required String name,
    int? classId,
    String guardianName = '',
    String guardianPhone = '',
  }) async {
    if (name.trim().isEmpty) throw ArgumentError('Student needs a name');
    if (admissionNo.trim().isEmpty) {
      throw ArgumentError('Student needs an admission number');
    }
    return (await db).insert('students', {
      'admission_no': admissionNo.trim(),
      'name': name.trim(),
      'class_id': classId,
      'guardian_name': guardianName.trim(),
      'guardian_phone': guardianPhone.trim(),
      'active': 1,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  // ------------------------------------------------------------------ fees

  /// What this student's class is charged, in total.
  Future<double> feesDueFor(int studentId) async {
    final rows = await (await db).rawQuery(
      '''SELECT COALESCE(SUM(f.amount), 0) AS due
         FROM fee_items f
         JOIN students s ON s.class_id = f.class_id
         WHERE s.id = ?''',
      [studentId],
    );
    return ((rows.first['due'] ?? 0) as num).toDouble();
  }

  Future<double> feesPaidBy(int studentId) async {
    final rows = await (await db).rawQuery(
      'SELECT COALESCE(SUM(amount), 0) AS paid FROM fee_payments WHERE student_id = ?',
      [studentId],
    );
    return ((rows.first['paid'] ?? 0) as num).toDouble();
  }

  Future<double> balanceFor(int studentId) async =>
      await feesDueFor(studentId) - await feesPaidBy(studentId);

  /// Takes a fee payment and posts it to the books in the same breath, so the
  /// two can never disagree.
  Future<String> takeFeePayment({
    required int studentId,
    required double amount,
    required String method,
    required String operator,
    String term = '',
  }) async {
    if (amount <= 0) throw ArgumentError('Amount must be greater than zero');
    final d = await db;
    final receiptNo = await nextReceiptNo();

    await d.insert('fee_payments', {
      'student_id': studentId,
      'receipt_no': receiptNo,
      'amount': amount,
      'method': method,
      'term': term,
      'operator': operator,
      'at': DateTime.now().toIso8601String(),
    });

    await Ledger.post(
      type: 'fee',
      ref: receiptNo,
      memo: 'School fees',
      operator: operator,
      lines: [
        {'account': Ledger.channelAccount(method), 'debit': amount, 'credit': 0.0},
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

  // ------------------------------------------------------------ attendance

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

  Future<List<Map<String, Object?>>> attendanceOn(DateTime date) async {
    final day = DateTime(date.year, date.month, date.day).toIso8601String();
    return (await db).rawQuery(
      '''SELECT s.id, s.name, s.admission_no, a.status
         FROM students s
         LEFT JOIN attendance a ON a.student_id = s.id AND a.on_date = ?
         WHERE s.active = 1
         ORDER BY s.name''',
      [day],
    );
  }

  // -------------------------------------------------------------- subjects

  Future<List<Map<String, Object?>>> subjects() async =>
      (await db).query('subjects', orderBy: 'name');

  Future<int> addSubject(String name) async {
    if (name.trim().isEmpty) throw ArgumentError('Subject needs a name');
    return (await db).insert('subjects', {'name': name.trim()});
  }

  // ----------------------------------------------------------------- marks

  /// Every student in a class with their score per subject for one term.
  ///
  /// Returned as one row per student-subject pair rather than a grid, because
  /// the grid has holes in it — a subject not yet marked has no row at all,
  /// and inventing a zero for it would put a real zero on a report card.
  Future<List<Map<String, Object?>>> marksFor(int classId, String term) async =>
      (await db).rawQuery(
        '''SELECT m.student_id, m.subject_id, m.score
           FROM marks m
           JOIN students s ON s.id = m.student_id
           WHERE s.class_id = ? AND m.term = ?''',
        [classId, term],
      );

  /// Records one score. Upserts, so correcting a mark replaces it.
  Future<void> saveMark({
    required int studentId,
    required int subjectId,
    required String term,
    required double score,
  }) async {
    if (term.trim().isEmpty) throw ArgumentError('A mark needs a term');
    if (score < 0 || score > 100) {
      throw ArgumentError('Score must be between 0 and 100');
    }
    await (await db).insert('marks', {
      'student_id': studentId,
      'subject_id': subjectId,
      'term': term.trim(),
      'score': score,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteMark({
    required int studentId,
    required int subjectId,
    required String term,
  }) async {
    await (await db).delete(
      'marks',
      where: 'student_id = ? AND subject_id = ? AND term = ?',
      whereArgs: [studentId, subjectId, term.trim()],
    );
  }

  /// Terms that actually have marks against them, newest-looking first.
  Future<List<String>> markTerms() async {
    final rows = await (await db).rawQuery(
      'SELECT DISTINCT term FROM marks ORDER BY term DESC',
    );
    return rows.map((r) => r['term'] as String).toList();
  }

  /// Everything one report card needs.
  ///
  /// Position is computed here rather than on the card, because it is a fact
  /// about the class and not about the student: it depends on every other
  /// student's average, and a card that worked it out from the marks in front
  /// of it would be wrong for anyone marked later.
  ///
  /// Students with no marks at all are excluded from the ranking entirely
  /// rather than ranked last on an average of zero.
  Future<ReportCard?> reportCardFor(int studentId, String term) async {
    final d = await db;

    final student = await d.rawQuery(
      '''SELECT s.id, s.name, s.admission_no, s.class_id, c.name AS class_name
         FROM students s LEFT JOIN classes c ON c.id = s.class_id
         WHERE s.id = ?''',
      [studentId],
    );
    if (student.isEmpty) return null;
    final classId = student.first['class_id'] as int?;

    final lines = await d.rawQuery(
      '''SELECT sub.name AS subject, m.score
         FROM marks m JOIN subjects sub ON sub.id = m.subject_id
         WHERE m.student_id = ? AND m.term = ?
         ORDER BY sub.name''',
      [studentId, term],
    );
    if (lines.isEmpty) return null;

    final scores = lines.map((r) => (r['score'] as num).toDouble()).toList();
    final average = scores.reduce((a, b) => a + b) / scores.length;

    var position = 0;
    var outOf = 0;
    if (classId != null) {
      final ranked = await d.rawQuery(
        '''SELECT m.student_id, AVG(m.score) AS avg_score
           FROM marks m JOIN students s ON s.id = m.student_id
           WHERE s.class_id = ? AND m.term = ?
           GROUP BY m.student_id
           ORDER BY avg_score DESC''',
        [classId, term],
      );
      outOf = ranked.length;
      final mine = ranked.firstWhere(
        (r) => r['student_id'] == studentId,
        orElse: () => const {},
      );
      final myAverage = (mine['avg_score'] as num?)?.toDouble();
      if (myAverage != null) {
        // Standard competition ranking: two students on the same average are
        // both second, and nobody is third. Ranking by row index instead would
        // hand one of them a worse position than the other for no reason a
        // parent could be told.
        position =
            1 +
            ranked
                .where((r) => (r['avg_score'] as num).toDouble() > myAverage)
                .length;
      }
    }

    return ReportCard(
      studentName: student.first['name'] as String,
      admissionNo: student.first['admission_no'] as String,
      className: (student.first['class_name'] ?? '') as String,
      term: term,
      lines: [
        for (final row in lines)
          (
            subject: row['subject'] as String,
            score: (row['score'] as num).toDouble(),
          ),
      ],
      average: average,
      position: position,
      outOf: outOf,
    );
  }

  // ------------------------------------------------------------- timetable

  Future<List<Map<String, Object?>>> timetableFor(int classId) async =>
      (await db).rawQuery(
        '''SELECT t.*, sub.name AS subject_name
           FROM timetable t JOIN subjects sub ON sub.id = t.subject_id
           WHERE t.class_id = ?
           ORDER BY t.day, t.period''',
        [classId],
      );

  /// The class already occupying this teacher at this time, if any.
  ///
  /// A timetable's one hard constraint. Nothing else in the app catches it:
  /// two classes each look correct on their own page, and the clash only shows
  /// up when a teacher is standing in a corridor.
  Future<String?> teacherClash({
    required String teacher,
    required int day,
    required int period,
    required int exceptClassId,
  }) async {
    if (teacher.trim().isEmpty) return null;
    final rows = await (await db).rawQuery(
      '''SELECT c.name FROM timetable t JOIN classes c ON c.id = t.class_id
         WHERE t.teacher = ? AND t.day = ? AND t.period = ? AND t.class_id <> ?
         LIMIT 1''',
      [teacher.trim(), day, period, exceptClassId],
    );
    return rows.isEmpty ? null : rows.first['name'] as String;
  }

  Future<void> setTimetableSlot({
    required int classId,
    required int day,
    required int period,
    required int subjectId,
    String teacher = '',
  }) async {
    await (await db).insert('timetable', {
      'class_id': classId,
      'day': day,
      'period': period,
      'subject_id': subjectId,
      'teacher': teacher.trim(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> clearTimetableSlot({
    required int classId,
    required int day,
    required int period,
  }) async {
    await (await db).delete(
      'timetable',
      where: 'class_id = ? AND day = ? AND period = ?',
      whereArgs: [classId, day, period],
    );
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}

/// One line of a report card.
typedef ReportCardLine = ({String subject, double score});

/// Everything printed on a report card, already computed.
///
/// A value object rather than a bag of maps, because the PDF and the on-screen
/// preview must show the same numbers and neither should be doing arithmetic.
class ReportCard {
  const ReportCard({
    required this.studentName,
    required this.admissionNo,
    required this.className,
    required this.term,
    required this.lines,
    required this.average,
    required this.position,
    required this.outOf,
  });

  final String studentName;
  final String admissionNo;
  final String className;
  final String term;
  final List<ReportCardLine> lines;
  final double average;

  /// 1-based rank within the class for this term, and how many students were
  /// ranked. Both zero when the student has no class.
  final int position;
  final int outOf;

  /// The grade bands. Deliberately a single place: a school that wants its own
  /// bands changes them here and the PDF, the preview and any future
  /// transcript all move together.
  static String gradeFor(double score) {
    if (score >= 80) return 'A';
    if (score >= 70) return 'B';
    if (score >= 60) return 'C';
    if (score >= 50) return 'D';
    return 'F';
  }

  String get grade => gradeFor(average);

  String get positionText =>
      outOf == 0 ? '-' : '$position of $outOf';
}
