import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:theye_ui/theye_ui.dart';

import 'pos_config.dart';
import 'guest_session.dart';
import 'session.dart';
import 'shortcut_bar.dart';
import 'shortcuts.dart';

/// One destination in the sidebar.
typedef PosTab = ({String label, IconData icon, Widget screen, bool managerOnly});

/// A headed run of destinations — "Academic", "Finance", "Operations".
///
/// A till with six screens is a list. A school with a dozen is a filing
/// problem: Fee Desk, Books and the ledger belong together and Curriculum
/// does not, and a flat list says none of that. An empty [title] draws no
/// heading, which is what the one or two screens above the first section
/// want.
typedef PosTabGroup = ({String title, List<PosTab> tabs});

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
    this.tabs = const [],
    this.groups = const [],
    required this.subtitle,
    this.onLogout,
    this.database,
    this.sectionKeys,
  }) : assert(
         tabs.length + groups.length > 0,
         'A shell with no destinations has nothing to show',
       );

  /// Destinations, in sidebar order. Entries marked `managerOnly` are hidden
  /// from staff — filtered here rather than at each call site, so a product
  /// cannot forget.
  ///
  /// Products that want section headings pass [groups] instead. Both are
  /// accepted so the products that are genuinely a flat list of six stay a
  /// flat list of six.
  final List<PosTab> tabs;

  /// Destinations arranged under headings. Rendered after [tabs].
  ///
  /// A group whose every entry is `managerOnly` disappears **heading and all**
  /// when a staff member signs in, rather than leaving a title with nothing
  /// under it.
  final List<PosTabGroup> groups;

  /// Sits under the company name, e.g. 'School Management'.
  final String subtitle;

  /// What the product does after a successful sign-out — in practice, showing
  /// its login screen again.
  ///
  /// Closing the shift is not this callback's job and never was: see
  /// [database].
  final VoidCallback? onLogout;

  /// The product's database, so signing out can close the shift.
  ///
  /// Every product that shows a Log out item should pass this. Without it the
  /// shell can only clear the session, which leaves the shift row open for
  /// ever and quietly corrupts the drawer reconciliation and every
  /// per-operator figure. It is optional only so that adding it did not break
  /// the call sites in one commit; a shell with [onLogout] and no [database]
  /// is a bug worth fixing at the call site rather than here.
  final Future<Database> Function()? database;

  /// A product's own key for a section, by tab label.
  ///
  /// Sections are otherwise given F2 upwards in sidebar order, which is enough
  /// for a product whose sections have no established meaning. The tills are
  /// the exception: they follow Tally, where F8 is Sales and F9 is Purchase,
  /// and a positional key there would fight muscle memory a Ugandan
  /// bookkeeper already has. Naming one does not disturb the others -- they
  /// keep counting up, skipping whatever has been claimed.
  ///
  /// F1 is never offered: Help has to mean Help on every screen of every
  /// product, and it is the key an operator reaches for when they are lost.
  final Map<String, SingleActivator>? sectionKeys;

  @override
  State<PosShell> createState() => _PosShellState();
}

/// One line in the sidebar: a heading, or a destination.
///
/// Flattening groups to this here is what keeps [_Sidebar] a plain list and
/// the selected index a plain int, whether or not a product uses headings.
typedef _Entry = ({String? heading, PosTab? tab, int index});

/// Lets a screen inside [PosShell] switch to one of the shell's own other
/// tabs, by the label it was registered under.
///
/// A dashboard's stat card is the obvious place to open "Pupils" or "Fee
/// Desk" straight from a number, but the currently-selected tab is private
/// state on [_PosShellState], and deliberately not exposed as a plain
/// callback a product wires up by hand -- that is how eleven products ended
/// up with a `PosTab`-shaped parameter (`onOpenTab`, in one case) that was
/// declared, never connected to anything, and clicked for months without
/// anyone noticing it did nothing. This is the one door out: request a tab
/// **by name**, through the shell's own [_PosShellState._goTo], so the
/// sidebar highlight, the Esc trail and the key bar all agree with wherever
/// a card sends you.
///
/// `PosShellNav.of(context)?.open('Pupils')` does nothing, safely, for a
/// label the shell has no tab for -- including a manager-only tab hidden
/// from whoever is signed in now -- and for a screen not inside a [PosShell]
/// at all, which is what lets a widget test mount a screen on its own
/// without wiring one up.
class PosShellNav extends InheritedWidget {
  const PosShellNav({super.key, required this.open, required super.child});

  final void Function(String label) open;

  static PosShellNav? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PosShellNav>();

  @override
  bool updateShouldNotify(PosShellNav oldWidget) => open != oldWidget.open;
}

