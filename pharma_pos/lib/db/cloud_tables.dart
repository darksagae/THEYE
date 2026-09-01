import 'package:theye_pos/cloud.dart';

/// Which of this product's tables are mirrored to the company's cloud copy.
///
/// **An explicit list, never an enumeration.** `sqlite_master` would hand over
/// the staff table on the first sync, and there is no way to be sure a future
/// table is safe except for a person to have decided it is.
///
/// loans and purchase_orders carry a status that changes, so neither resumes.
const List<CloudTable> cloudTables = [
  // The full core set: this product has all eight of PosCoreSchema's tables,
  // being the one the shared skeleton was extracted from.
  ...CloudSync.coreTables,
  CloudTable('products'),
  CloudTable('sales', appendOnly: true),
  CloudTable('sale_items', appendOnly: true),
  CloudTable('sale_payments', appendOnly: true),
  CloudTable('loans'),
  CloudTable('loan_payments', appendOnly: true),
  CloudTable('stock_moves', appendOnly: true),
  CloudTable('returns', appendOnly: true),
  CloudTable('return_items', appendOnly: true),
  CloudTable('purchase_orders'),
  CloudTable('purchase_order_items'),
];
