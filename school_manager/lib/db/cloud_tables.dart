import 'package:theye_pos/theye_pos.dart';

/// Which of this product's tables are mirrored to the company's cloud copy.
///
/// **An explicit list, never an enumeration.** `sqlite_master` would hand over
/// `staff` — username, password hash and plaintext — on the first sync, and
/// there is no way to be sure a future table is safe except for a person to
/// have decided it is.
///
/// It lives here rather than in `main()` so that a test can read it: see
/// `test/cloud_tables_test.dart`, which opens the real schema and proves every
/// name resolves and none carries a credential.
///
/// attendance is the table that made the watermark necessary: it grows as
/// students times days, and the sync used to re-send all of it after every
/// fee payment.
const List<CloudTable> cloudTables = [
  ...CloudSync.coreTables,
  CloudTable('institution'),
  CloudTable('classes'),
  CloudTable('subjects'),
  CloudTable('students'),
  CloudTable('marks'),
  CloudTable('attendance', appendOnly: true),
  CloudTable('fee_items'),
  CloudTable('fee_payments', appendOnly: true),
  CloudTable('grade_bands'),
  CloudTable('timetable'),
];
