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
  static const schemaVersion = 3;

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
    await _createInstitution(d);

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
    if (from < 3) await _createInstitution(d);
  }

  /// v2 -> v3: what kind of school this is, and how it grades.
  ///
  /// Both tables are seeded so an upgraded install behaves exactly as it did
  /// before anyone opens Settings. The level defaults to primary because that
  /// is what this product silently was: classes, a term, a fixed subject list,
  /// a class teacher and a position in class.
  static Future<void> _createInstitution(Database d) async {
    // One row, id pinned to 1. A CHECK rather than a comment, because a second
    // row would mean two answers to "what kind of school is this" and every
    // screen would quietly pick whichever came back first.
    await d.execute('''
      CREATE TABLE institution(
        id INTEGER PRIMARY KEY CHECK(id = 1),
        level TEXT NOT NULL CHECK(level IN ('primary','secondary')),
        aggregate_subjects INTEGER NOT NULL DEFAULT 4)
    ''');

    /// Grade bands are rows, not a Dart constant, and that is the whole point.
    /// UNEB has already replaced UCE's D1-F9 grades with A-E achievement
    /// levels under the competency-based curriculum and dropped divisions,
    /// while PLE still aggregates the best four on the old scale and schools
    /// still hold historic results on it. A national grading scale is not a
    /// constant, and a product that hardcodes one is wrong in whichever year a
    /// ministry changes its mind.
    await d.execute('''
      CREATE TABLE grade_bands(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        min_score REAL NOT NULL,
        points INTEGER NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 0)
    ''');

    await d.insert('institution', {
      'id': 1,
      'level': levelPrimary,
      'aggregate_subjects': 4,
    });
    await _seedBands(d, uneb);
  }

  /// Replaces the band table wholesale with one of the [bandPresets].
  ///
  /// Wholesale because a half-applied scale is worse than either: a card
  /// showing D1 next to B has no meaning at all.
  static Future<void> _seedBands(Database d, List<GradeBand> preset) async {
    await d.delete('grade_bands');
    for (var i = 0; i < preset.length; i++) {
      await d.insert('grade_bands', {
        'name': preset[i].name,
        'min_score': preset[i].minScore,
        'points': preset[i].points,
        'sort_order': i,
      });
    }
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
    final school = await institution();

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
      school: school,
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

  // ----------------------------------------------------------- institution

  /// The only level this product covers.
  ///
  /// It used to hold a primary/secondary toggle. That toggle is gone, and the
  /// reason is worth stating: a Ugandan secondary school runs **two
  /// assessment regimes at once** — O-level at 20% school-based plus 80% UNEB
  /// with achievement levels, A-level at 100% examination with points — and
  /// both are mid-transition, with paper counts changed for 2026 and grading
  /// changing again in 2028. None of that fits behind a setting on a product
  /// whose report card carries an aggregate over four subjects. Secondary
  /// schools use **Secondary Management**, which is built for it.
  static const levelPrimary = 'primary';

  /// The UNEB scale schools have used for decades, and still use for PLE and
  /// for every result already in a filing cabinet. Points are the UACE
  /// equivalents where they apply.
  static const uneb = <GradeBand>[
    GradeBand('D1', 85, 6),
    GradeBand('D2', 80, 6),
    GradeBand('C3', 75, 5),
    GradeBand('C4', 70, 4),
    GradeBand('C5', 65, 4),
    GradeBand('C6', 60, 3),
    GradeBand('P7', 50, 2),
    GradeBand('P8', 40, 1),
    GradeBand('F9', 0, 0),
  ];

  /// The achievement levels the new lower-secondary curriculum uses instead.
  /// No aggregate, no division.
  static const achievementLevels = <GradeBand>[
    GradeBand('A', 80, 5),
    GradeBand('B', 70, 4),
    GradeBand('C', 60, 3),
    GradeBand('D', 50, 2),
    GradeBand('E', 0, 1),
  ];

  /// A plain percentage ladder, for a school that follows no national scale.
  static const percentage = <GradeBand>[
    GradeBand('A', 80, 5),
    GradeBand('B', 70, 4),
    GradeBand('C', 60, 3),
    GradeBand('D', 50, 2),
    GradeBand('F', 0, 0),
  ];

  static const bandPresets = <String, List<GradeBand>>{
    'UNEB (D1-F9)': uneb,
    'Achievement levels (A-E)': achievementLevels,
    'Percentage (A-F)': percentage,
  };

  Future<Institution> institution() async {
    final rows = await (await db).query('institution', limit: 1);
    final bands = await gradeBands();
    if (rows.isEmpty) {
      return Institution(
        level: levelPrimary,
        aggregateSubjects: 4,
        bands: bands,
      );
    }
    return Institution(
      level: rows.first['level'] as String,
      aggregateSubjects: rows.first['aggregate_subjects'] as int,
      bands: bands,
    );
  }

  /// Kept for the aggregate setting; the level itself no longer moves.
  ///
  /// Anything other than primary is refused rather than quietly stored, so a
  /// school that tries to run a secondary school on this is told where to go
  /// instead of discovering it a term of marks later.
  Future<void> setLevel(String level, {int? aggregateSubjects}) async {
    if (level != levelPrimary) {
      throw ArgumentError(
        'School Management is for primary schools. A secondary school uses '
        'Secondary Management, which reports O-level and A-level separately.',
      );
    }
    await (await db).update(
      'institution',
      {
        'level': level,
        if (aggregateSubjects != null) 'aggregate_subjects': aggregateSubjects,
      },
      where: 'id = 1',
    );
  }

  Future<List<GradeBand>> gradeBands() async {
    final rows = await (await db).query('grade_bands', orderBy: 'sort_order');
    return [
      for (final row in rows)
        GradeBand(
          row['name'] as String,
          (row['min_score'] as num).toDouble(),
          row['points'] as int,
        ),
    ];
  }

  /// Switches the whole scale to one of [bandPresets].
  Future<void> useBandPreset(String presetName) async {
    final preset = bandPresets[presetName];
    if (preset == null) throw ArgumentError('No such preset: $presetName');
    await _seedBands(await db, preset);
  }

  /// Edits one band's threshold. Thresholds must stay in descending order or
  /// a score would match two bands and the card would depend on row order.
  Future<void> setBandMinimum(String name, double minScore) async {
    if (minScore < 0 || minScore > 100) {
      throw ArgumentError('A threshold outside 0-100 is a typo');
    }
    final bands = await gradeBands();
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
      where: 'name = ?',
      whereArgs: [name],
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
    required this.school,
    required this.studentName,
    required this.admissionNo,
    required this.className,
    required this.term,
    required this.lines,
    required this.average,
    required this.position,
    required this.outOf,
  });

  /// The level and the grade bands this card is written against. Carried on
  /// the card rather than looked up by the PDF, so the document and the
  /// on-screen preview can never disagree about what a 74 is called.
  final Institution school;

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

  String gradeFor(double score) => school.gradeFor(score);

  String get grade => school.gradeFor(average);

  String get positionText => outOf == 0 ? '-' : '$position of $outOf';

  /// The aggregate: the sum of grade points over the best [n] subjects, where
  /// "best" means the lowest points on the UNEB scale.
  ///
  /// Primary only, and null on a secondary card, because the new
  /// lower-secondary curriculum removed aggregates and divisions outright.
  /// Printing one anyway would be inventing a number the ministry deleted.
  int? get aggregate {
    if (!school.usesAggregate) return null;
    final n = school.aggregateSubjects;
    if (lines.length < n) return null;
    final scored = [for (final line in lines) school.aggregatePointsFor(line.score)]
      ..sort();
    return scored.take(n).fold<int>(0, (sum, p) => sum + p);
  }

  /// PLE divisions from the aggregate over four subjects. Null whenever the
  /// aggregate is.
  String? get division {
    final total = aggregate;
    if (total == null) return null;
    if (total <= 12) return 'Division 1';
    if (total <= 23) return 'Division 2';
    if (total <= 29) return 'Division 3';
    if (total <= 34) return 'Division 4';
    return 'Ungraded';
  }
}

