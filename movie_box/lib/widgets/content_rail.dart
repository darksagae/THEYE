import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:theye_ui/theye_ui.dart';

/// A horizontally scrolling row of cards, with its section heading.
///
/// The rail itself does no focus management. Each card owns its own
/// [FocusRing], which scrolls itself into view when focused — so arrowing right
/// along the rail pulls the strip along behind it. Wrapping the row in a
/// [FocusTraversalGroup] keeps left/right inside this rail and stops a press
/// from jumping diagonally into the rail above or below, which is the usual way
/// ten-foot navigation starts feeling random.
class ContentRail extends StatelessWidget {
  const ContentRail({
    super.key,
    required this.heading,
    required this.children,
    this.height = 265,
    this.trailing,
  });

  final String heading;
  final List<Widget> children;
  final double height;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: GlassLiquidTheme.spacingLarge),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(
              left: GlassLiquidTheme.spacingXLarge,
              bottom: GlassLiquidTheme.spacingSmall,
            ),
            child: Row(
              children: [
                Text(
                  heading,
                  style: GoogleFonts.poppins(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: GlassLiquidTheme.textPrimary,
                  ),
                ),
                if (trailing != null) ...[const Spacer(), trailing!],
              ],
            ),
          ),
          SizedBox(
            height: height,
            child: FocusTraversalGroup(
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: GlassLiquidTheme.spacingXLarge,
                ),
                children: children,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
