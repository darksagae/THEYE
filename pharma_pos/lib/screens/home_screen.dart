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
import 'cash_drawer_screen.dart';
import 'expenses_screen.dart';
import 'inventory_screen.dart';
import 'loans_screen.dart';
import 'login_screen.dart';
import 'manager_stats_screen.dart';
import 'pos_terminal_screen.dart';
import 'purchase_orders_screen.dart';
import 'sales_ledger_screen.dart';
import 'settings_screen.dart';
import 'package:theye_ui/theme.dart';
// The shared keyboard layer. `show`, because this till keeps its own Session
// and PosConfig and a bare import would make those ambiguous.
import 'package:theye_pos/theye_pos.dart'
    show
        PosAction,
        KeyCap,
        PosSection,
        ShortcutBus,
        ShortcutButtonBar,
        kBackKey,
        kGoToKey,
        kHelpKey,
        kQuitKey,
        kToggleBarKey,
        showGoToPalette,
        showShortcutHelp;

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;

  /// Where the operator came from, so Esc steps back rather than guesses.
  final List<int> _trail = [];
  bool _barVisible = true;
  final _shellFocus = FocusNode(debugLabel: 'Pharma shell keys');
  int? _hoveredNavIndex;

  // User profile state
  String _userName = '';
  String _userEmail = '';
  String? _userPhone;
  String? _profileImagePath;

  @override
  void initState() {
    super.initState();
    _loadUserProfile();
    ShortcutBus.instance.addListener(_onScreenKeysChanged);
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

  List<(String, IconData, Widget)> get _tabs {
    final manager = Session.instance.isManager;
    return [
      (
        'POS Terminal',
        FontAwesomeIcons.cashRegister,
        const PosTerminalScreen(),
      ),
      ('Sales Ledger', FontAwesomeIcons.receipt, const SalesLedgerScreen()),
      ('Cash Drawer', FontAwesomeIcons.calculator, const CashDrawerScreen()),
      if (manager) ...[
        (
          'Manager Stats',
          FontAwesomeIcons.chartLine,
          const ManagerStatsScreen(),
        ),
        (
          'Inventory Vouchers',
          FontAwesomeIcons.boxesStacked,
          const InventoryScreen(),
        ),
        (
          'Purchase Orders',
          FontAwesomeIcons.truckFast,
          const PurchaseOrdersScreen(),
        ),
        (
          'Loans & Credit',
          FontAwesomeIcons.handHoldingDollar,
          const LoansScreen(),
        ),
        ('Expenses', FontAwesomeIcons.moneyBillWave, const ExpensesScreen()),
        ('Books & Export', FontAwesomeIcons.bookOpen, const BooksScreen()),
        ('Audit Ledger', FontAwesomeIcons.clipboardCheck, const AuditScreen()),
      ],
      ('Settings', FontAwesomeIcons.gear, const SettingsScreen()),
    ];
  }

  @override
  void dispose() {
    ShortcutBus.instance.removeListener(_onScreenKeysChanged);
    _shellFocus.dispose();
    super.dispose();
  }

  void _onScreenKeysChanged() {
    if (mounted) setState(() {});
  }

  void _goTo(int index) {
    final count = _tabs.length;
    if (index == _index || index < 0 || index >= count) return;
    setState(() {
      _trail.add(_index);
      _index = index;
    });
    _shellFocus.requestFocus();
  }

  void _back() {
    if (_trail.isEmpty) {
      if (_index != 0) setState(() => _index = 0);
      return;
    }
    setState(() => _index = _trail.removeLast());
  }

  List<PosAction> get _globalActions => [
    PosAction(
      activator: kGoToKey,
      label: 'Go To section',
      onInvoke: () {
        final sections = _sections;
        showGoToPalette(
          context,
          sections: sections,
          onSelect: (s) =>
              _goTo(sections.indexWhere((x) => x.title == s.title)),
        );
      },
    ),
    PosAction(
      activator: kHelpKey,
      label: 'Keyboard map',
      onInvoke: () => showShortcutHelp(
        context,
        sections: _sections,
        screenActions: ShortcutBus.instance.actions,
        globalActions: _globalActions,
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
    PosAction(activator: kQuitKey, label: 'Log out', onInvoke: _logout),
  ];

  /// Staff have a shorter sidebar, so for them the bar is the only place some
  /// section keys are ever named. The one they are on is listed greyed rather
  /// than dropped, so the bar does not reshuffle as they move.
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

  /// Section keys + Ctrl+digit + the visible screen's own + the global ones.
  /// The globals go in last so a screen can never shadow Esc or F1.
  Map<ShortcutActivator, VoidCallback> _bindings() {
    final sections = _sections;
    return {
      for (var i = 0; i < sections.length; i++)
        sections[i].activator: () => _goTo(i),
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

  /// The same Tally meanings agri_pos and supermarket_pos already use.
  ///
  /// A bookkeeper who learns F8-is-sales at one THEYE counter must find it at
  /// every other one, or the shortcut is worth less than no shortcut at all.
  /// F5 is money out, F6 money in, F8 sales, F9 purchase, F12 configure --
  /// Tally's own assignments, which is the muscle memory that already exists
  /// in Uganda.
  static const _tallyKeys = <String, SingleActivator>{
    'POS Terminal': SingleActivator(LogicalKeyboardKey.f8),
    'Sales Ledger': SingleActivator(LogicalKeyboardKey.f8, alt: true),
    'Cash Drawer': SingleActivator(LogicalKeyboardKey.f4),
    'Manager Stats': SingleActivator(LogicalKeyboardKey.f10),
    'Inventory Vouchers': SingleActivator(LogicalKeyboardKey.f9),
    'Purchase Orders': SingleActivator(LogicalKeyboardKey.f9, alt: true),
    'Loans & Credit': SingleActivator(LogicalKeyboardKey.f6),
    'Expenses': SingleActivator(LogicalKeyboardKey.f5),
    'Books & Export': SingleActivator(LogicalKeyboardKey.f10, alt: true),
    'Audit Ledger': SingleActivator(LogicalKeyboardKey.f7),
    'Settings': SingleActivator(LogicalKeyboardKey.f12),
  };

  /// What Go To matches on, so the dispenser can type what they call the
  /// thing rather than what the sidebar calls it.
  static const _aliases = <String, List<String>>{
    'POS Terminal': ['sale', 'sell', 'till', 'dispense', 'counter', 'bill'],
    'Sales Ledger': ['register', 'receipts', 'day book', 'history'],
    'Cash Drawer': ['float', 'cash', 'reconcile', 'drawer'],
    'Manager Stats': ['reports', 'profit', 'summary', 'dashboard'],
    'Inventory Vouchers': ['stock', 'medicines', 'drugs', 'restock', 'batch'],
    'Purchase Orders': ['supplier', 'order', 'buy', 'reorder'],
    'Loans & Credit': ['debtors', 'credit', 'owing', 'repayment'],
    'Expenses': ['payment', 'costs', 'spend', 'outgoing'],
    'Books & Export': ['tax', 'vat', 'accounts', 'export', 'returns'],
    'Audit Ledger': ['journal', 'trail', 'log', 'activity'],
    'Settings': ['configure', 'setup', 'staff', 'preferences'],
  };

  /// The sidebar, restated as sections the keyboard layer can bind.
  ///
  /// Derived from `_tabs` rather than written out again, so a tab added to the
  /// sidebar cannot end up without a key -- which is exactly how this product
  /// came to have no shortcuts while its two siblings did.
  List<PosSection> get _sections {
    final free = [
      LogicalKeyboardKey.f2,
      LogicalKeyboardKey.f3,
      LogicalKeyboardKey.f11,
    ];
    var next = 0;
    return [
      for (final t in _tabs)
        PosSection(
          title: t.$1,
          icon: t.$2,
          screen: t.$3,
          activator:
              _tallyKeys[t.$1] ??
              (next < free.length
                  ? SingleActivator(free[next++])
                  : const SingleActivator(LogicalKeyboardKey.f24)),
          aliases: _aliases[t.$1] ?? const [],
        ),
    ];
  }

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
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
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
  Widget build(BuildContext context) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, child) {
        return Scaffold(
          // The keyboard layer wraps the whole shell, so a key works wherever
          // the caret happens to be -- including inside the screen on show,
          // which is where it usually is.
          body: CallbackShortcuts(
            bindings: _bindings(),
            child: Focus(
              autofocus: true,
              focusNode: _shellFocus,
              child: Container(
                decoration: BoxDecoration(
                  gradient: themeProvider.backgroundGradient,
                ),
                child: SafeArea(
                  child: Row(
                    children: [
                      _buildSidebar(),
                      Expanded(child: _tabs[_index].$3),
                      // Every live key printed down the right edge, so the
                      // shortcuts are learnt by using the till rather than by
                      // reading a manual.
                      if (_barVisible)
                        ShortcutButtonBar(
                          screenActions: ShortcutBus.instance.actions,
                          globalActions: _barGlobalActions,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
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
          onTap: () => setState(() => _index = 0),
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
                      'Pharmacy Point of Sale',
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
    final tabs = _tabs;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.6,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < tabs.length; i++)
              _navItem(i, tabs[i].$2, tabs[i].$1, () => _goTo(i)),
            // Log out sits with the tabs rather than in the profile card so it
            // reads as one list and keeps the card identical to car sales.
            _navItem(-1, FontAwesomeIcons.rightFromBracket, 'Log out', _logout),
          ],
        ),
      ),
    );
  }

  Widget _navItem(int index, IconData icon, String title, VoidCallback onTap) {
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
                // The key, printed where the dispenser is already looking when
                // they pick the section with the mouse. Seeing F8 beside POS
                // Terminal the first ten times is how they stop reaching for
                // the mouse on the eleventh.
                // Both bounds. Log out is drawn by this same builder with
                // index -1, because it is a row in the list rather than a
                // section with a key of its own -- and -1 passes an
                // upper-bound-only check straight into _sections[-1], which
                // threw RangeError while the sidebar was building. The whole
                // home screen failed to mount: signing in gave a blank window,
                // not a missing keycap.
                if (index >= 0 && index < _sections.length)
                  KeyCap(_sections[index].keyLabel, dim: !isSelected),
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
