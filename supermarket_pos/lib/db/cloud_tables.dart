import 'package:theye_pos/cloud.dart';

/// Which of this product's tables are mirrored to the company's cloud copy.
///
/// **An explicit list, never an enumeration.** `sqlite_master` would hand over
/// the staff table on the first sync, and there is no way to be sure a future
/// table is safe except for a person to have decided it is.
///
/// Byte-identical to agri's list minus the commodity catalogue, which is the
/// one table the two products do not share.
const List<CloudTable> cloudTables = [
  // Same as agri: this till predates PosCoreSchema and has no
  // `drawer_reconciliations`.
  CloudTable('shifts'),
  CloudTable('expenses', appendOnly: true),
  CloudTable('audit_log', appendOnly: true),
  CloudTable('accounts'),
  CloudTable('journal_entries', appendOnly: true),
  CloudTable('journal_lines', appendOnly: true),
  CloudTable('products'),
  CloudTable('sales', appendOnly: true),
  CloudTable('sale_items', appendOnly: true),
  CloudTable('loans'),
  CloudTable('loan_payments', appendOnly: true),
  CloudTable('stock_moves', appendOnly: true),
];
