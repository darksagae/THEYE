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
/// channels and worker_sync are deliberately absent. channels holds the OAuth
/// account linkage and worker_sync is the handoff to the publishing worker;
/// neither belongs anywhere but on this machine.
const List<CloudTable> cloudTables = [
  ...CloudSync.coreTables,
  CloudTable('posts'),
  CloudTable('targets'),
  CloudTable('media', appendOnly: true),
  CloudTable('post_media'),
  CloudTable('target_media'),
  CloudTable('metrics', appendOnly: true),
];
