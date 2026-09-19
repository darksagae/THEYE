import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theye_pos/cloud.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import 'audit_screen.dart';
import 'books_screen.dart';
import 'expenses_screen.dart';
import 'inventory_screen.dart';
import 'loans_screen.dart';
import 'login_screen.dart';
import 'manager_stats_screen.dart';
import 'pos_terminal_screen.dart';
import 'sales_ledger_screen.dart';
import 'settings_screen.dart';
import 'package:theye_ui/theme.dart';
// The shared keyboard layer. `show`, because this till keeps its own
// Session and PosConfig and a bare import would make those ambiguous.
import 'package:theye_pos/theye_pos.dart'
    show KeyCap, PosAction, PosSection, ShortcutBus, ShortcutButtonBar, describeActivator, kBackKey, kGoToKey, kHelpKey, kQuitKey, kToggleBarKey, showGoToPalette, showShortcutHelp;

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;
  int? _hoveredNavIndex;

  /// Sections visited before this one. Esc pops it, which is Tally's rule —
  /// Esc unwinds the stack one level at a time and never destroys anything.
  final List<int> _trail = [];

  /// The button bar can be folded away on a narrow till screen (Ctrl+B).
  bool _barVisible = true;

  /// Focus for the shell's key bindings. Autofocused so a function key works
  /// the moment the screen appears, without a click first.
  final _shellFocus = FocusNode(debugLabel: 'pos-shell');

  // User profile state
  String _userName = '';
  String _userEmail = '';
  String? _userPhone;
  String? _profileImagePath;

  @override
  void initState() {
    super.initState();
    _loadUserProfile();
  }

  /// Profile keys are scoped by username so each staff member on a shared
  /// terminal keeps their own name, contact and picture.
  String _prefsKey(String field) =>
      'user_profile_${field}_${Session.instance.username}';

  Future<void> _loadUserProfile() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _userName =
          prefs.getString(_prefsKey('name')) ?? Session.instance.username;
      _userEmail = prefs.getString(_prefsKey('email')) ?? Session.instance.role;
      _userPhone = prefs.getString(_prefsKey('phone'));
      _profileImagePath = prefs.getString(_prefsKey('image_path'));
    });
  }

  Future<void> _saveUserProfile() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey('name'), _userName);
    await prefs.setString(_prefsKey('email'), _userEmail);
    if (_userPhone != null)
      await prefs.setString(_prefsKey('phone'), _userPhone!);
    if (_profileImagePath != null) {
      await prefs.setString(_prefsKey('image_path'), _profileImagePath!);
    }
  }

  /// file_picker rather than image_picker: this is a desktop build, and
  /// image_picker has no gallery source on Windows or Linux.
  Future<void> _pickProfileImage() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      dialogTitle: 'Choose a profile picture',
    );
    final path = result?.files.single.path;
    if (path == null) return;

    final appDir = await getApplicationSupportDirectory();
    final fileName =
        'profile_image_${DateTime.now().millisecondsSinceEpoch}${path.substring(path.lastIndexOf('.'))}';
    final savedImage = File('${appDir.path}/$fileName');
    await File(path).copy(savedImage.path);

    if (!mounted) return;
    setState(() => _profileImagePath = savedImage.path);
    await _saveUserProfile();
  }

  void _showEditProfileDialog() {
    final nameController = TextEditingController(text: _userName);
    final emailController = TextEditingController(text: _userEmail);
    final phoneController = TextEditingController(text: _userPhone ?? '');

    showDialog(
      context: context,
      builder: (context) => GlassDialog(
        icon: FontAwesomeIcons.userPen,
        title: 'Edit Profile',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              onTap: _pickProfileImage,
              child: Stack(
                children: [
                  CircleAvatar(
                    radius: 50,
                    backgroundColor: Colors.white.withOpacity(0.2),
                    backgroundImage: _profileImagePath != null
                        ? FileImage(File(_profileImagePath!))
                        : null,
                    child: _profileImagePath == null
                        ? FaIcon(
                            FontAwesomeIcons.user,
                            color: GlassLiquidTheme.textPrimary,
                            size: 40,
                          )
                        : null,
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: const BoxDecoration(
                        color: Colors.blue,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.camera_alt,
                        color: GlassLiquidTheme.textPrimary,
                        size: 20,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            GlassField(controller: nameController, label: 'Display name'),
            GlassField(
              controller: phoneController,
              label: 'Phone Number',
              hint: 'e.g., 0751234567',
              keyboardType: TextInputType.phone,
            ),
            GlassField(controller: emailController, label: 'Email'),
          ],
        ),
        actions: [
          GlassDialogButton(
            label: 'Cancel',
            onPressed: () => Navigator.pop(context),
          ),
          GlassDialogButton(
            primary: true,
            label: 'Save',
            icon: FontAwesomeIcons.floppyDisk,
            onPressed: () {
              setState(() {
                _userName = nameController.text.trim();
                _userEmail = emailController.text.trim();
                _userPhone = phoneController.text.trim();
              });
              _saveUserProfile();
              Navigator.pop(context);
            },
          ),
        ],
      ),
    );
  }

  /// The sections, each holding its own function key.
  ///
  /// The keys are Tally's, kept in the same meaning wherever Tally has one, so
  /// anyone who has run a Tally till already knows half of this: F8 records a
  /// sale, F9 is the purchase/stock side, F5 is money out, F6 is money in, F7
  /// is the journal, F10 is the other reports, F12 configures. Alt+F8 is the
  /// sales register, exactly as in Tally, and Alt+F10 is the reports drawer —
  /// the books and their CSV export.
  List<PosSection> get _sections {
    final manager = Session.instance.isManager;
    return [
      const PosSection(
        title: 'POS Terminal',
        icon: FontAwesomeIcons.cashRegister,
        screen: PosTerminalScreen(),
        activator: SingleActivator(LogicalKeyboardKey.f8),
        aliases: ['sale', 'sell', 'till', 'checkout', 'bill', 'counter'],
      ),
      const PosSection(
        title: 'Sales Ledger',
        icon: FontAwesomeIcons.receipt,
        screen: SalesLedgerScreen(),
        activator: SingleActivator(LogicalKeyboardKey.f8, alt: true),
        aliases: ['register', 'receipts', 'day book', 'history', 'sales'],
      ),
      if (manager) ...[
        const PosSection(
          title: 'Manager Stats',
          icon: FontAwesomeIcons.chartLine,
          screen: ManagerStatsScreen(),
          activator: SingleActivator(LogicalKeyboardKey.f10),
          aliases: ['reports', 'profit', 'summary', 'dashboard'],
        ),
        const PosSection(
          title: 'Inventory',
          icon: FontAwesomeIcons.boxesStacked,
          screen: InventoryScreen(),
          activator: SingleActivator(LogicalKeyboardKey.f9),
          aliases: ['stock', 'purchase', 'products', 'commodities', 'restock'],
        ),
        const PosSection(
          title: 'Loans & Credit',
          icon: FontAwesomeIcons.handHoldingDollar,
          screen: LoansScreen(),
          activator: SingleActivator(LogicalKeyboardKey.f6),
          aliases: ['debtors', 'credit', 'repayment', 'owing', 'receipt'],
        ),
        const PosSection(
          title: 'Expenses',
          icon: FontAwesomeIcons.moneyBillWave,
          screen: ExpensesScreen(),
          activator: SingleActivator(LogicalKeyboardKey.f5),
          aliases: ['payment', 'costs', 'spend', 'outgoing'],
        ),
        const PosSection(
          title: 'Books & Export',
          icon: FontAwesomeIcons.bookOpen,
          screen: BooksScreen(),
          activator: SingleActivator(LogicalKeyboardKey.f10, alt: true),
          aliases: ['tax', 'vat', 'accounts', 'export', 'backup', 'returns'],
        ),
        const PosSection(
          title: 'Audit Ledger',
          icon: FontAwesomeIcons.clipboardCheck,
          screen: AuditScreen(),
          activator: SingleActivator(LogicalKeyboardKey.f7),
          aliases: ['journal', 'trail', 'log', 'activity'],
        ),
      ],
      const PosSection(
        title: 'Settings',
        icon: FontAwesomeIcons.gear,
        screen: SettingsScreen(),
        activator: SingleActivator(LogicalKeyboardKey.f12),
        aliases: ['configure', 'setup', 'staff', 'preferences', 'profile'],
      ),
    ];
  }

  /// Every section jump goes through here so the Esc trail stays honest,
  /// whether the jump came from a key, the sidebar or Go To.
  void _goTo(int index) {
    if (index == _index || index < 0 || index >= _sections.length) return;
    setState(() {
      _trail.add(_index);
      _index = index;
    });
    _shellFocus.requestFocus();
  }

  /// Esc: back one level. At the bottom of the trail it rests on the terminal,
  /// the way Esc in Tally eventually rests on the Gateway.
  void _back() {
    if (_trail.isNotEmpty) {
      setState(
        () => _index = _trail.removeLast().clamp(0, _sections.length - 1),
      );
    } else if (_index != 0) {
      setState(() => _index = 0);
    }
  }

  /// Ctrl+Q — Tally quits the current context; here that is ending the shift,
  /// so it asks first rather than dropping a half-finished sale.
  Future<void> _confirmQuit() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => GlassDialog(
        icon: FontAwesomeIcons.rightFromBracket,
        title: 'Log out?',
        content: Text(
          'This closes your shift on this till. Any sale you have not '
          'completed will be lost.',
          style: GoogleFonts.poppins(
            color: GlassLiquidTheme.textSecondary,
            fontSize: 13,
          ),
        ),
        actions: [
          GlassDialogButton(
            label: 'Stay',
            onPressed: () => Navigator.pop(ctx, false),
          ),
          GlassDialogButton(
            primary: true,
            label: 'Log out',
            icon: FontAwesomeIcons.rightFromBracket,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (leave == true) await _logout();
  }

  /// The keys that work on every screen, in the order the button bar prints
  /// them. Kept as [PosAction]s so the bar, the help sheet and the bindings
  /// are all generated from this one list.
  List<PosAction> get _globalActions => [
    PosAction(activator: kGoToKey, label: 'Go To section', onInvoke: _openGoTo),
    PosAction(activator: kHelpKey, label: 'Keyboard map', onInvoke: _openHelp),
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
    PosAction(activator: kQuitKey, label: 'Log out', onInvoke: _confirmQuit),
  ];

  /// What the button bar prints under "Anywhere".
  ///
  /// A manager reads the section keys off the sidebar. Staff have no sidebar,
  /// so for them the bar is the only place those keys are ever named — without
  /// this, Sales Ledger and Settings would be reachable but undiscoverable.
  /// The section they are already on is listed greyed rather than dropped, so
  /// the bar does not reshuffle as they move around.
  List<PosAction> get _barGlobalActions {
    if (Session.instance.isManager) return _globalActions;
    final sections = _sections;
    return [
      for (var i = 0; i < sections.length; i++)
        PosAction(
          activator: sections[i].activator,
          label: sections[i].title,
          onInvoke: i == _index ? null : () => _goTo(i),
        ),
      ..._globalActions,
    ];
  }

  void _openGoTo() => showGoToPalette(
    context,
    sections: _sections,
    onSelect: (s) => _goTo(_sections.indexWhere((x) => x.title == s.title)),
  );

  void _openHelp() => showShortcutHelp(
    context,
    sections: _sections,
    screenActions: ShortcutBus.instance.actions,
    globalActions: _globalActions,
  );

  /// Section keys + global keys + whatever the visible screen published.
  /// The screen's own keys go in last so a screen can never quietly shadow
  /// Esc or F1 — the two keys an operator must always be able to trust.
  Map<ShortcutActivator, VoidCallback> _bindings() {
    final sections = _sections;
    return {
      for (var i = 0; i < sections.length; i++)
        sections[i].activator: () => _goTo(i),
      // Ctrl+1..9 picks the nth sidebar row, for anyone who counts down the
      // list rather than remembering which report is F7.
      for (var i = 0; i < sections.length && i < 9; i++)
        SingleActivator(_digitKeys[i], control: true): () => _goTo(i),
      for (final a in ShortcutBus.instance.actions)
        if (a.onInvoke != null)
          a.activator: () => ShortcutBus.instance.invoke(a.activator),
      for (final a in _globalActions)
        if (a.onInvoke != null) a.activator: a.onInvoke!,
    };
  }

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

  Future<void> _logout() async {
    // A visitor's session ends before anything else, and before the host's
    // database is opened. `GuestSession.end()` deletes the scratch file and
    // flips `TheyeStorage.databaseFile()` back to this shop's own; leaving it
    // active would hand the *next* person to sign in the visitor's records.
    //
    // Their audit line and shift close are deliberately skipped: a guest has
    // no shift row here, and writing their name into this shop's audit log
    // would leave behind the one trace guest mode exists to avoid.
    if (GuestSession.isActive) {
      await GuestSession.end();
      Session.instance.clear();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const LoginScreen()));
      return;
    }

    final s = Session.instance;
    final d = await PosDatabase.instance.db;
    if (s.shiftId != null) {
      await d.update(
        'shifts',
        {'logout_at': DateTime.now().toIso8601String()},
        where: 'id = ?',
        whereArgs: [s.shiftId],
      );
    }
    await PosDatabase.instance.audit(s.username, 'logout');
    s.clear();
    if (!mounted) return;
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
  }

  @override
  void dispose() {
    _shellFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sections = _sections;
    final manager = Session.instance.isManager;
    if (_index >= sections.length) _index = 0;

    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, child) {
        return Scaffold(
          body: Container(
            decoration: BoxDecoration(
              gradient: themeProvider.backgroundGradient,
            ),
            child: SafeArea(
              // Rebuilt whenever the visible screen publishes a different set
              // of contextual keys, which is what keeps the bar and the
              // bindings in step with each other.
              child: AnimatedBuilder(
                animation: ShortcutBus.instance,
                builder: (context, _) {
                  // A `Focus` above the whole shell rather than a bare
                  // `Shortcuts`: the till spends its life inside a text field,
                  // and only an ancestor focus scope still sees F8 when the
                  // caret is in the search box.
                  return CallbackShortcuts(
                    bindings: _bindings(),
                    child: Focus(
                      focusNode: _shellFocus,
                      autofocus: true,
                      skipTraversal: true,
                      child: Row(
                        children: [
                          // The nav card is the manager's. A till operator
                          // lands on the terminal and stays there; the ledger
                          // and their own settings are reached by key, off the
                          // bar on the right.
                          if (manager) _buildSidebar(),
                          Expanded(
                            child: manager
                                ? sections[_index].screen
                                : Column(
                                    children: [
                                      _staffTopBar(sections),
                                      Expanded(child: sections[_index].screen),
                                    ],
                                  ),
                          ),
                          // Without the 280px sidebar the staff shell has room
                          // to spare, so the bar survives on a narrower till.
                          if (_barVisible &&
                              MediaQuery.of(context).size.width >=
                                  (manager ? 1100 : 900))
                            ShortcutButtonBar(
                              screenActions: ShortcutBus.instance.actions,
                              globalActions: _barGlobalActions,
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  /// The staff shell's only chrome: who is signed in, the way back to their
  /// own credentials, and the way out. Everything else a till operator needs
  /// is inside the terminal itself.
  ///
  /// It lives here rather than in the POS screen's own [GlassHeader] because
  /// logging out closes the shift row, which is this state's job — the section
  /// screens are `const` and hold no callback back to it.
  Widget _staffTopBar(List<PosSection> sections) {
    final settings = sections.indexWhere((s) => s.screen is SettingsScreen);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(
              color: GlassLiquidTheme.surfacePanel,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: GlassLiquidTheme.borderStandard,
                width: 1,
              ),
            ),
            child: Row(
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      PosConfig.instance.profile.companyName,
                      style: GoogleFonts.poppins(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: GlassLiquidTheme.textPrimary,
                      ),
                    ),
                    Text(
                      'Agro Point of Sale',
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        color: GlassLiquidTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                GlassPill(text: '${Session.instance.username} · staff'),
                if (settings >= 0) ...[
                  const SizedBox(width: 12),
                  GlassActionButton(
                    icon: FontAwesomeIcons.gear,
                    label: 'My details · ${sections[settings].keyLabel}',
                    onPressed: () => _goTo(settings),
                  ),
                ],
                const SizedBox(width: 10),
                GlassActionButton(
                  icon: FontAwesomeIcons.rightFromBracket,
                  label: 'Log out · ${describeActivator(kQuitKey)}',
                  onPressed: _confirmQuit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSidebar() {
    return Container(
      width: 280,
      padding: const EdgeInsets.all(20),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: GlassLiquidTheme.surfacePanel,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: GlassLiquidTheme.borderStandard,
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.25),
                  blurRadius: 20,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildLogo(),
                const SizedBox(height: 40),
                Expanded(child: _buildNavigationItems()),
                _buildUserInfo(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLogo() {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _goTo(0),
          borderRadius: BorderRadius.circular(20),
          hoverColor: Colors.white.withOpacity(0.06),
          splashColor: Colors.white.withOpacity(0.1),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: GlassLiquidTheme.surfacePanel,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: GlassLiquidTheme.borderStandard,
                    width: 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      PosConfig.instance.profile.companyName,
                      style: GoogleFonts.poppins(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: GlassLiquidTheme.textPrimary,
                      ),
                    ),
                    Text(
                      'Agro Point of Sale',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: GlassLiquidTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavigationItems() {
    final sections = _sections;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.6,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < sections.length; i++)
              _navItem(
                i,
                sections[i].icon,
                sections[i].title,
                () => _goTo(i),
                keyLabel: sections[i].keyLabel,
              ),
            // Log out sits with the tabs rather than in the profile card so it
            // reads as one list and keeps the card identical to car sales.
            _navItem(
              -1,
              FontAwesomeIcons.rightFromBracket,
              'Log out',
              _confirmQuit,
              keyLabel: describeActivator(kQuitKey),
            ),
          ],
        ),
      ),
    );
  }

  Widget _navItem(
    int index,
    IconData icon,
    String title,
    VoidCallback onTap, {
    String? keyLabel,
  }) {
    final isSelected = _index == index;
    final isHovered = _hoveredNavIndex == index;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          onHover: (h) => setState(() => _hoveredNavIndex = h ? index : null),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: isHovered
                  ? const Color(0xFFFFF1E6)
                  : (isSelected
                        ? GlassLiquidTheme.surfaceChip
                        : Colors.transparent),
              borderRadius: BorderRadius.circular(12),
              border: isHovered
                  ? Border.all(color: const Color(0xFFFFE4C7), width: 1)
                  : (isSelected
                        ? Border.all(
                            color: GlassLiquidTheme.borderStandard,
                            width: 1,
                          )
                        : null),
              boxShadow: isHovered
                  ? [
                      BoxShadow(
                        color: const Color(0xFFFFE4C7).withOpacity(0.4),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : (isSelected
                        ? [
                            BoxShadow(
                              color: GlassLiquidTheme.surfaceChip,
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null),
            ),
            child: Row(
              children: [
                FaIcon(
                  icon,
                  color: isHovered
                      ? Colors.black
                      : (isSelected
                            ? GlassLiquidTheme.textPrimary
                            : GlassLiquidTheme.textSecondary),
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: GoogleFonts.poppins(
                      color: isHovered
                          ? Colors.black
                          : (isSelected
                                ? GlassLiquidTheme.textPrimary
                                : GlassLiquidTheme.textSecondary),
                      fontWeight: (isSelected || isHovered)
                          ? FontWeight.w600
                          : FontWeight.normal,
                      fontSize: 14,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                // The key rides next to the label, Tally-style, so the mouse
                // route teaches the keyboard route.
                if (keyLabel != null) ...[
                  const SizedBox(width: 8),
                  KeyCap(keyLabel, inverted: isHovered),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUserInfo() {
    return GestureDetector(
      onTap: _showEditProfileDialog,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: GlassLiquidTheme.surfacePanel,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: GlassLiquidTheme.borderStandard,
                width: 1,
              ),
            ),
            child: Row(
              children: [
                Stack(
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: Colors.white.withOpacity(0.2),
                      backgroundImage: _profileImagePath != null
                          ? FileImage(File(_profileImagePath!))
                          : null,
                      child: _profileImagePath == null
                          ? FaIcon(
                              FontAwesomeIcons.user,
                              color: GlassLiquidTheme.textPrimary,
                              size: 20,
                            )
                          : null,
                    ),
                    Positioned(
                      bottom: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: Colors.blue,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.edit,
                          color: GlassLiquidTheme.textPrimary,
                          size: 12,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _userName,
                        style: GoogleFonts.poppins(
                          color: GlassLiquidTheme.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        _userEmail,
                        style: GoogleFonts.poppins(
                          color: GlassLiquidTheme.textSecondary,
                          fontSize: 12,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (_userPhone != null && _userPhone!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            FaIcon(
                              FontAwesomeIcons.phone,
                              size: 10,
                              color: GlassLiquidTheme.textSecondary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _userPhone!,
                              style: GoogleFonts.poppins(
                                color: GlassLiquidTheme.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                FaIcon(
                  FontAwesomeIcons.pencil,
                  color: GlassLiquidTheme.textSecondary,
                  size: 14,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
