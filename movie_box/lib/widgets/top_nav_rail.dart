import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/movie_box_config.dart';
import 'focus_ring.dart';

/// The app's primary navigation: a horizontal rail across the top.
///
/// This is where Movie Box parts company with the rest of THEYE. Every POS
/// product navigates from a 280px frosted sidebar, which is right for a till —
/// a wide screen, a mouse, and a dozen destinations to reach. A television has
/// a handful of sections, is read from across a room, and is driven by four
/// arrow keys, so the sidebar becomes a top rail and the vertical space goes
/// back to the artwork.
///
/// What *is* kept is the surface treatment: the same backdrop blur, the same
/// white@8% fill over the theme gradient, the same type. Sat next to pharma_pos
/// it reads as the same product family.
class TopNavRail extends StatelessWidget {
  const TopNavRail({
    super.key,
    required this.sections,
    required this.selectedIndex,
    required this.onSelected,
    this.onSearch,
    this.onDiscover,
    this.onMyList,
    this.onSettings,
  });

  final List<String> sections;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final VoidCallback? onSearch;
  final VoidCallback? onDiscover;
  final VoidCallback? onMyList;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      child: BackdropFilter(
        filter: GlassLiquidTheme.backdropBlur,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: GlassLiquidTheme.spacingXLarge,
            vertical: GlassLiquidTheme.spacingMedium,
          ),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            border: Border(
              bottom: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
            ),
          ),
          child: FocusTraversalGroup(
            child: Row(
              children: [
                _Brand(),
                const SizedBox(width: GlassLiquidTheme.spacingXLarge),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < sections.length; i++)
                          _NavItem(
                            label: sections[i],
                            selected: i == selectedIndex,
                            onPressed: () => onSelected(i),
                          ),
                      ],
                    ),
                  ),
                ),
                if (onSearch != null)
                  _IconItem(
                    icon: FontAwesomeIcons.magnifyingGlass,
                    label: 'Search',
                    onPressed: onSearch!,
                  ),
                if (onDiscover != null)
                  _IconItem(
                    icon: FontAwesomeIcons.compass,
                    label: 'Discover',
                    onPressed: onDiscover!,
                  ),
                if (onMyList != null)
                  _IconItem(
                    icon: FontAwesomeIcons.bookmark,
                    label: 'My list',
                    onPressed: onMyList!,
                  ),
                if (onSettings != null)
                  _IconItem(
                    icon: FontAwesomeIcons.gear,
                    label: 'Settings',
                    onPressed: onSettings!,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The operator's identity, top-left. Their logo when they have uploaded one,
/// their initials when they have not — never bundled artwork.
class _Brand extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final profile = MovieBoxConfig.instance.profile;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CompanyLogo(
          loadBytes: MovieBoxConfig.instance.logoBytes,
          initials: profile.initials,
          fallbackIcon: Icons.movie_rounded,
          width: 32,
          height: 32,
        ),
        const SizedBox(width: GlassLiquidTheme.spacingSmall),
        Text(
          profile.operatorName.isEmpty ? 'Movie Box' : profile.operatorName,
          style: GoogleFonts.poppins(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: GlassLiquidTheme.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: GlassLiquidTheme.spacingSmall),
      child: FocusRing(
        onPressed: onPressed,
        semanticLabel: label,
        borderRadius: 24,
        scaleOnFocus: 1.04,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
          decoration: BoxDecoration(
            // Selected and focused are different states and must look
            // different: on a TV you routinely browse a rail while the section
            // you are actually in stays put behind you.
            color: selected
                ? Colors.white.withValues(alpha: 0.16)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Text(
            label,
            style: GoogleFonts.poppins(
              fontSize: 15,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected
                  ? GlassLiquidTheme.textPrimary
                  : GlassLiquidTheme.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _IconItem extends StatelessWidget {
  const _IconItem({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: GlassLiquidTheme.spacingSmall),
      child: FocusRing(
        onPressed: onPressed,
        semanticLabel: label,
        borderRadius: 22,
        scaleOnFocus: 1.08,
        child: Container(
          width: 42,
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(22),
          ),
          child: FaIcon(icon, size: 16, color: GlassLiquidTheme.textSecondary),
        ),
      ),
    );
  }
}
