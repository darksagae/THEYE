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

/// Guest mode travels through the narrow door too.
///
/// `showGuestSignIn` and `GuestSession` name nothing that collides with the
/// five products that keep their own `PosConfig`, `Session` and `Ledger` —
/// which is the whole reason this door exists. They could not take the full
/// barrel, and without these three lines they could not offer a visitor a way
/// in either.
export 'src/guest_session.dart';
export 'src/guest_sheet.dart';
export 'src/guest_sign_in.dart';

export 'src/cloud_commands.dart';
export 'src/cloud_mirror.dart';
export 'src/cloud_sync.dart';
