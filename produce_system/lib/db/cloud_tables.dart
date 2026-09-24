import 'package:theye_pos/cloud.dart';

/// Which of this product's tables are mirrored to the company's cloud copy.
///
/// **An explicit list, never an enumeration.** `sqlite_master` would hand over
/// the staff table on the first sync, and there is no way to be sure a future
/// table is safe except for a person to have decided it is.
///
/// `accounts` is absent and must stay absent: in this product it is the STAFF
/// table, holding username, password_hash and password_plain under a name that
/// collides with the chart of accounts. TableMirror refuses it outright on the
/// column names, but it should never get that far.
///
/// trucks is not append-only: a truck is registered after it is opened, which
/// changes its status and stamps registered_at.
const List<CloudTable> cloudTables = [
  // Almost none of the core set exists here. This product keeps no books and
  // no shifts — it weighs produce — and its `accounts` is the
  // staff table rather than a chart of accounts, which is why it is absent
  // rather than merely unlisted.
  CloudTable('audit_log', appendOnly: true),
  CloudTable('trucks'),
  CloudTable('bag_weights', appendOnly: true),
  // Neither is append-only: a sheet is registered after it is opened, and a
  // cell is corrected in place.
  CloudTable('poe_sheets'),
  CloudTable('poe_bags'),
  CloudTable('expenses', appendOnly: true),
  CloudTable('loan_entries', appendOnly: true),
];
