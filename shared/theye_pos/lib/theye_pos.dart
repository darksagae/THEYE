/// The shared skeleton every THEYE point-of-sale product is built on: the
/// company profile, storage layout, sign-in, the sidebar shell, the audit trail
/// and the double-entry books.
///
/// The five products that shipped before this package each carry their own copy
/// of all of it. They are deliberately not migrated — a refactor is not worth
/// the risk to a till that is already trading. New products build on this.
///
/// Wire it up once, at startup:
///
/// ```dart
/// TheyeStorage.configure('SchoolManager');
/// Ledger.configure(
///   database: () => SchoolDatabase.instance.db,
///   vatRate: () => PosConfig.instance.profile.vatRate,
/// );
/// ```
library;

// The cloud mirror, also available on its own as `package:theye_pos/cloud.dart`
// for the four older tills that keep their own PosConfig and Ledger.
export 'cloud.dart';
export 'src/features.dart';
export 'src/guest_session.dart';
export 'src/guest_sign_in.dart';
export 'src/guest_sheet.dart';
export 'src/ledger.dart';
export 'src/login_screen.dart';
export 'src/photo_store.dart';
export 'src/picture_tile.dart';
export 'src/pos_common_screens.dart';
export 'src/pos_config.dart';
export 'src/pos_settings_screen.dart';
export 'src/pos_core_schema.dart';
export 'src/pos_shell.dart';
export 'src/sale_tile.dart';
export 'src/shortcut_bar.dart';
export 'src/shortcuts.dart';
export 'src/session.dart';
export 'src/setup_wizard.dart';
export 'src/support.dart';
export 'src/theye_storage.dart';
export 'src/trade_profile.dart';
