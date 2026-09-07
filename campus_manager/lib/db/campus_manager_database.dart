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
  static const schemaVersion = 3;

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
        onUpgrade: _upgrade,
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
        fee_per_semester REAL NOT NULL DEFAULT 0,
        -- What is awarded at the end. It is not decoration: **higher degrees
        -- are not classified**, so a Masters transcript must not carry a
        -- First Class, and the length of the programme differs by level.
        award_level TEXT NOT NULL DEFAULT 'bachelors'
          CHECK(award_level IN ('certificate','diploma','bachelors',
                                'postgraduate_diploma','masters','phd')))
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
        year_of_study INTEGER NOT NULL DEFAULT 1,
        -- Core, elective, pre-requisite or audited. **An audited course earns
        -- no credit unit**, so it stays off the GPA and off the credit count
        -- while still being a real registration.
        category TEXT NOT NULL DEFAULT 'core'
          CHECK(category IN ('core','elective','prerequisite','audited')))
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

    // Intakes are **rows the university names**, never a fixed list.
    //
    // Makerere runs *one* intake a year, in August. Uganda Christian runs
    // three and calls them Advent, Easter and Trinity — September, January
    // and May. Kampala International runs January, April and August. UTAMU
    // runs January, May and September. Hardcoding three months would be
    // wrong for the country's largest university and wrong for most of the
    // rest in a different way.
    await d.execute('''
      CREATE TABLE intakes(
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
        -- A student belongs to an **intake** for their whole programme and
        -- sits semesters within it. Not the same thing as a semester, which
        -- is why it is its own column and its own table.
        intake_id INTEGER REFERENCES intakes(id),
        -- Day, evening, weekend or distance. A university runs the same
        -- programme across several modes at once, and the mode is a property
        -- of the student rather than of the programme.
        study_mode TEXT NOT NULL DEFAULT 'day'
          CHECK(study_mode IN ('day','evening','weekend','distance')),
        photo_path TEXT,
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

    // Every number in here is a regulation, and every regulation belongs to
    // an institution rather than to the software. They are seeded from
    // Makerere's guidelines because most Ugandan universities track them
    // closely, and they are editable because "closely" is not "exactly".
    await d.execute('''
      CREATE TABLE policy(
        id INTEGER PRIMARY KEY CHECK(id = 1),
        retake_rule TEXT NOT NULL
          CHECK(retake_rule IN ('best','last')) DEFAULT 'best',
        pass_mark REAL NOT NULL DEFAULT 50,
        min_coursework REAL NOT NULL DEFAULT 30,
        max_coursework REAL NOT NULL DEFAULT 40,
        max_exam REAL NOT NULL DEFAULT 70,
        normal_load_min INTEGER NOT NULL DEFAULT 15,
        normal_load_max INTEGER NOT NULL DEFAULT 21,
        max_load INTEGER NOT NULL DEFAULT 28,
        max_retakes INTEGER NOT NULL DEFAULT 5,
        probation_cgpa REAL NOT NULL DEFAULT 2.0,
        max_consecutive_probations INTEGER NOT NULL DEFAULT 3,
        failures_to_discontinue INTEGER NOT NULL DEFAULT 3)
    ''');

    await _createV2Tables(d);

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
    await _seedV2(d);
    for (var i = 0; i < defaultBands.length; i++) {
      await d.insert('grade_bands', {
        'name': defaultBands[i].name,
        'min_score': defaultBands[i].minScore,
        'points': defaultBands[i].points,
        'sort_order': i,
      });
    }
  }

  /// Tables added in v2.
  ///
  /// Shared by [_create] and [_upgrade] on purpose. The usual way a migration
  /// goes wrong is that the new install and the upgraded one end up with
  /// subtly different schemas, because the DDL was written twice. Here it is
  /// written once.
  static Future<void> _createV2Tables(Database d) async {
    // Coursework and examination, as separate components with their own
    // weights.
    //
    // The regulation is specific: coursework is **not less than 30% nor more
    // than 40%** of a course's marks, and the university examination is a
    // **maximum of 70%**. Coursework must be at least one test and one
    // take-home assignment, or two tests — which is why this seeds two
    // coursework rows rather than one.
    await d.execute('''
      CREATE TABLE assessment_components(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        kind TEXT NOT NULL CHECK(kind IN ('coursework','examination')),
        weight REAL NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0)
    ''');

    // A mark against one component of one enrolment. The enrolment's own
    // `score` stays the authoritative total, recomputed from these whenever
    // one changes, so nothing downstream had to learn about components.
    await d.execute('''
      CREATE TABLE component_scores(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        enrolment_id INTEGER NOT NULL
          REFERENCES enrolments(id) ON DELETE CASCADE,
        component_id INTEGER NOT NULL
          REFERENCES assessment_components(id) ON DELETE CASCADE,
        score REAL NOT NULL CHECK(score >= 0 AND score <= 100),
        UNIQUE(enrolment_id, component_id))
    ''');

    await d.execute(
      'CREATE INDEX idx_component_scores_enrolment '
      'ON component_scores(enrolment_id)',
    );
  }

  /// Seed rows added in v2. Shared by [_create] and [_upgrade].
  static Future<void> _seedV2(Database d) async {
    for (final (name, kind, weight, order) in const [
      ('Test', 'coursework', 20.0, 0),
      ('Assignment', 'coursework', 20.0, 1),
      ('University Examination', 'examination', 60.0, 2),
    ]) {
      await d.insert('assessment_components', {
        'name': name,
        'kind': kind,
        'weight': weight,
        'sort_order': order,
      });
    }

    // One intake, named for the month a Ugandan academic year most commonly
    // opens. A university with three renames this and adds two more; a
    // university with one leaves it alone.
    await d.insert('intakes', {
      'name': 'August',
      'sort_key': 'a',
      'current': 1,
    });
  }

  /// Migrations. Every bump gets a step here and the same shape in [_create].
  /// v2 -> v3: an optional photograph of the student.
  ///
  /// Nullable and never required. A campus that photographs nobody must work
  /// exactly as it does now, and a student without one shows their initials
  /// rather than a bundled silhouette -- a column of identical grey figures
  /// tells the fees desk nothing.
  static Future<void> _addPhotographs(Database d) async {
    await d.execute('ALTER TABLE students ADD COLUMN photo_path TEXT');
  }

  static Future<void> _upgrade(Database d, int from, int to) async {
    if (from < 3) await _addPhotographs(d);
    if (from < 2) {
      await _createV2Tables(d);

      await d.execute('''
        CREATE TABLE intakes(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL UNIQUE,
          sort_key TEXT NOT NULL,
          current INTEGER NOT NULL DEFAULT 0)
      ''');

      // SQLite can only add columns, so the CHECK constraints in [_create]
      // are absent on an upgraded install. The validation that matters lives
      // in the Dart above it either way — a CHECK is a second line of
      // defence, not the first.
      for (final statement in const [
        "ALTER TABLE programmes ADD COLUMN award_level TEXT NOT NULL "
            "DEFAULT 'bachelors'",
        "ALTER TABLE courses ADD COLUMN category TEXT NOT NULL DEFAULT 'core'",
        'ALTER TABLE students ADD COLUMN intake_id INTEGER',
        "ALTER TABLE students ADD COLUMN study_mode TEXT NOT NULL "
            "DEFAULT 'day'",
        'ALTER TABLE policy ADD COLUMN min_coursework REAL NOT NULL DEFAULT 30',
        'ALTER TABLE policy ADD COLUMN max_coursework REAL NOT NULL DEFAULT 40',
        'ALTER TABLE policy ADD COLUMN max_exam REAL NOT NULL DEFAULT 70',
        'ALTER TABLE policy ADD COLUMN normal_load_min INTEGER NOT NULL '
            'DEFAULT 15',
        'ALTER TABLE policy ADD COLUMN normal_load_max INTEGER NOT NULL '
            'DEFAULT 21',
        'ALTER TABLE policy ADD COLUMN max_load INTEGER NOT NULL DEFAULT 28',
        'ALTER TABLE policy ADD COLUMN max_retakes INTEGER NOT NULL DEFAULT 5',
        'ALTER TABLE policy ADD COLUMN probation_cgpa REAL NOT NULL '
            'DEFAULT 2.0',
        'ALTER TABLE policy ADD COLUMN max_consecutive_probations INTEGER '
            'NOT NULL DEFAULT 3',
        'ALTER TABLE policy ADD COLUMN failures_to_discontinue INTEGER '
            'NOT NULL DEFAULT 3',
      ]) {
        await d.execute(statement);
      }

      await _seedV2(d);

      // The grade scale gains A+ and E-, and E moves to 1.5 — the shipped
      // default was missing two bands and had one wrong against Makerere's
      // published scale. **Only if the operator has not edited it.** A
      // university that set its own bands has made a decision, and a
      // migration is not the place to overrule it.
      final existing = await d.query('grade_bands', orderBy: 'sort_order');
      final untouched =
          existing.length == 9 &&
          existing.every(
            (row) => const {'A', 'B+', 'B', 'C+', 'C', 'D+', 'D', 'E', 'F'}
                .contains(row['name']),
          );
      if (untouched) {
        await d.delete('grade_bands');
        for (var i = 0; i < defaultBands.length; i++) {
          await d.insert('grade_bands', {
            'name': defaultBands[i].name,
            'min_score': defaultBands[i].minScore,
            'points': defaultBands[i].points,
            'sort_order': i,
          });
        }
      }
    }
  }

  // ---------------------------------------------------------------- policy

  static const retakeBest = 'best';
  static const retakeLast = 'last';

  /// Makerere's published scale, which most Ugandan universities track.
  ///
  /// Editable, for the same reason the school's bands are: this is an
  /// institution's own regulation, not a fact about the world. The shipped
  /// default was missing **A+** and **E-** and had E at 1.0 rather than 1.5,
  /// which is corrected here and in the v2 migration.
  ///
  /// Note that **A+ and A are both worth 5.0**. The scale tops out; a mark of
  /// 95 earns the same points as a mark of 85, and only the letter differs.
  static const defaultBands = <CampusGradeBand>[
    CampusGradeBand('A+', 90, 5.0, 'Exceptional'),
    CampusGradeBand('A', 80, 5.0, 'Excellent'),
    CampusGradeBand('B+', 75, 4.5, 'Very good'),
    CampusGradeBand('B', 70, 4.0, 'Good'),
    CampusGradeBand('C+', 65, 3.5, 'Fairly good'),
    CampusGradeBand('C', 60, 3.0, 'Fair'),
    CampusGradeBand('D+', 55, 2.5, 'Pass'),
    CampusGradeBand('D', 50, 2.0, 'Marginal pass'),
    CampusGradeBand('E', 45, 1.5, 'Marginal fail'),
    CampusGradeBand('E-', 40, 1.0, 'Clear fail'),
    CampusGradeBand('F', 0, 0.0, 'Bad fail'),
  ];

  Future<CampusPolicy> policy() async {
    final d = await db;
    final rows = await d.query('policy', limit: 1);
    final bandRows = await d.query('grade_bands', orderBy: 'sort_order');
    final bands = [
      for (final row in bandRows)
        CampusGradeBand(
          row['name'] as String,
          (row['min_score'] as num).toDouble(),
          (row['points'] as num).toDouble(),
          // Only the shipped defaults carry an interpretation; a band the
          // operator added is theirs to leave unlabelled.
          defaultBands
              .where((b) => b.name == row['name'])
              .map((b) => b.interpretation)
              .firstOrNull ??
              '',
        ),
    ];
    if (rows.isEmpty) {
      return CampusPolicy(
        retakeRule: retakeBest,
        passMark: 50,
        bands: bands,
      );
    }

    final row = rows.first;
    int number(String column, int fallback) =>
        (row[column] as num?)?.round() ?? fallback;
    double decimal(String column, double fallback) =>
        (row[column] as num?)?.toDouble() ?? fallback;

    return CampusPolicy(
      retakeRule: row['retake_rule'] as String,
      passMark: decimal('pass_mark', 50),
      bands: bands,
      minCoursework: decimal('min_coursework', 30),
      maxCoursework: decimal('max_coursework', 40),
      maxExam: decimal('max_exam', 70),
      normalLoadMin: number('normal_load_min', 15),
      normalLoadMax: number('normal_load_max', 21),
      maxLoad: number('max_load', 28),
      maxRetakes: number('max_retakes', 5),
      probationCgpa: decimal('probation_cgpa', 2.0),
      maxConsecutiveProbations: number('max_consecutive_probations', 3),
      failuresToDiscontinue: number('failures_to_discontinue', 3),
    );
  }

  Future<void> setRetakeRule(String rule) async {
    if (rule != retakeBest && rule != retakeLast) {
      throw ArgumentError('A retake counts the best attempt or the last one');
    }
    await (await db).update('policy', {'retake_rule': rule}, where: 'id = 1');
  }

  /// Moves one grade band's threshold.
  ///
  /// The bands are rows for the same reason the school's are: this is an
  /// institution's own regulation. A university that grades on four bands of
  /// its own is not wrong, it is a different university.
  Future<void> setBandMinimum(String name, double minScore) async {
    if (minScore < 0 || minScore > 100) {
      throw ArgumentError('A threshold sits between 0 and 100');
    }
    await (await db).update(
      'grade_bands',
      {'min_score': minScore},
      where: 'name = ?',
      whereArgs: [name],
    );
  }

  Future<void> setRetakePolicy({
    int? maxRetakes,
    double? probationCgpa,
    int? failuresToDiscontinue,
    int? maxConsecutiveProbations,
  }) async {
    if (maxRetakes != null && maxRetakes < 1) {
      throw ArgumentError('A student must be allowed at least one retake');
    }
    if (probationCgpa != null && (probationCgpa < 0 || probationCgpa > 5)) {
      throw ArgumentError('A CGPA threshold sits on the 5-point scale');
    }
    await (await db).update('policy', {
      if (maxRetakes != null) 'max_retakes': maxRetakes,
      if (probationCgpa != null) 'probation_cgpa': probationCgpa,
      if (failuresToDiscontinue != null)
        'failures_to_discontinue': failuresToDiscontinue,
      if (maxConsecutiveProbations != null)
        'max_consecutive_probations': maxConsecutiveProbations,
    }, where: 'id = 1');
  }

  Future<void> setLoadPolicy({
    int? normalLoadMin,
    int? normalLoadMax,
    int? maxLoad,
  }) async {
    final policy = await this.policy();
    final min = normalLoadMin ?? policy.normalLoadMin;
    final max = normalLoadMax ?? policy.normalLoadMax;
    final ceiling = maxLoad ?? policy.maxLoad;
    if (min > max) {
      throw ArgumentError('The normal minimum load is above its maximum');
    }
    if (max > ceiling) {
      throw ArgumentError('The normal maximum load is above the ceiling');
    }
    await (await db).update('policy', {
      'normal_load_min': min,
      'normal_load_max': max,
      'max_load': ceiling,
    }, where: 'id = 1');
  }

  // ------------------------------------------------------ assessment split

  static const componentCoursework = 'coursework';
  static const componentExamination = 'examination';

  Future<List<AssessmentComponent>> components() async {
    final rows = await (await db).query(
      'assessment_components',
      orderBy: 'sort_order',
    );
    return [
      for (final row in rows)
        AssessmentComponent(
          id: row['id'] as int,
          name: row['name'] as String,
          kind: row['kind'] as String,
          weight: (row['weight'] as num).toDouble(),
        ),
    ];
  }

  /// Rewrites the assessment split, validated against the regulation.
  ///
  /// Checked as a **set**, not row by row, because the rule is about totals:
  /// coursework between 30 and 40 inclusive, examination no more than 70, and
  /// the whole thing adding to 100. A screen that let an operator save 40/70
  /// would be producing marks out of 110 and nobody would notice until a
  /// transcript looked wrong.
  Future<void> setComponents(List<AssessmentComponent> components) async {
    if (components.isEmpty) {
      throw ArgumentError('A course is assessed by at least one component');
    }
    final policy = await this.policy();

    var coursework = 0.0;
    var exam = 0.0;
    for (final component in components) {
      if (component.weight <= 0) {
        throw ArgumentError('A component weighted zero is not a component');
      }
      if (component.kind == componentCoursework) {
        coursework += component.weight;
      } else {
        exam += component.weight;
      }
    }

    if (coursework < policy.minCoursework || coursework > policy.maxCoursework) {
      throw ArgumentError(
        'Coursework must be between ${policy.minCoursework.round()}% and '
        '${policy.maxCoursework.round()}% — this is ${coursework.round()}%',
      );
    }
    if (exam > policy.maxExam) {
      throw ArgumentError(
        'The examination may be at most ${policy.maxExam.round()}% — '
        'this is ${exam.round()}%',
      );
    }
    if ((coursework + exam - 100).abs() > 0.001) {
      throw ArgumentError(
        'The components add to ${(coursework + exam).round()}%, not 100%',
      );
    }

    final d = await db;
    await d.transaction((txn) async {
      // **Updated in place, never replaced.** Deleting and re-inserting would
      // hand every component a new id, and `component_scores` cascades on
      // delete — so re-weighting a course would silently destroy every mark
      // already entered against it. A component with no id is new; one whose
      // id is absent from the list is genuinely being removed.
      final keep = <int>{};
      for (var i = 0; i < components.length; i++) {
        final component = components[i];
        final values = {
          'name': component.name.trim(),
          'kind': component.kind,
          'weight': component.weight,
          'sort_order': i,
        };
        if (component.id > 0) {
          keep.add(component.id);
          await txn.update(
            'assessment_components',
            values,
            where: 'id = ?',
            whereArgs: [component.id],
          );
        } else {
          keep.add(await txn.insert('assessment_components', values));
        }
      }
      await txn.delete(
        'assessment_components',
        where: 'id NOT IN (${keep.map((_) => '?').join(',')})',
        whereArgs: keep.toList(),
      );
    });

    // Every total recorded from components is now stale. Recomputing is
    // cheaper than explaining to a registrar why last term's marks moved
    // when they changed this term's weights — they should move, and now.
    await _recomputeAllScores();
  }

  /// Records one component's mark and recomputes the enrolment's total.
  ///
  /// A **missing component is missing, not zero**: the weights of whatever
  /// has been entered are re-normalised, so a course with coursework in and
  /// the examination not yet marked reports the coursework mark rather than
  /// 40% of it. Marking the gap as zero would fail a whole cohort on the
  /// ordinary lag between a test and a final exam.
  Future<void> recordComponentScore({
    required int enrolmentId,
    required int componentId,
    required double? score,
  }) async {
    if (score != null && (score < 0 || score > 100)) {
      throw ArgumentError('A score must be between 0 and 100');
    }
    final d = await db;
    if (score == null) {
      await d.delete(
        'component_scores',
        where: 'enrolment_id = ? AND component_id = ?',
        whereArgs: [enrolmentId, componentId],
      );
    } else {
      await d.insert('component_scores', {
        'enrolment_id': enrolmentId,
        'component_id': componentId,
        'score': score,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await _recomputeScore(enrolmentId);
  }

  /// Component marks for a whole course register in one query.
  ///
  /// The alternative is a round trip per student, which on a register of two
  /// hundred is two hundred queries to draw one table.
  Future<Map<int, Map<int, double>>> componentScoresForRegister({
    required int courseId,
    required int semesterId,
  }) async {
    final rows = await (await db).rawQuery(
      '''SELECT cs.enrolment_id, cs.component_id, cs.score
         FROM component_scores cs
         JOIN enrolments e ON e.id = cs.enrolment_id
         WHERE e.course_id = ? AND e.semester_id = ?''',
      [courseId, semesterId],
    );
    final out = <int, Map<int, double>>{};
    for (final row in rows) {
      out.putIfAbsent(row['enrolment_id'] as int, () => {})[row['component_id']
              as int] =
          (row['score'] as num).toDouble();
    }
    return out;
  }

  Future<Map<int, double>> componentScoresFor(int enrolmentId) async {
    final rows = await (await db).query(
      'component_scores',
      where: 'enrolment_id = ?',
      whereArgs: [enrolmentId],
    );
    return {
      for (final row in rows)
        row['component_id'] as int: (row['score'] as num).toDouble(),
    };
  }

  Future<void> _recomputeScore(int enrolmentId) async {
    final scores = await componentScoresFor(enrolmentId);
    final total = weightedTotal(await components(), scores);
    await (await db).update(
      'enrolments',
      {'score': total},
      where: 'id = ?',
      whereArgs: [enrolmentId],
    );
  }

  Future<void> _recomputeAllScores() async {
    final rows = await (await db).rawQuery(
      'SELECT DISTINCT enrolment_id FROM component_scores',
    );
    for (final row in rows) {
      await _recomputeScore(row['enrolment_id'] as int);
    }
  }

  /// Combines component marks by their weights, re-normalising over whatever
  /// is present. Returns null when nothing has been entered at all — which is
  /// not the same as a total of zero.
  static double? weightedTotal(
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
    if (totalWeight == 0) return null;
    return (weighted / totalWeight * 100).roundToDouble() / 100;
  }

  // --------------------------------------------------------------- intakes

  Future<int> addIntake(String name, {String? sortKey, bool current = false})
  async {
    if (name.trim().isEmpty) throw ArgumentError('An intake needs a name');
    final d = await db;
    if (current) await d.update('intakes', {'current': 0});
    return d.insert('intakes', {
      'name': name.trim(),
      'sort_key': (sortKey ?? name).trim(),
      'current': current ? 1 : 0,
    });
  }

  Future<List<Map<String, Object?>>> intakes() async =>
      (await db).query('intakes', orderBy: 'sort_key');

  Future<Map<String, Object?>?> currentIntake() async {
    final rows = await (await db).query(
      'intakes',
      where: 'current = 1',
      limit: 1,
    );
    if (rows.isNotEmpty) return rows.first;
    final any = await intakes();
    return any.isEmpty ? null : any.last;
  }

  static const modeDay = 'day';
  static const modeEvening = 'evening';
  static const modeWeekend = 'weekend';
  static const modeDistance = 'distance';
  static const studyModes = [modeDay, modeEvening, modeWeekend, modeDistance];

  static const awardCertificate = 'certificate';
  static const awardDiploma = 'diploma';
  static const awardBachelors = 'bachelors';
  static const awardPostgraduateDiploma = 'postgraduate_diploma';
  static const awardMasters = 'masters';
  static const awardPhd = 'phd';
  static const awardLevels = [
    awardCertificate,
    awardDiploma,
    awardBachelors,
    awardPostgraduateDiploma,
    awardMasters,
    awardPhd,
  ];

  /// **Higher degrees are not classified.**
  ///
  /// Makerere classifies bachelors degrees into First, Second Upper, Second
  /// Lower and Pass. Masters and PhD awards carry no class at all. Printing
  /// "First Class" on a Masters transcript would be inventing a distinction
  /// the regulation does not grant.
  static bool isClassified(String awardLevel) =>
      awardLevel != awardMasters && awardLevel != awardPhd;

  static String awardLabel(String level) => switch (level) {
    awardCertificate => 'Certificate',
    awardDiploma => 'Diploma',
    awardBachelors => 'Bachelors',
    awardPostgraduateDiploma => 'Postgraduate Diploma',
    awardMasters => 'Masters',
    awardPhd => 'PhD',
    _ => level,
  };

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
    String awardLevel = awardBachelors,
  }) async {
    if (code.trim().isEmpty) throw ArgumentError('A programme needs a code');
    if (name.trim().isEmpty) throw ArgumentError('A programme needs a name');
    if (years < 1) throw ArgumentError('A programme lasts at least a year');
    if (feePerSemester < 0) throw ArgumentError('A fee cannot be negative');
    if (!awardLevels.contains(awardLevel)) {
      throw ArgumentError('Unknown award level "$awardLevel"');
    }
    return (await db).insert('programmes', {
      'department_id': departmentId,
      'code': code.trim().toUpperCase(),
      'name': name.trim(),
      'years': years,
      'fee_per_semester': feePerSemester,
      'award_level': awardLevel,
    });
  }

  Future<int> addCourse({
    int? programmeId,
    required String code,
    required String name,
    int creditUnits = 3,
    int yearOfStudy = 1,
    String category = 'core',
  }) async {
    if (code.trim().isEmpty) throw ArgumentError('A course needs a code');
    if (name.trim().isEmpty) throw ArgumentError('A course needs a name');
    const categories = {'core', 'elective', 'prerequisite', 'audited'};
    if (!categories.contains(category)) {
      throw ArgumentError('Unknown course category "$category"');
    }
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
      'category': category,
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

  Future<void> setStudentIntake(int studentId, int? intakeId) async =>
      (await db).update(
        'students',
        {'intake_id': intakeId},
        where: 'id = ?',
        whereArgs: [studentId],
      );

  Future<void> setStudentMode(int studentId, String mode) async {
    if (!studyModes.contains(mode)) {
      throw ArgumentError('Unknown study mode "$mode"');
    }
    await (await db).update(
      'students',
      {'study_mode': mode},
      where: 'id = ?',
      whereArgs: [studentId],
    );
  }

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
      // Chronological, oldest first. A semester selector reading "2027/1,
      // 2026/2, 2026/1" from left to right makes a registrar hesitate every
      // time, and the current semester is preselected anyway.
      (await db).query('semesters', orderBy: 'sort_key');

  Future<Map<String, Object?>?> currentSemester() async {
    final rows = await (await db).query(
      'semesters',
      where: 'current = 1',
      limit: 1,
    );
    if (rows.isNotEmpty) return rows.first;
    // Nothing marked current: the latest semester is the best guess.
    final any = await semesters();
    return any.isEmpty ? null : any.last;
  }

  // -------------------------------------------------------------- students

  Future<int> addStudent({
    required String registrationNo,
    required String name,
    int? programmeId,
    int yearOfStudy = 1,
    String phone = '',
    String email = '',
    int? intakeId,
    String studyMode = modeDay,
  }) async {
    if (registrationNo.trim().isEmpty) {
      throw ArgumentError('A student needs a registration number');
    }
    if (name.trim().isEmpty) throw ArgumentError('A student needs a name');
    if (!studyModes.contains(studyMode)) {
      throw ArgumentError('Unknown study mode "$studyMode"');
    }
    return (await db).insert('students', {
      'registration_no': registrationNo.trim().toUpperCase(),
      'name': name.trim(),
      'programme_id': programmeId,
      'year_of_study': yearOfStudy,
      'phone': phone.trim(),
      'email': email.trim(),
      'intake_id': intakeId ?? (await currentIntake())?['id'],
      'study_mode': studyMode,
      'active': 1,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  /// Puts a photograph on a student, or takes it off with null.
  ///
  /// The path is stored, never the bytes: `PhotoStore` has already copied the
  /// file into the campus's own folder, so the row points at somewhere that
  /// survives the original being tidied out of Downloads.
  Future<void> setStudentPhoto(int studentId, String? path) async =>
      (await db).update(
        'students',
        {'photo_path': path},
        where: 'id = ?',
        whereArgs: [studentId],
      );

  Future<List<Map<String, Object?>>> students({String? query}) async =>
      (await db).rawQuery(
        '''SELECT s.*, p.code AS programme_code, p.name AS programme_name,
                  p.fee_per_semester, p.award_level, i.name AS intake
           FROM students s
           LEFT JOIN programmes p ON p.id = s.programme_id
           LEFT JOIN intakes i ON i.id = s.intake_id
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

    // The regulations, checked here rather than on a screen, because
    // enrolment happens from more than one place and a rule enforced in only
    // some of them is not a rule.
    final policy = await this.policy();
    final standing = await retakeStandingFor(studentId);
    final courseRows = await d.query(
      'courses',
      where: 'id = ?',
      whereArgs: [courseId],
      limit: 1,
    );
    if (courseRows.isEmpty) throw ArgumentError('No such course');
    final course = courseRows.first;
    final label = '${course['code']} - ${course['name']}';
    final isRetake = attempt > 1;

    // Three failures of the same course discontinues; a fourth sitting is
    // not something to register, it is a board matter.
    if (standing.discontinuing.contains(label)) {
      throw ArgumentError(
        '$label has been failed ${policy.failuresToDiscontinue} times. '
        'That is a discontinuation, not another retake.',
      );
    }

    // "A student shall not be allowed to accumulate more than five retake
    // Courses at a time." *At a time* is the operative phrase: the cap is on
    // how many retakes are registered in one semester, not on how many a
    // student has ever failed. Past it they stay back and clear the backlog
    // over more than one semester rather than sitting six at once.
    if (isRetake) {
      final already = await retakesRegistered(
        studentId: studentId,
        semesterId: semesterId,
      );
      if (already >= policy.maxRetakes) {
        throw ArgumentError(
          'That would be ${already + 1} retakes this semester, and the limit '
          'is ${policy.maxRetakes}. $label waits for the next one.',
        );
      }
    }

    if (course['category'] != 'audited') {
      final load = await loadFor(studentId, semesterId);
      final after = load + (course['credit_units'] as int);
      if (after > policy.maxLoad) {
        throw ArgumentError(
          'That would be $after credit units this semester, above the '
          'maximum of ${policy.maxLoad}',
        );
      }
    }

    return d.insert('enrolments', {
      'student_id': studentId,
      'course_id': courseId,
      'semester_id': semesterId,
      'attempt': attempt,
      'enrolled_at': DateTime.now().toIso8601String(),
    });
  }

  /// Records a course total directly, bypassing the components.
  ///
  /// Still supported, because a university migrating a legacy record has a
  /// total and no breakdown. It **clears any component marks** on that
  /// enrolment: leaving them would mean the total on screen no longer being
  /// the total the components add up to, and the two disagreeing silently.
  Future<void> recordScore(int enrolmentId, double? score) async {
    if (score != null && (score < 0 || score > 100)) {
      throw ArgumentError('A score must be between 0 and 100');
    }
    final d = await db;
    await d.delete(
      'component_scores',
      where: 'enrolment_id = ?',
      whereArgs: [enrolmentId],
    );
    await d.update(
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
              c.id AS course_id, c.code, c.name, c.credit_units, c.category,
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

  // ---------------------------------------------------- load and retakes

  /// Credit units a student is carrying in a semester.
  ///
  /// **Audited courses are excluded.** An audited course earns no credit
  /// unit, so counting it toward the load would stop a student registering
  /// for work that actually counts.
  Future<int> loadFor(int studentId, int semesterId) async {
    final rows = await (await db).rawQuery(
      '''SELECT COALESCE(SUM(c.credit_units), 0) AS load
         FROM enrolments e JOIN courses c ON c.id = e.course_id
         WHERE e.student_id = ? AND e.semester_id = ?
           AND c.category != ?''',
      [studentId, semesterId, 'audited'],
    );
    return ((rows.first['load'] ?? 0) as num).round();
  }

  /// How many retakes a student has already registered in a semester.
  ///
  /// A retake is any sitting after the first, which is what `attempt > 1`
  /// means and why the attempt number is computed rather than supplied.
  Future<int> retakesRegistered({
    required int studentId,
    required int semesterId,
  }) async {
    final rows = await (await db).rawQuery(
      'SELECT COUNT(*) AS n FROM enrolments '
      'WHERE student_id = ? AND semester_id = ? AND attempt > 1',
      [studentId, semesterId],
    );
    return ((rows.first['n'] ?? 0) as int);
  }

  /// Every attempt this student has made at every course, worst first.
  Future<List<Map<String, Object?>>> attemptsOf(int studentId) async =>
      (await db).rawQuery(
        '''SELECT e.course_id, e.attempt, e.score, c.code, c.name,
                  c.credit_units, c.category, s.sort_key
           FROM enrolments e
           JOIN courses c ON c.id = e.course_id
           JOIN semesters s ON s.id = e.semester_id
           WHERE e.student_id = ?
           ORDER BY s.sort_key, e.attempt''',
        [studentId],
      );

  /// Where a student stands on retakes: what they are carrying, what has
  /// earned a warning, and what would discontinue them.
  ///
  /// The three outcomes are different regulations and are reported
  /// separately, because a registrar acting on them does different things:
  /// a carried retake is registered next semester, a warning is written to
  /// the student, and a discontinuation goes to the board.
  Future<RetakeStanding> retakeStandingFor(int studentId) async {
    final policy = await this.policy();
    final attempts = await attemptsOf(studentId);

    final failures = <int, int>{};
    final best = <int, double>{};
    final labels = <int, String>{};
    for (final row in attempts) {
      final courseId = row['course_id'] as int;
      labels[courseId] = '${row['code']} - ${row['name']}';
      final score = (row['score'] as num?)?.toDouble();
      // An unmarked attempt is not a failure. A course still being taught
      // has not been failed by anybody.
      if (score == null) continue;
      if (score < policy.passMark) {
        failures[courseId] = (failures[courseId] ?? 0) + 1;
      }
      final current = best[courseId];
      if (current == null || score > current) best[courseId] = score;
    }

    final outstanding = <String>[];
    final warnings = <String>[];
    final discontinuing = <String>[];
    for (final entry in failures.entries) {
      final courseId = entry.key;
      final label = labels[courseId] ?? '';
      final passed = (best[courseId] ?? 0) >= policy.passMark;

      if (entry.value >= policy.failuresToDiscontinue) {
        discontinuing.add(label);
      } else if (entry.value == policy.failuresToDiscontinue - 1) {
        warnings.add(label);
      }
      // Carried only while still unpassed. A course failed once and passed on
      // the retake is history, not a burden.
      if (!passed) outstanding.add(label);
    }

    outstanding.sort();
    warnings.sort();
    discontinuing.sort();
    return RetakeStanding(
      outstanding: outstanding,
      warnings: warnings,
      discontinuing: discontinuing,
      maxRetakes: policy.maxRetakes,
    );
  }

  /// CGPA using only what was sat up to and including [sortKey].
  ///
  /// Needed because progression is judged **at a semester**, not from the
  /// whole record: a student on probation in year one who recovers is not
  /// retrospectively taken off probation, and the three-consecutive count
  /// depends on how things stood at the time.
  Future<double> cgpaAsAt(int studentId, String sortKey) async {
    final policy = await this.policy();
    final rows = await (await db).rawQuery(
      '''SELECT e.attempt, e.score, c.id AS course_id, c.credit_units,
                c.category
         FROM enrolments e
         JOIN courses c ON c.id = e.course_id
         JOIN semesters s ON s.id = e.semester_id
         WHERE e.student_id = ? AND s.sort_key <= ?
         ORDER BY s.sort_key, e.attempt''',
      [studentId, sortKey],
    );

    // Retakes collapse to the counted attempt first, exactly as the
    // transcript does — otherwise a retaken course would be weighed twice.
    final counted = <int, ({double score, int attempt, int credits})>{};
    for (final row in rows) {
      if (row['category'] == 'audited') continue;
      final score = (row['score'] as num?)?.toDouble();
      if (score == null) continue;
      final courseId = row['course_id'] as int;
      final attempt = row['attempt'] as int;
      final credits = row['credit_units'] as int;
      final existing = counted[courseId];
      if (existing == null) {
        counted[courseId] = (score: score, attempt: attempt, credits: credits);
        continue;
      }
      final takeThis = policy.retakeRule == retakeLast
          ? attempt > existing.attempt
          : score > existing.score;
      if (takeThis) {
        counted[courseId] = (score: score, attempt: attempt, credits: credits);
      }
    }

    var weighted = 0.0;
    var credits = 0;
    for (final line in counted.values) {
      weighted += policy.pointsFor(line.score) * line.credits;
      credits += line.credits;
    }
    if (credits == 0) return 0;
    return (weighted / credits * 100).roundToDouble() / 100;
  }

  /// How a student stands at the end of a semester, and why.
  ///
  /// Four outcomes rather than three. The guidelines define Normal Progress
  /// as having **passed every course registered for** and Probationary
  /// Progress as a CGPA below 2.0 — which leaves out the commonest case of
  /// all: a student with a healthy CGPA who failed one course. They are not
  /// on probation and they are not on normal progress either. They are
  /// carrying a retake, and saying so is more use to a registrar than
  /// forcing them into whichever of the two boxes fits worse.
  Future<Progression> progressionFor({
    required int studentId,
    required int semesterId,
  }) async {
    final d = await db;
    final policy = await this.policy();

    final semesterRows = await d.query(
      'semesters',
      where: 'id = ?',
      whereArgs: [semesterId],
      limit: 1,
    );
    if (semesterRows.isEmpty) {
      return const Progression(status: statusNormal, reason: '', cgpa: 0);
    }
    final sortKey = semesterRows.first['sort_key'] as String;
    final cgpa = await cgpaAsAt(studentId, sortKey);
    final standing = await retakeStandingFor(studentId);

    // Discontinuation first: it is the only outcome that ends the matter.
    if (standing.discontinuing.isNotEmpty) {
      return Progression(
        status: statusDiscontinued,
        reason:
            'Failed ${standing.discontinuing.first} at the '
            '${_ordinal(policy.failuresToDiscontinue)} attempt',
        cgpa: cgpa,
      );
    }

    final probations = await _consecutiveProbations(
      studentId: studentId,
      throughSortKey: sortKey,
      threshold: policy.probationCgpa,
    );
    if (probations >= policy.maxConsecutiveProbations) {
      return Progression(
        status: statusDiscontinued,
        reason:
            '$probations consecutive semesters below a CGPA of '
            '${policy.probationCgpa.toStringAsFixed(1)}',
        cgpa: cgpa,
      );
    }

    if (cgpa < policy.probationCgpa) {
      return Progression(
        status: statusProbation,
        reason:
            'CGPA ${cgpa.toStringAsFixed(2)} is below '
            '${policy.probationCgpa.toStringAsFixed(1)}',
        cgpa: cgpa,
        outstandingRetakes: standing.outstanding.length,
      );
    }

    if (standing.outstanding.isNotEmpty) {
      return Progression(
        status: statusRetake,
        reason: standing.outstanding.length == 1
            ? 'Carrying a retake in ${standing.outstanding.first}'
            : 'Carrying ${standing.outstanding.length} retakes',
        cgpa: cgpa,
        outstandingRetakes: standing.outstanding.length,
      );
    }

    return Progression(
      status: statusNormal,
      reason: 'Passed every course registered for',
      cgpa: cgpa,
    );
  }

  /// How many semesters in a row, ending at [throughSortKey], closed below
  /// the probation threshold.
  Future<int> _consecutiveProbations({
    required int studentId,
    required String throughSortKey,
    required double threshold,
  }) async {
    final rows = await (await db).rawQuery(
      '''SELECT DISTINCT s.sort_key FROM enrolments e
         JOIN semesters s ON s.id = e.semester_id
         WHERE e.student_id = ? AND s.sort_key <= ?
         ORDER BY s.sort_key''',
      [studentId, throughSortKey],
    );

    var run = 0;
    for (final row in rows) {
      final cgpa = await cgpaAsAt(studentId, row['sort_key'] as String);
      // A semester with nothing marked yet says nothing either way, so it
      // neither counts nor breaks the run.
      if (cgpa == 0) continue;
      run = cgpa < threshold ? run + 1 : 0;
    }
    return run;
  }

  static const statusNormal = 'normal';
  static const statusRetake = 'retake';
  static const statusProbation = 'probation';
  static const statusDiscontinued = 'discontinued';

  static String _ordinal(int n) => switch (n) {
    1 => 'first',
    2 => 'second',
    3 => 'third',
    4 => 'fourth',
    _ => '${n}th',
  };

  // ------------------------------------------------------------ transcript

  /// Everything a transcript prints, with the GPA already worked out.
  Future<Transcript?> transcriptFor(int studentId) async {
    final d = await db;
    final rows = await d.rawQuery(
      '''SELECT s.id, s.name, s.registration_no, s.year_of_study,
                s.study_mode, i.name AS intake,
                p.code AS programme_code, p.name AS programme_name,
                p.award_level, f.name AS faculty
         FROM students s
         LEFT JOIN programmes p ON p.id = s.programme_id
         LEFT JOIN departments dep ON dep.id = p.department_id
         LEFT JOIN faculties f ON f.id = dep.faculty_id
         LEFT JOIN intakes i ON i.id = s.intake_id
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
        category: (row['category'] ?? 'core') as String,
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
      awardLevel: (rows.first['award_level'] ?? awardBachelors) as String,
      studyMode: (rows.first['study_mode'] ?? modeDay) as String,
      intake: (rows.first['intake'] ?? '') as String,
      semesters: bySemester,
      retakeRule: policy.retakeRule,
      passMark: policy.passMark,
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

/// One part of a course's assessment: a test, an assignment, the examination.
class AssessmentComponent {
  const AssessmentComponent({
    required this.id,
    required this.name,
    required this.kind,
    required this.weight,
  });

  final int id;
  final String name;

  /// `coursework` or `examination`. The kind is what the 30–40% and ≤70%
  /// limits are checked against, so it cannot be inferred from the name.
  final String kind;
  final double weight;

  bool get isCoursework => kind == CampusDatabase.componentCoursework;

  AssessmentComponent copyWith({String? name, String? kind, double? weight}) =>
      AssessmentComponent(
        id: id,
        name: name ?? this.name,
        kind: kind ?? this.kind,
        weight: weight ?? this.weight,
      );
}

/// One row of the university's grading regulation.
class CampusGradeBand {
  const CampusGradeBand(
    this.name,
    this.minScore,
    this.points, [
    this.interpretation = '',
  ]);

  final String name;
  final double minScore;

  /// "Marginal pass", "Clear fail". Printed beside the grade so a transcript
  /// says what the letter means rather than assuming the reader knows.
  final String interpretation;

  /// Grade points. The number a GPA is actually made of; the letter is the
  /// label on it.
  final double points;
}

class CampusPolicy {
  const CampusPolicy({
    required this.retakeRule,
    required this.passMark,
    required this.bands,
    this.minCoursework = 30,
    this.maxCoursework = 40,
    this.maxExam = 70,
    this.normalLoadMin = 15,
    this.normalLoadMax = 21,
    this.maxLoad = 28,
    this.maxRetakes = 5,
    this.probationCgpa = 2.0,
    this.maxConsecutiveProbations = 3,
    this.failuresToDiscontinue = 3,
  });

  final String retakeRule;

  /// 50%, grade D. Credits are earned at D or better.
  final double passMark;
  final List<CampusGradeBand> bands;

  /// Coursework is not less than 30% nor more than 40% of a course's marks.
  final double minCoursework;
  final double maxCoursework;

  /// The university examination is a maximum of 70%.
  final double maxExam;

  /// Normal semester load, in credit units.
  final int normalLoadMin;
  final int normalLoadMax;

  /// Maximum semester load. The headroom above the normal maximum exists
  /// **specifically so a student can carry retakes**, which is why it is a
  /// separate number rather than a fudge factor.
  final int maxLoad;

  /// "A student shall not be allowed to accumulate more than five retake
  /// Courses at a time." Past this, the student stays back to clear the
  /// backlog rather than registering for a new semester's work.
  final int maxRetakes;

  /// Below this CGPA a student progresses on probation.
  final double probationCgpa;

  /// Three consecutive probations discontinues.
  final int maxConsecutiveProbations;

  /// Three failures of the same course discontinues. The second is a warning.
  final int failuresToDiscontinue;

  String gradeFor(double score) {
    for (final band in bands) {
      if (score >= band.minScore) return band.name;
    }
    return bands.isEmpty ? score.round().toString() : bands.last.name;
  }

  String interpretationFor(double score) {
    for (final band in bands) {
      if (score >= band.minScore) return band.interpretation;
    }
    return '';
  }

  double pointsFor(double score) {
    for (final band in bands) {
      if (score >= band.minScore) return band.points;
    }
    return 0;
  }
}

/// What a student is carrying on retakes.
class RetakeStanding {
  const RetakeStanding({
    required this.outstanding,
    required this.warnings,
    required this.discontinuing,
    required this.maxRetakes,
  });

  /// Courses failed and not yet passed. These are the ones registered again
  /// next time the course is offered.
  final List<String> outstanding;

  /// Courses failed at the second attempt. The regulation says a warning.
  final List<String> warnings;

  /// Courses failed at the third. The regulation says discontinuation.
  final List<String> discontinuing;

  final int maxRetakes;

  /// "A student shall not be allowed to accumulate more than five retake
  /// Courses at a time." Past this they stay back and clear the backlog
  /// rather than registering a fresh semester's work on top of it.
  bool get overLimit => outstanding.length > maxRetakes;
  bool get atLimit => outstanding.length >= maxRetakes;
}

/// Where a student stands at the end of a semester.
class Progression {
  const Progression({
    required this.status,
    required this.reason,
    required this.cgpa,
    this.outstandingRetakes = 0,
  });

  final String status;

  /// Always populated. A status without a reason is something a registrar has
  /// to go and reconstruct by hand, which is the state this replaces.
  final String reason;
  final double cgpa;
  final int outstandingRetakes;

  bool get isNormal => status == CampusDatabase.statusNormal;
  bool get isDiscontinued => status == CampusDatabase.statusDiscontinued;

  String get label => switch (status) {
    CampusDatabase.statusNormal => 'Normal progress',
    CampusDatabase.statusRetake => 'Progressing with retakes',
    CampusDatabase.statusProbation => 'Probationary progress',
    CampusDatabase.statusDiscontinued => 'Discontinued',
    _ => status,
  };
}

typedef TranscriptLine = ({
  String code,
  String name,
  int creditUnits,
  int attempt,
  String category,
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
    this.passMark = 50,
    this.awardLevel = CampusDatabase.awardBachelors,
    this.studyMode = CampusDatabase.modeDay,
    this.intake = '',
  });

  final String studentName;
  final String registrationNo;
  final String programme;
  final String faculty;
  final int yearOfStudy;

  /// What is awarded at the end. It decides whether the transcript carries a
  /// class at all.
  final String awardLevel;

  /// Day, evening, weekend or distance.
  final String studyMode;

  /// The intake the student belongs to, for the whole programme.
  final String intake;

  /// Semester name -> its lines, in the order they were sat.
  final Map<String, List<TranscriptLine>> semesters;

  final String retakeRule;

  /// The mark at which a credit is earned. 50%, grade D.
  final double passMark;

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
        // An audited course earns no credit unit, so it appears on the
        // transcript and stays out of the GPA entirely.
        if (line.category == 'audited') continue;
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

  /// Credit units actually earned.
  ///
  /// **Earned at the pass mark, not at any non-zero grade point.** A mark of
  /// 49 is an E: it scores 1.5 points, which drag the GPA down, and it earns
  /// no credit at all. Counting anything above zero points as earned — which
  /// this used to do — inflates a student's credit total by every course they
  /// nearly passed, and a credit total is what a graduation board checks.
  int get creditsEarned => countedLines
      .where((l) => (l.score ?? 0) >= passMark)
      .fold(0, (sum, l) => sum + l.creditUnits);

  /// Whether this award is classified at all.
  ///
  /// **Higher degrees are not.** Masters and PhD awards carry no class under
  /// the regulation, and a transcript that printed "First Class" on one would
  /// be inventing a distinction the university does not grant. This was a
  /// real bug: the classification getter used to answer for every level.
  bool get isClassified => CampusDatabase.isClassified(awardLevel);

  /// Class of degree from the CGPA, on the 5-point scale — or **null for a
  /// higher degree**, which is not the same as "not yet classified".
  String? get classification {
    if (!isClassified) return null;
    final score = cgpa;
    if (score >= 4.4) return 'First Class';
    if (score >= 3.6) return 'Second Class, Upper Division';
    if (score >= 2.8) return 'Second Class, Lower Division';
    if (score >= 2.0) return 'Pass';
    return 'Not yet classified';
  }

  /// What to print where a class would go. Says plainly why there is none,
  /// rather than leaving a blank that reads as missing data.
  String get classificationLine =>
      classification ??
      '${CampusDatabase.awardLabel(awardLevel)} awards are not classified';
}