/// One row of the grading scale.
class GradeBand {
  const GradeBand(this.name, this.minScore, this.points);

  final String name;

  /// Inclusive lower bound. The band above it starts where this one ends.
  final double minScore;

  /// UACE-style points, for a school that ranks by points rather than by
  /// percentage. Zero on a fail.
  final int points;
}

/// What kind of school this install is, and how it grades.
class Institution {
  const Institution({
    required this.level,
    required this.aggregateSubjects,
    required this.bands,
  });

  final String level;

  /// How many subjects the aggregate counts. Four for PLE.
  final int aggregateSubjects;

  final List<GradeBand> bands;

  bool get isPrimary => level == SchoolDatabase.levelPrimary;

  /// What a class is called to the people using this. A primary school says
  /// "class", and this product is primary schools.
  String get classNoun => 'Class';
  String get classNounPlural => 'Classes';

  /// PLE still reports an aggregate over the best four subjects and a
  /// division, so this is always on here. It is off in Secondary Management,
  /// where UNEB removed both.
  bool get usesAggregate => true;

  /// The band a score falls in. Bands are ordered by threshold descending, so
  /// the first match wins; an empty table degrades to the raw score rather
  /// than throwing, because a report card that renders is worth more than one
  /// that is correct about nothing.
  String gradeFor(double score) {
    for (final band in bands) {
      if (score >= band.minScore) return band.name;
    }
    return bands.isEmpty ? score.round().toString() : bands.last.name;
  }

  /// Position of the band in the table, 1-based — which is the UNEB aggregate
  /// contribution: D1 counts 1, D2 counts 2, F9 counts 9.
  ///
  /// Derived from the row order rather than stored, so a school that edits its
  /// bands does not also have to keep a second column in step.
  int aggregatePointsFor(double score) {
    for (var i = 0; i < bands.length; i++) {
      if (score >= bands[i].minScore) return i + 1;
    }
    return bands.length;
  }
}
