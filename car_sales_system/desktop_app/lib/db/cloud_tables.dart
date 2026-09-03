import 'package:theye_pos/cloud.dart';

/// Which of this product's tables are mirrored to the company's cloud copy.
///
/// **An explicit list, never an enumeration.** `sqlite_master` would hand over
/// every table on the first sync, and there is no way to be sure a future one
/// is safe except for a person to have decided it is.
///
/// Four things are deliberately absent.
///
/// `ura_cif_database`, `vehicle_tax_rates`, `exchange_rate_cache` and
/// `tax_import_history` are the URA reference data — a tax table the same for
/// every dealership in the country, imported from a spreadsheet, tens of
/// thousands of rows. Syncing it would push the same public figures into every
/// client's private database and make each first sync enormous, to no end: the
/// web reads what a dealership *did*, and the rates are how the desktop
/// calculated it.
///
/// `demand_letters` and `payment_reminders` are here, because a manager away
/// from the office wants to know who has been chased. `invoices` and `payments`
/// carry a status that changes, so neither resumes.
const List<CloudTable> cloudTables = [
  CloudTable('vehicles'),
  CloudTable('customers'),
  CloudTable('invoices'),
  CloudTable('invoice_items'),
  CloudTable('payments', appendOnly: true),
  CloudTable('demand_letters', appendOnly: true),
  CloudTable('payment_reminders', appendOnly: true),
];
