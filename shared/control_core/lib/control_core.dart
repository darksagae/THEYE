/// What every THEYE control app shares.
///
/// The same arrangement `theye_pos` gives the tills and `web_core` gives the
/// webs: twelve apps, one copy of the code they all need. Before this, three
/// of a control app's five files were byte-identical across every product that
/// had one, which is three chances for eleven of them to drift behind the
/// twelfth without anybody noticing.
///
/// What a product still owns is its home screen — the tabs, the figures and
/// the record lists that make it a pharmacy's control centre rather than a
/// school's — and its name.
library control_core;

export 'src/app_branding.dart';
export 'src/cloud_api.dart';
export 'src/control_app.dart';
export 'src/control_home.dart';
export 'src/features_screen.dart';
export 'src/login_screen.dart';
