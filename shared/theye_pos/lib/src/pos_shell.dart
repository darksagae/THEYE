import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:theye_ui/theye_ui.dart';

import 'pos_config.dart';
import 'session.dart';

/// One destination in the sidebar.
typedef PosTab = ({String label, IconData icon, Widget screen, bool managerOnly});

/// The frame every THEYE till sits in: a 280px frosted sidebar on the left,
/// the selected screen filling the rest.
///
/// The five original products each hand-rolled this as private methods on their
/// own `home_screen.dart` — `_buildSidebar`, `_buildLogo`, `_navItem`,
/// `_buildUserInfo` — with the glass values written out longhand each time.
/// Same layout, same measurements (280 wide, radius 20, blur 16, white@8% fill,
/// white@25% border), defined once.
///
/// Adding a screen to a product stays what it was: one file, one entry in the
/// list handed to [tabs].
class PosShell extends StatefulWidget {
  const PosShell({
    super.key,
    required this.tabs,
    required this.subtitle,
    this.onLogout,
  });

  /// Destinations, in sidebar order. Entries marked `managerOnly` are hidden
  /// from staff — filtered here rather than at each call site, so a product
  /// cannot forget.
  final List<PosTab> tabs;

  /// Sits under the company name, e.g. 'School Management'.
  final String subtitle;

  final VoidCallback? onLogout;

  @override
  State<PosShell> createState() => _PosShellState();
}

class _PosShellState extends State<PosShell> {
  int _index = 0;

  List<PosTab> get _visible {
    final manager = Session.instance.isManager;
    return widget.tabs.where((t) => manager || !t.managerOnly).toList();
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _visible;
    // A role change (or a shorter tab list than last build) must not leave the
    // index pointing past the end.
    final index = _index.clamp(0, tabs.isEmpty ? 0 : tabs.length - 1);

    return Scaffold(
      backgroundColor: GlassLiquidTheme.currentBackground,
      body: Container(
        decoration: BoxDecoration(gradient: GlassLiquidTheme.glassGradient),
        child: SafeArea(
          child: Row(
            children: [
              _Sidebar(
                tabs: tabs,
                selectedIndex: index,
                subtitle: widget.subtitle,
                onSelected: (i) => setState(() => _index = i),
                onLogout: widget.onLogout,
              ),
              Expanded(
                child: tabs.isEmpty
                    ? const SizedBox.shrink()
                    : tabs[index].screen,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.tabs,
    required this.selectedIndex,
    required this.subtitle,
    required this.onSelected,
    this.onLogout,
  });

  final List<PosTab> tabs;
  final int selectedIndex;
  final String subtitle;
  final ValueChanged<int> onSelected;
  final VoidCallback? onLogout;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 280,
      padding: const EdgeInsets.all(20),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.25),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 20,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              children: [
                _Brand(subtitle: subtitle),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      for (var i = 0; i < tabs.length; i++)
                        _NavItem(
                          label: tabs[i].label,
                          icon: tabs[i].icon,
                          selected: i == selectedIndex,
                          onTap: () => onSelected(i),
                        ),
                    ],
                  ),
                ),
                if (onLogout != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: _NavItem(
                      label: 'Log out',
                      icon: FontAwesomeIcons.rightFromBracket,
                      selected: false,
                      onTap: onLogout!,
                    ),
                  ),
                _UserInfo(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand({required this.subtitle});

  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final profile = PosConfig.instance.profile;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
      child: Row(
        children: [
          ValueListenableBuilder<int>(
            valueListenable: PosConfig.instance.logoRevision,
            builder: (context, revision, _) => CompanyLogo(
              // The key forces the FutureBuilder inside to re-read the bytes;
              // without it the old image stays cached on screen.
              key: ValueKey(revision),
              loadBytes: PosConfig.instance.logoBytes,
              initials: profile.initials,
              fallbackIcon: Icons.storefront_rounded,
              width: 40,
              height: 40,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  profile.companyName.isEmpty ? 'THEYE' : profile.companyName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: GlassLiquidTheme.textPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: selected
                  ? Colors.white.withValues(alpha: 0.14)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                FaIcon(
                  icon,
                  size: 15,
                  color: selected
                      ? GlassLiquidTheme.textPrimary
                      : GlassLiquidTheme.textTertiary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected
                          ? GlassLiquidTheme.textPrimary
                          : GlassLiquidTheme.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _UserInfo extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final session = Session.instance;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: GlassLiquidTheme.accentBlue.withValues(alpha: 0.2),
            child: Text(
              session.username.isEmpty
                  ? '?'
                  : session.username[0].toUpperCase(),
              style: GoogleFonts.poppins(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: GlassLiquidTheme.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  session.username,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    color: GlassLiquidTheme.textPrimary,
                  ),
                ),
                Text(
                  session.role,
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
