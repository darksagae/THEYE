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
/// component_scores grows as students times components, so it is the one to
/// watch if a push ever feels slow.
const List<CloudTable> cloudTables = [
  ...CloudSync.coreTables,
  CloudTable('faculties'),
  CloudTable('departments'),
  CloudTable('programmes'),
  CloudTable('courses'),
  CloudTable('semesters'),
  CloudTable('intakes'),
  CloudTable('students'),
  CloudTable('enrolments'),
  CloudTable('assessment_components'),
  CloudTable('component_scores'),
  CloudTable('fee_payments', appendOnly: true),
  CloudTable('grade_bands'),
  CloudTable('policy'),
];
