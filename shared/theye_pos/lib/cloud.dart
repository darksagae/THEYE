/// The cloud mirror, on its own.
///
/// The full barrel exports `PosConfig`, `Session`, `Ledger` and `PosProfile`,
/// and the four products that shipped before this package — agri, pharma,
/// supermarket and produce — each define their own classes by those names. A
/// till importing `package:theye_pos/theye_pos.dart` would collide on every
/// one of them.
///
/// So this is the narrow door, the same shape as `package:theye_ui/theme.dart`:
/// the online replica without the rest of the skeleton. A product keeps its own
/// config and its own books, and still mirrors to the cloud through the one
/// implementation that has the composite-key fix, the schema migration and the
/// credential guard.
library;

export 'src/cloud_commands.dart';
export 'src/cloud_mirror.dart';
export 'src/cloud_sync.dart';
