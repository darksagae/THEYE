import 'package:theye_pos/theye_pos.dart';

/// Which of this product's tables are mirrored to the company's cloud copy.
///
/// **An explicit list, never an enumeration.** `sqlite_master` would hand over
/// `staff` — username, password hash and plaintext — on the first sync, and
/// there is no way to be sure a future table is safe except for a person to
/// have decided it is.
///
/// Two tables are held back on purpose, and both are about credentials rather
/// than size:
///
///  * `broker_accounts` names the account the desk is attached to. It carries
///    no token — that is in the OS keychain — but an account id is still the
///    half of a credential an attacker does not have to guess, and it buys
///    the owner nothing to have it in the portal.
///  * `candles` is a cache of somebody else's public market data. Mirroring
///    it would cost bandwidth every sync to replicate numbers the broker will
///    hand back for free.
///
/// It lives here rather than in `main()` so that a test can read it: see
/// `test/cloud_tables_test.dart`, which opens the real schema and proves every
/// name resolves and none carries a credential.
///
/// `trades` is append-only: a closed trade never changes again. `orders` is
/// not, and must not be — the row is written when the order goes out and
/// updated when the broker answers, so a watermark would mirror every attempt
/// as permanently unsettled and never carry a single fill.
const List<CloudTable> cloudTables = [
  ...CloudSync.coreTables,
  CloudTable('instruments'),
  CloudTable('orders'),
  CloudTable('positions'),
  CloudTable('trades', appendOnly: true),
  CloudTable('account_snapshots', appendOnly: true),
  CloudTable('risk_limits'),
  // Which strategy runs, and how it stakes: the owner should be able to see
  // that a strategy was set to raise its stake after every loss.
  CloudTable('strategy_settings'),
];
