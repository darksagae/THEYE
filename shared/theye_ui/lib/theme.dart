/// The glass/liquid theme, without the widget library.
///
/// The full `theye_ui.dart` barrel exports the theme *and* the widgets. That is
/// right for a product built on this package from the start, and wrong for the
/// five older products, which each carry their own `GlassButton`, `GlassCard`
/// and `GlassInputField`: importing the barrel there makes every one of those
/// names ambiguous and the product stops compiling.
///
/// So this is the same code behind a narrower door. A product can take the
/// theme — and with it light, dark and system — while keeping its own widgets,
/// either as a step on the way to adopting the whole package or, in car sales'
/// case, permanently: its dashboard cards have no shared equivalent and its
/// `GlassStatCard` has a different constructor from the shared one.
///
/// One definition either way. Nothing here is a copy.
library;

export 'src/glass_liquid_theme.dart';
export 'src/glass_palette.dart';
export 'src/theme_provider.dart';