class _PosShellState extends State<PosShell> {
  int _index = 0;

  /// Where the operator came from, so Esc can step back rather than guess.
  /// A trail rather than a single previous index: somebody who walks Front
  /// Desk -> Members -> Books expects two presses to take them home.
  final List<int> _trail = [];

  /// The bar can be folded away on a narrow screen. Remembered per run only:
  /// a key that hides a panel is not a setting worth persisting.
  bool _barVisible = true;

  final _shellFocus = FocusNode(debugLabel: 'PosShell keys');

  @override
  void initState() {
    super.initState();
    ShortcutBus.instance.addListener(_onScreenKeysChanged);
  }

  @override
  void dispose() {
    ShortcutBus.instance.removeListener(_onScreenKeysChanged);
    _shellFocus.dispose();
    super.dispose();
  }

  /// The visible screen publishes its own keys on every rebuild; the shell
  /// redraws only when the *shape* of that list changes, so the bar does not
  /// flicker on every keystroke in a search box.
  void _onScreenKeysChanged() {
    if (mounted) setState(() {});
  }

  /// F2 upwards in sidebar order, skipping anything a product has claimed.
  ///
  /// F1 is Help on every screen and is never handed to a section. Beyond F12
  /// a section simply has no function key -- Ctrl+<digit> and Go To still
  /// reach it, and inventing Shift+F-something nobody prints would be worse
  /// than admitting there is no key.
  List<PosSection> _sectionsOf(List<PosTab> tabs) {
    final claimed = <SingleActivator>{...?widget.sectionKeys?.values};
    final free = <SingleActivator>[
      for (final k in _functionKeys)
        if (!claimed.contains(SingleActivator(k))) SingleActivator(k),
    ];

    var next = 0;
    return [
      for (final tab in tabs)
        PosSection(
          title: tab.label,
          icon: tab.icon,
          screen: tab.screen,
          activator: widget.sectionKeys?[tab.label] ??
              (next < free.length
                  ? free[next++]
                  // Out of function keys. Ctrl+<digit> and Go To still work.
                  : const SingleActivator(LogicalKeyboardKey.f24)),
        ),
    ];
  }

  static const List<LogicalKeyboardKey> _functionKeys = [
    LogicalKeyboardKey.f2,
    LogicalKeyboardKey.f3,
    LogicalKeyboardKey.f4,
    LogicalKeyboardKey.f5,
    LogicalKeyboardKey.f6,
    LogicalKeyboardKey.f7,
    LogicalKeyboardKey.f8,
    LogicalKeyboardKey.f9,
    LogicalKeyboardKey.f10,
    LogicalKeyboardKey.f11,
    LogicalKeyboardKey.f12,
  ];

