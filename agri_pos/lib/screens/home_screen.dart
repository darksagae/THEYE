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

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../services/shortcuts.dart';
import '../theme/theme_provider.dart';
import '../widgets/glass_ui.dart';
import '../widgets/shortcut_bar.dart';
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

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;
  int? _hoveredNavIndex;
  final _shortcutRunner = ShortcutRunner();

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
    FocusManager.instance.addEarlyKeyEventHandler(_handleShortcutKey);
    _loadUserProfile();
  }

  /// Catch application shortcuts before an EditableText consumes combinations
  /// such as Ctrl+A. Only the initial key-down is accepted, so holding a key
  /// can never repeat a checkout, delete, export, or navigation action.
  KeyEventResult _handleShortcutKey(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return KeyEventResult.ignored;

    // A dialog owns its own keyboard. Never let a key typed into Go To, a
    // confirmation, or a data-entry dialog leak through to the screen below.
    final focusedContext = FocusManager.instance.primaryFocus?.context;
    final focusedRoute = focusedContext == null
        ? null
        : ModalRoute.of(focusedContext);
    if (focusedRoute != null && focusedRoute != ModalRoute.of(context)) {
      return KeyEventResult.ignored;
    }

    final action = _actionFor(event);
    if (action == null) return KeyEventResult.ignored;
    final result = _shortcutRunner.run(
      action,
      onError: (error, _) =>
          _shortcutFeedback('${action.label} failed: $error'),
    );
    switch (result) {
      case ShortcutRunResult.started:
        break;
      case ShortcutRunResult.disabled:
        _shortcutFeedback('${action.label} is not available right now');
        break;
      case ShortcutRunResult.busy:
        _shortcutFeedback('${action.label} is already in progress');
        break;
    }
    return KeyEventResult.handled;
  }

  PosAction? _actionFor(KeyEvent event) {
    bool matches(PosAction action) =>
        action.activator.accepts(event, HardwareKeyboard.instance);

    // Safety/global actions win collisions, then the visible screen, then
    // navigation. This is the same precedence shown in the shortcut bar.
    for (final action in _globalActions) {
      if (matches(action)) return action;
    }
    for (final action in ShortcutBus.instance.actions) {
      if (matches(action)) return action;
    }
    final sections = _sections;
    for (var i = 0; i < sections.length; i++) {
      final section = sections[i];
      final action = PosAction(
        activator: section.activator,
        label: section.title,
        onInvoke: i == _index ? null : () => _goTo(i),
      );
      if (matches(action)) return action;
    }
    for (var i = 0; i < sections.length && i < 9; i++) {
      final action = PosAction(
        activator: SingleActivator(_digitKeys[i], control: true),
        label: sections[i].title,
        onInvoke: i == _index ? null : () => _goTo(i),
      );
      if (matches(action)) return action;
    }
    return null;
  }

  void _shortcutFeedback(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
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
                        ? const FaIcon(
                            FontAwesomeIcons.user,
                            color: Colors.white,
                            size: 40,
                          )
                        : null,
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.16),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withOpacity(0.4),
                        ),
                      ),
                      child: const Icon(
                        Icons.camera_alt,
                        color: Colors.white,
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
    final profile = PosConfig.instance.profile;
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
      if (profile.cashDrawerEnabled)
        const PosSection(
          title: 'Cash Drawer',
          icon: FontAwesomeIcons.calculator,
          screen: CashDrawerScreen(),
          activator: SingleActivator(LogicalKeyboardKey.f4),
          aliases: ['cash', 'float', 'count', 'drawer', 'till', 'contra'],
        ),
      // F6 Receipt / money-in: till operators take loan repayments, so this is
      // not manager-only. New credit is still opened only at POS checkout.
      const PosSection(
        title: 'Loans & Credit',
        icon: FontAwesomeIcons.handHoldingDollar,
        screen: LoansScreen(),
        activator: SingleActivator(LogicalKeyboardKey.f6),
        aliases: ['debtors', 'credit', 'repayment', 'owing', 'receipt'],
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
        if (profile.purchaseOrdersEnabled)
          const PosSection(
            title: 'Purchase Orders',
            icon: FontAwesomeIcons.truckFast,
            screen: PurchaseOrdersScreen(),
            activator: SingleActivator(LogicalKeyboardKey.f9, alt: true),
            aliases: ['order', 'supplier', 'reorder', 'po', 'delivery'],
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
            color: Colors.white.withOpacity(0.75),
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
    FocusManager.instance.removeEarlyKeyEventHandler(_handleShortcutKey);
    _shellFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, child) {
        return ValueListenableBuilder<int>(
          valueListenable: PosConfig.instance.profileRevision,
          builder: (context, _, __) {
            final sections = _sections;
            final manager = Session.instance.isManager;
            if (_index >= sections.length) _index = 0;

            return Scaffold(
              body: Container(
                decoration: BoxDecoration(
                  gradient: themeProvider.backgroundGradient,
                ),
                child: SafeArea(
                  child: AnimatedBuilder(
                    animation: ShortcutBus.instance,
                    builder: (context, _) {
                      return Focus(
                        focusNode: _shellFocus,
                        autofocus: true,
                        skipTraversal: true,
                        child: Row(
                          children: [
                            if (manager) _buildSidebar(),
                            Expanded(
                              child: manager
                                  ? sections[_index].screen
                                  : Column(
                                      children: [
                                        _staffTopBar(sections),
                                        Expanded(
                                          child: sections[_index].screen,
                                        ),
                                      ],
                                    ),
                            ),
                            if (_barVisible &&
                                MediaQuery.of(context).size.width >=
                                    (manager ? 1100 : 900))
                              ShortcutButtonBar(
                                screenActions: ShortcutBus.instance.actions,
                                globalActions: _barGlobalActions,
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            );
          },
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
              color: Colors.white.withOpacity(0.08),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: Colors.white.withOpacity(0.25),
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
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      'Agro Point of Sale',
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        color: Colors.white.withOpacity(0.7),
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
              color: Colors.white.withOpacity(0.08),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: Colors.white.withOpacity(0.25),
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
                  color: Colors.white.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.white.withOpacity(0.25),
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
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      'Agro Point of Sale',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: Colors.white.withOpacity(0.7),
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
          hoverColor: Colors.white.withOpacity(0.06),
          splashColor: Colors.white.withOpacity(0.10),
          highlightColor: Colors.white.withOpacity(0.06),
          onHover: (h) => setState(() => _hoveredNavIndex = h ? index : null),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: isHovered
                  ? const Color(0xFFFFF1E6)
                  : (isSelected
                        ? Colors.white.withOpacity(0.14)
                        : Colors.transparent),
              borderRadius: BorderRadius.circular(12),
              border: isHovered
                  ? Border.all(color: const Color(0xFFFFE4C7), width: 1)
                  : (isSelected
                        ? Border.all(
                            color: Colors.white.withOpacity(0.4),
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
                              color: Colors.white.withOpacity(0.15),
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
                            ? Colors.white
                            : Colors.white.withOpacity(0.7)),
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
                                ? Colors.white
                                : Colors.white.withOpacity(0.7)),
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
              color: Colors.white.withOpacity(0.08),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: Colors.white.withOpacity(0.25),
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
                          ? const FaIcon(
                              FontAwesomeIcons.user,
                              color: Colors.white,
                              size: 20,
                            )
                          : null,
                    ),
                    Positioned(
                      bottom: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.16),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withOpacity(0.4),
                          ),
                        ),
                        child: const Icon(
                          Icons.edit,
                          color: Colors.white,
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
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        _userEmail,
                        style: GoogleFonts.poppins(
                          color: Colors.white.withOpacity(0.7),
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
                              color: Colors.white.withOpacity(0.7),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _userPhone!,
                              style: GoogleFonts.poppins(
                                color: Colors.white.withOpacity(0.7),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const FaIcon(
                  FontAwesomeIcons.pencil,
                  color: Colors.white70,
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
