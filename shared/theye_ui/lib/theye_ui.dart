/// The THEYE design system: the glass/liquid theme and the widgets every
/// product's shell is built from.
///
/// This package is now the single source of truth for every product. The five
/// that shipped before it (agri_pos, pharma_pos, supermarket_pos,
/// produce_system, car_sales_system) each carried their own copy under
/// `lib/theme/` and `lib/widgets/`; all five have been migrated and their
/// copies deleted.
///
/// Where those copies had drifted, this package takes the better side — see
/// `build/POS_SYSTEMS/TEMPLATE_REUSE.md` for which and why. Where a product
/// had drifted on purpose, the difference became a [GlassPalette] it hands to
/// `GlassLiquidTheme.configure`: car sales keeps its charcoal that way, and
/// agri and pharma keep their neutral primary action.
///
/// Two doors, one definition. Import this barrel for the theme *and* the
/// widgets; import `package:theye_ui/theme.dart` for the theme alone, which is
/// what a product with its own widget set needs — car sales' `GlassStatCard`
/// and this one are different widgets that happen to share a name, and
/// importing both would be ambiguous at every call site.
library;

// The theme half, also available on its own as `package:theye_ui/theme.dart`
// for products that keep their own widgets. Re-exported rather than duplicated.
export 'theme.dart';

export 'src/company_logo.dart';
export 'src/glass_container.dart';
export 'src/glass_ui.dart';
export 'src/logo_picker.dart';
export 'src/mark_grid.dart';