  static const List<LogicalKeyboardKey> _digitKeys = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
    LogicalKeyboardKey.digit9,
  ];

  void _goTo(int index, int count) {
    if (index == _index || index < 0 || index >= count) return;
    setState(() {
      _trail.add(_index);
      _index = index;
    });
    _shellFocus.requestFocus();
  }

  /// [PosShellNav]'s door out: the same [_goTo] a function key or the sidebar
  /// uses, reached by the tab's own [PosTab.label] instead of its position.
  ///
  /// Looked up against [_visible] rather than the unfiltered tab list, so a
  /// card cannot open a manager-only section for someone signed in as staff —
  /// the label simply is not there, and this does nothing, same as pressing a
  /// function key the role has no section behind.
  void _openLabel(String label) {
    final tabs = _visible.tabs;
    _goTo(tabs.indexWhere((t) => t.label == label), tabs.length);
  }

  void _back() {
    if (_trail.isEmpty) {
      if (_index != 0) setState(() => _index = 0);
      return;
    }
    setState(() => _index = _trail.removeLast());
  }

  List<PosAction> _globalActions(List<PosSection> sections) => [
        PosAction(
          activator: kGoToKey,
          label: 'Go To section',
          onInvoke: () => showGoToPalette(
            context,
            sections: sections,
            onSelect: (s) => _goTo(
              sections.indexWhere((x) => x.title == s.title),
              sections.length,
            ),
          ),
        ),
        PosAction(
          activator: kHelpKey,
          label: 'Keyboard map',
          onInvoke: () => showShortcutHelp(
            context,
            sections: sections,
            screenActions: ShortcutBus.instance.actions,
            globalActions: _globalActions(sections),
          ),
        ),
        PosAction(
          activator: kBackKey,
          label: 'Back',
          onInvoke: (_trail.isNotEmpty || _index != 0) ? _back : null,
        ),
        PosAction(
          activator: kToggleBarKey,
          label: _barVisible ? 'Hide this bar' : 'Show key bar',
          onInvoke: () => setState(() => _barVisible = !_barVisible),
        ),
        if (widget.onLogout != null)
          PosAction(activator: kQuitKey, label: 'Log out', onInvoke: _signOut),
      ];

  /// Section keys + Ctrl+digit + global keys + whatever the visible screen
  /// published.
  ///
  /// The screen's own keys go in before the global ones, so a screen can never
  /// quietly shadow Esc or F1 -- the two keys an operator has to be able to
  /// trust on every screen of every product.
  Map<ShortcutActivator, VoidCallback> _bindings(List<PosSection> sections) {
    return {
      for (var i = 0; i < sections.length; i++)
        sections[i].activator: () => _goTo(i, sections.length),
      for (var i = 0; i < sections.length && i < 9; i++)
        SingleActivator(_digitKeys[i], control: true): () =>
            _goTo(i, sections.length),
      for (final a in ShortcutBus.instance.actions)
        if (a.onInvoke != null)
          a.activator: () => ShortcutBus.instance.invoke(a.activator),
      for (final a in _globalActions(sections))
        if (a.onInvoke != null) a.activator: a.onInvoke!,
    };
  }

  /// Close the shift and record the sign-out, then hand back to the product.
  ///
  /// Lives here rather than in each product's `onLogout` because seven
  /// products each wrote that callback and all seven forgot the shift, which
  /// is exactly the kind of thing one definition is for.
  Future<void> _signOut() async {
    // A visitor's records go with them. `GuestSession.end()` deletes the
    // scratch database and its journal, so the machine's owner does not find
    // somebody else's takings in temp tomorrow.
    //
    // It runs before the shift is closed, because a guest has no shift in this
    // machine's table to close — `staffId` is -1 — and asking the database to
    // close one would write to the scratch file we are about to delete.
    if (GuestSession.isActive) {
      await GuestSession.end();
      Session.instance.clear();
      widget.onLogout?.call();
      return;
    }

    final database = widget.database;
    if (database != null) {
      await Session.instance.signOut(await database());
    } else {
      // No database was passed, so the shift cannot be closed. Still clear the
      // session: leaving the operator signed in would be worse than an
      // unclosed shift.
      Session.instance.clear();
    }
    widget.onLogout?.call();
  }

  ({List<PosTab> tabs, List<_Entry> entries}) get _visible {
    final manager = Session.instance.isManager;
    bool shown(PosTab t) => manager || !t.managerOnly;

    final tabs = <PosTab>[];
    final entries = <_Entry>[];

    void add(PosTab tab) {
      entries.add((heading: null, tab: tab, index: tabs.length));
      tabs.add(tab);
    }

    for (final tab in widget.tabs.where(shown)) {
      add(tab);
    }
    for (final group in widget.groups) {
      final mine = group.tabs.where(shown).toList();
      // A heading over nothing is worse than no heading.
      if (mine.isEmpty) continue;
      if (group.title.isNotEmpty) {
        entries.add((heading: group.title, tab: null, index: -1));
      }
      mine.forEach(add);
    }
    return (tabs: tabs, entries: entries);
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final tabs = visible.tabs;
    // A role change (or a shorter tab list than last build) must not leave the
    // index pointing past the end.
    final index = _index.clamp(0, tabs.isEmpty ? 0 : tabs.length - 1);

    final sections = _sectionsOf(tabs);

    return Scaffold(
      backgroundColor: GlassLiquidTheme.currentBackground,
      // The keyboard layer wraps the whole shell, so a key works wherever the
      // caret happens to be -- including with focus inside the screen on show,
      // which is where it usually is.
      body: CallbackShortcuts(
        bindings: _bindings(sections),
        child: Focus(
        autofocus: true,
        focusNode: _shellFocus,
        child: Container(
        decoration: BoxDecoration(gradient: GlassLiquidTheme.glassGradient),
        child: SafeArea(
          child: Row(
            children: [
              _Sidebar(
                entries: visible.entries,
                selectedIndex: index,
                subtitle: widget.subtitle,
                onSelected: (i) => _goTo(i, tabs.length),
                onLogout: widget.onLogout == null ? null : _signOut,
                sections: sections,
              ),
              Expanded(
                child: Column(
                  children: [
                    // Says out loud whose records are on screen.
                    //
                    // For the visitor, so they do not think they are looking
                    // at the host's takings. For the owner walking past, so
                    // they know somebody else is signed in at their counter.
                    // Neither can tell from the data alone — that is the
                    // point of the scratch database.
                    if (GuestSession.isActive) const _GuestBanner(),
                    Expanded(
                      child: tabs.isEmpty
                          ? const SizedBox.shrink()
                          : PosShellNav(
                              open: _openLabel,
                              child: tabs[index].screen,
                            ),
                    ),
                  ],
                ),
              ),
              // Rule five of the Tally model: every key that is live right now
              // is printed down the right edge. Nothing is hidden in a menu,
              // so the shortcuts are learnt by using the product rather than
              // by reading a manual -- which is the part that makes them
              // stick.
              if (_barVisible)
                ShortcutButtonBar(
                  screenActions: ShortcutBus.instance.actions,
                  globalActions: _barGlobalActions(sections, index),
                ),
            ],
          ),
        ),
      ),
      ),
      ),
    );
  }

  /// What the bar prints under "Anywhere".
  ///
  /// A manager reads the section keys off the sidebar, so for them the bar
  /// carries only the global keys. Staff see a shorter sidebar, so for them
  /// the bar is the only place some section keys are ever named -- without
  /// this they would be reachable and undiscoverable. The section they are
  /// already on is listed greyed rather than dropped, so the bar does not
  /// reshuffle as they move around.
  List<PosAction> _barGlobalActions(List<PosSection> sections, int index) {
    if (Session.instance.isManager) return _globalActions(sections);
    return [
      for (var i = 0; i < sections.length; i++)
        PosAction(
          activator: sections[i].activator,
          label: sections[i].title,
          onInvoke: i == index ? null : () => _goTo(i, sections.length),
        ),
      ..._globalActions(sections),
    ];
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.entries,
    required this.selectedIndex,
    required this.subtitle,
    required this.onSelected,
    required this.sections,
    this.onLogout,
  });

  final List<_Entry> entries;
  final int selectedIndex;
  final String subtitle;
  final ValueChanged<int> onSelected;
  final VoidCallback? onLogout;

  /// Parallel to the visible tabs, so each row can print its own key.
  ///
  /// Printed on the row rather than only in the bar because this is where the
  /// operator is already looking when they pick a section with the mouse --
  /// seeing `F3` beside Members the first ten times is how they stop reaching
  /// for the mouse on the eleventh.
  final List<PosSection> sections;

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
              color: GlassLiquidTheme.surfacePanel,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: GlassLiquidTheme.borderStandard,
              ),
              boxShadow: [
                BoxShadow(
                  color: GlassLiquidTheme.scrim,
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
                      for (final entry in entries)
                        if (entry.heading case final heading?)
                          _SectionHeading(title: heading)
                        else
                          _NavItem(
                            label: entry.tab!.label,
                            icon: entry.tab!.icon,
                            selected: entry.index == selectedIndex,
                            keyLabel: entry.index < sections.length
                                ? sections[entry.index].keyLabel
                                : null,
                            onTap: () => onSelected(entry.index),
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

/// "ACADEMIC", "FINANCE", "OPERATIONS" — small, quiet, and never tappable.
///
/// A heading that looked clickable would be the first thing anybody clicked,
/// and it goes nowhere.
class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
      child: Text(
        title.toUpperCase(),
        style: GoogleFonts.poppins(
          fontSize: 10,
          letterSpacing: 1.2,
          fontWeight: FontWeight.w600,
          color: GlassLiquidTheme.textTertiary,
        ),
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
    this.keyLabel,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  /// 'F3', 'Ctrl+Q'. Null on Log out and on any row past F12.
  final String? keyLabel;

  @override
  Widget build(BuildContext context) {
    // Tighter than it was, by six pixels a row. Three section headings cost
    // about a hundred pixels, and a sidebar where Settings and Audit fall off
    // the bottom of a laptop screen has traded one problem for a worse one.
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: selected
                  ? GlassLiquidTheme.surfaceSelected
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
                if (keyLabel != null) KeyCap(keyLabel!, dim: !selected),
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
          top: BorderSide(color: GlassLiquidTheme.borderFaint),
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


/// The strip across the top of a borrowed counter.
class _GuestBanner extends StatelessWidget {
  const _GuestBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: GlassLiquidTheme.spacingMedium,
        vertical: GlassLiquidTheme.spacingSmall,
      ),
      color: GlassLiquidTheme.warning.withValues(alpha: 0.16),
      child: Row(
        children: [
          Icon(Icons.person_pin_circle_outlined,
              size: 18, color: GlassLiquidTheme.warning),
          const SizedBox(width: GlassLiquidTheme.spacingSmall),
          Expanded(
            child: Text(
              'Visitor: ${GuestSession.username ?? ''} — these are your own '
              'records, fetched to this computer. Signing out deletes them '
              "from here. This computer's own records are untouched.",
              style: GoogleFonts.poppins(
                fontSize: 12,
                color: GlassLiquidTheme.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
