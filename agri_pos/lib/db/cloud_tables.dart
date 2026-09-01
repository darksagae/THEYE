import 'package:theye_pos/cloud.dart';

/// Which of this product's tables are mirrored to the company's cloud copy.
///
/// **An explicit list, never an enumeration.** `sqlite_master` would hand over
/// the staff table on the first sync, and there is no way to be sure a future
/// table is safe except for a person to have decided it is.
///
/// product_changes is the catalogue's own audit trail and only ever grows.
const List<CloudTable> cloudTables = [
  // This till predates PosCoreSchema and has no `drawer_reconciliations`, so
  // the core set is spelled out rather than spread. Adding the table here
  // before the product has it would fail every push, not just that one table.
  CloudTable('shifts'),
  CloudTable('expenses', appendOnly: true),
  CloudTable('audit_log', appendOnly: true),
  CloudTable('accounts'),
  CloudTable('journal_entries', appendOnly: true),
  CloudTable('journal_lines', appendOnly: true),
  CloudTable('products'),
  CloudTable('commodity_catalog'),
  CloudTable('product_changes', appendOnly: true),
  CloudTable('sales', appendOnly: true),
  CloudTable('sale_items', appendOnly: true),
  CloudTable('loans'),
  CloudTable('loan_payments', appendOnly: true),
  CloudTable('stock_moves', appendOnly: true),
];
