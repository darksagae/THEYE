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
/// combination_subjects and student_subjects are the composite-key tables the
/// old sync collapsed to one row each.
const List<CloudTable> cloudTables = [
  ...CloudSync.coreTables,
  CloudTable('terms'),
  CloudTable('classes'),
  CloudTable('subjects'),
  CloudTable('teachers'),
  CloudTable('students'),
  CloudTable('combinations'),
  CloudTable('combination_subjects'),
  CloudTable('student_subjects'),
  CloudTable('assessment_components'),
  CloudTable('marks'),
  CloudTable('project_work'),
  CloudTable('attendance', appendOnly: true),
  CloudTable('fee_items'),
  CloudTable('fee_payments', appendOnly: true),
  CloudTable('grade_scales'),
  CloudTable('grade_bands'),
  CloudTable('periods'),
  CloudTable('timetable'),
  CloudTable('policy'),
];
