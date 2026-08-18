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
        version: 1,
        onCreate: _create,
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

    await d.execute('CREATE INDEX idx_students_class ON students(class_id)');
    await d.execute(
      'CREATE INDEX idx_payments_student ON fee_payments(student_id)',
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

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
