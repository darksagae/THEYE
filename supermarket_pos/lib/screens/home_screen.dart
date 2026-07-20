import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../theme/theme_provider.dart';
import 'audit_screen.dart';
import 'expenses_screen.dart';
import 'inventory_screen.dart';
import 'loans_screen.dart';
import 'login_screen.dart';
import 'manager_stats_screen.dart';
import 'pos_terminal_screen.dart';
import 'sales_ledger_screen.dart';
import 'settings_screen.dart';
import 'staff_shifts_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;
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
  }

  /// Profile keys are scoped by username so each staff member on a shared
  /// terminal keeps their own name, contact and picture.
  String _prefsKey(String field) =>
      'user_profile_${field}_${Session.instance.username}';

  Future<void> _loadUserProfile() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _userName = prefs.getString(_prefsKey('name')) ?? Session.instance.username;
      _userEmail = prefs.getString(_prefsKey('email')) ?? Session.instance.role;
      _userPhone = prefs.getString(_prefsKey('phone'));
      _profileImagePath = prefs.getString(_prefsKey('image_path'));
    });
  }

  Future<void> _saveUserProfile() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey('name'), _userName);
    await prefs.setString(_prefsKey('email'), _userEmail);
    if (_userPhone != null) await prefs.setString(_prefsKey('phone'), _userPhone!);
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
      builder: (context) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: Text(
          'Edit Profile',
          style: GoogleFonts.poppins(
              color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: SingleChildScrollView(
          child: Column(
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
                          ? const FaIcon(FontAwesomeIcons.user,
                              color: Colors.white, size: 40)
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
                        child: const Icon(Icons.camera_alt,
                            color: Colors.white, size: 20),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _dialogField(nameController, 'Display name'),
              const SizedBox(height: 16),
              _dialogField(phoneController, 'Phone Number',
                  hint: 'e.g., 0751234567',
                  keyboardType: TextInputType.phone),
              const SizedBox(height: 16),
              _dialogField(emailController, 'Email'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel',
                style: GoogleFonts.poppins(color: Colors.white70)),
          ),
          TextButton(
            onPressed: () {
              setState(() {
                _userName = nameController.text.trim();
                _userEmail = emailController.text.trim();
                _userPhone = phoneController.text.trim();
              });
              _saveUserProfile();
              Navigator.pop(context);
            },
            child: Text('Save',
                style: GoogleFonts.poppins(
                    color: Colors.blue, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _dialogField(TextEditingController controller, String label,
      {String? hint, TextInputType? keyboardType}) {
    return TextField(
      controller: controller,
      style: GoogleFonts.poppins(color: Colors.white),
      keyboardType: keyboardType,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: GoogleFonts.poppins(color: Colors.white70),
        hintText: hint,
        hintStyle: GoogleFonts.poppins(color: Colors.white38),
        enabledBorder: OutlineInputBorder(
          borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
          borderRadius: BorderRadius.circular(8),
        ),
        focusedBorder: OutlineInputBorder(
          borderSide: const BorderSide(color: Colors.blue),
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    );
  }

  List<(String, IconData, Widget)> get _tabs {
    final manager = Session.instance.isManager;
    return [
      ('POS Terminal', FontAwesomeIcons.cashRegister, const PosTerminalScreen()),
      ('Sales Ledger', FontAwesomeIcons.receipt, const SalesLedgerScreen()),
      if (manager) ...[
        ('Manager Stats', FontAwesomeIcons.chartLine, const ManagerStatsScreen()),
        ('Inventory', FontAwesomeIcons.boxesStacked, const InventoryScreen()),
        ('Loans & Credit', FontAwesomeIcons.handHoldingDollar, const LoansScreen()),
        ('Expenses', FontAwesomeIcons.moneyBillWave, const ExpensesScreen()),
        ('Audit Ledger', FontAwesomeIcons.clipboardCheck, const AuditScreen()),
        ('Staff Shifts', FontAwesomeIcons.userClock, const StaffShiftsScreen()),
      ],
      ('Settings', FontAwesomeIcons.gear, const SettingsScreen()),
    ];
  }

  Future<void> _logout() async {
    final s = Session.instance;
    final d = await PosDatabase.instance.db;
    if (s.shiftId != null) {
      await d.update('shifts', {'logout_at': DateTime.now().toIso8601String()},
          where: 'id = ?', whereArgs: [s.shiftId]);
    }
    await PosDatabase.instance.audit(s.username, 'logout');
    s.clear();
    if (!mounted) return;
    Navigator.of(context)
        .pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, child) {
        return Scaffold(
          body: Container(
            decoration: BoxDecoration(gradient: themeProvider.backgroundGradient),
            child: SafeArea(
              child: Row(
                children: [
                  _buildSidebar(),
                  Expanded(child: _tabs[_index].$3),
                ],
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
              color: Colors.white.withOpacity(0.08),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withOpacity(0.25), width: 1),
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
                  color: Colors.white.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(20),
                  border:
                      Border.all(color: Colors.white.withOpacity(0.25), width: 1),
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
                      'Supermarket Point of Sale',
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
              _navItem(i, tabs[i].$2, tabs[i].$1, () => setState(() => _index = i)),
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
                  : (isSelected ? Colors.white.withOpacity(0.14) : Colors.transparent),
              borderRadius: BorderRadius.circular(12),
              border: isHovered
                  ? Border.all(color: const Color(0xFFFFE4C7), width: 1)
                  : (isSelected
                      ? Border.all(color: Colors.white.withOpacity(0.4), width: 1)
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
                      : (isSelected ? Colors.white : Colors.white.withOpacity(0.7)),
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: GoogleFonts.poppins(
                      color: isHovered
                          ? Colors.black
                          : (isSelected ? Colors.white : Colors.white.withOpacity(0.7)),
                      fontWeight: (isSelected || isHovered)
                          ? FontWeight.w600
                          : FontWeight.normal,
                      fontSize: 14,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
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
              border: Border.all(color: Colors.white.withOpacity(0.25), width: 1),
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
                          ? const FaIcon(FontAwesomeIcons.user,
                              color: Colors.white, size: 20)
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
                        child: const Icon(Icons.edit, color: Colors.white, size: 12),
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
                            FaIcon(FontAwesomeIcons.phone,
                                size: 10, color: Colors.white.withOpacity(0.7)),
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
                const FaIcon(FontAwesomeIcons.pencil,
                    color: Colors.white70, size: 14),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
