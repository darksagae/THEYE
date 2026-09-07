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
/// orders and order_items both move through a status machine, so a watermark
/// would freeze every ticket at the moment it was rung up.
const List<CloudTable> cloudTables = [
  ...CloudSync.coreTables,
  // Which parts of the house this business runs. The web and the control app
  // both need it to read a ticket's department as anything but a number.
  CloudTable('departments'),
  CloudTable('tables_'),
  CloudTable('menu_items'),
  // Riders are reference data the owner sets up, like tables and the menu.
  // Names and phone numbers, no credential -- see cloud_tables_test.
  CloudTable('delivery_agents'),
  // Rooms are reference data; reservations move through a status machine, so
  // like orders they carry no watermark or every stay would freeze at booking.
  CloudTable('rooms'),
  CloudTable('reservations'),
  CloudTable('orders'),
  CloudTable('order_items'),
  CloudTable('order_payments', appendOnly: true),
];
