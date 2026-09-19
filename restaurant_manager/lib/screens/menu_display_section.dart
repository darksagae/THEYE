import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/restaurant_manager_database.dart';

/// How big a dish's picture shows on the Order Terminal's picture grid.
///
/// Lives in Settings, above Appearance, via [PosSettingsScreen]'s
/// `extraSections` seam -- the same one School uses for its own
/// primary/secondary question, so this product does not need a Settings
/// screen of its own sitting next to the shared one and answering half the
/// same questions.
///
/// Most houses run one department and a menu of a few dozen dishes at most,
/// so there is little cost to showing them large -- a seller recognises a
/// dish by its picture before they would finish reading its name. A house
/// running a long, mixed menu can pick Compact to fit more of it on screen
/// at once.
class MenuDisplaySection extends StatefulWidget {
  const MenuDisplaySection({super.key});

  @override
  State<MenuDisplaySection> createState() => _MenuDisplaySectionState();
}

class _MenuDisplaySectionState extends State<MenuDisplaySection> {
  final _db = RestaurantDatabase.instance;
  String? _size;

  @override
  void initState() {
    super.initState();
    _db.menuTileSize().then((s) {
      if (mounted) setState(() => _size = s);
    });
  }

  @override
  Widget build(BuildContext context) {
    final current = _size;
    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Menu display',
            style: GoogleFonts.poppins(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: GlassLiquidTheme.textPrimary,
            ),
          ),
          const SizedBox(height: GlassLiquidTheme.spacingSmall),
          Text(
            'How big a dish’s picture shows on the Order Terminal. '
            'Larger tiles are easier to pick out at a glance; Compact fits '
            'more of a long menu on screen at once.',
            style: GoogleFonts.poppins(
              fontSize: 12,
              color: GlassLiquidTheme.textTertiary,
            ),
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          if (current == null)
            const SizedBox(
              height: 20,
              width: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            GlassSegmented<String>(
              selected: current,
              options: const [
                ('compact', 'Compact', Icons.grid_view_rounded),
                ('comfortable', 'Comfortable', Icons.grid_on_rounded),
                ('large', 'Large', Icons.crop_square_rounded),
              ],
              onChanged: (v) async {
                setState(() => _size = v);
                await _db.setMenuTileSize(v);
              },
            ),
        ],
      ),
    );
  }
}
