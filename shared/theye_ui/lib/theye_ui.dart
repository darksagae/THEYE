/// The THEYE design system: the glass/liquid theme and the widgets every
/// product's shell is built from.
///
/// This package is the single source of truth for **new** products. The five
/// products that shipped before it (car_sales_system, agri_pos, pharma_pos,
/// supermarket_pos, produce_system) still carry their own copies under
/// `lib/theme/` and `lib/widgets/`; they are deliberately left alone rather
/// than migrated, so a live till is never put at risk to serve a refactor.
///
/// Where those copies had drifted, this package takes the better side —
/// see `build/POS_SYSTEMS/TEMPLATE_REUSE.md` for which and why.
library;

// The theme half, also available on its own as `package:theye_ui/theme.dart`
// for products that keep their own widgets. Re-exported rather than duplicated.
export 'theme.dart';

export 'src/company_logo.dart';
export 'src/glass_container.dart';
export 'src/glass_ui.dart';
export 'src/logo_picker.dart';
export 'src/mark_grid.dart';
