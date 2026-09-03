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
/// member_holds is not append-only: lifted_on is set when a hold is lifted.
const List<CloudTable> cloudTables = [
  ...CloudSync.coreTables,
  CloudTable('plans'),
  CloudTable('members'),
  CloudTable('subscriptions', appendOnly: true),
  CloudTable('payments', appendOnly: true),
  CloudTable('check_ins', appendOnly: true),
  CloudTable('member_holds'),
];
