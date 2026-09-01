import 'package:flutter/material.dart';
import 'dart:ui';
import 'dart:io';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:theye_ui/theme.dart';
import '../providers/sales_provider.dart';
import '../services/cloud_api_service.dart';
import '../services/session_timeout_service.dart';
import 'glass_dashboard_screen.dart';
import 'customers_screen.dart';
import 'vehicles_screen.dart';
import 'invoices_screen.dart';
import 'enhanced_payments_screen.dart';
// Vehicles module removed - using URA database instead
import 'enhanced_demand_letters_screen.dart';
import 'enhanced_reminders_screen.dart';
// import 'ura_search_screen.dart'; // Removed - URA search now embedded in invoices
// import 'pdf_import_screen.dart'; // Removed - no longer needed
import 'enhanced_reports_screen.dart';
import 'settings_screen.dart';
import '../services/whatsapp_message_tracking_service.dart';
import '../models/standard_items.dart';
import '../utils/access_gate.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

const List<int> _kLockedNavIndices = [3, 4, 5, 6]; // Payments, Demand Letters, Reminders, Reports

/// Not a tab. Sits in the same list so Log out reads as one more sidebar
/// entry, and is intercepted in [_HomeScreenState._openTab] before anything
/// tries to select it.
const int _kLogoutNavIndex = -1;

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  int _selectedIndex = 0;
  int? _hoveredNavIndex;
  
  // User profile state
  String _userName = 'Admin User';
  String _userEmail = 'admin@example.com';
  String? _userPhone;
  String? _profileImagePath;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 1000),
      vsync: this,
    );
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    );
    _animationController.forward();
    _loadUserProfile();
  }
  
  Future<void> _loadUserProfile() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _userName = prefs.getString('user_profile_name') ?? 'Admin User';
      _userEmail = prefs.getString('user_profile_email') ?? 'admin@example.com';
      _userPhone = prefs.getString('user_profile_phone');
      _profileImagePath = prefs.getString('user_profile_image_path');
    });
    
    // Update WhatsApp tracking service with user profile
    try {
      final trackingService = WhatsAppMessageTrackingService();
      await trackingService.setUserProfile(
        userId: _userEmail,
        userName: _userName,
        userPhone: _userPhone,
      );
    } catch (e) {
      print('Error updating WhatsApp tracking profile: $e');
    }
  }
  
  Future<void> _saveUserProfile() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('user_profile_name', _userName);
    await prefs.setString('user_profile_email', _userEmail);
    if (_userPhone != null && _userPhone!.isNotEmpty) {
      await prefs.setString('user_profile_phone', _userPhone!);
    }
    if (_profileImagePath != null) {
      await prefs.setString('user_profile_image_path', _profileImagePath!);
    }
    
    // Update WhatsApp tracking service
    try {
      final trackingService = WhatsAppMessageTrackingService();
      await trackingService.setUserProfile(
        userId: _userEmail,
        userName: _userName,
        userPhone: _userPhone,
      );
    } catch (e) {
      print('Error updating WhatsApp tracking profile: $e');
    }

    await CloudApiService().syncProfileToCloud(
      displayName: _userName,
      email: _userEmail,
      phone: _userPhone,
    );
  }
  
  /// Ask before signing out.
  ///
  /// This app is used for long invoice entry; an accidental click on a sidebar
  /// item that throws away an unsaved form is worse than one extra tap. The
  /// two POS siblings that have a confirm here do the same.
  Future<void> _confirmLogout() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: GlassLiquidTheme.glassPrimary,
        title: Text(
          'Log out?',
          style: GoogleFonts.poppins(
            color: GlassLiquidTheme.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Text(
          'You will need to sign in again to get back in.',
          style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(
              'Stay',
              style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(
              'Log out',
              style: GoogleFonts.poppins(color: GlassLiquidTheme.accentRed),
            ),
          ),
        ],
      ),
    );

    if (leave == true) await SessionTimeoutService.instance.signOut();
  }

  Future<void> _openTab(int index) async {
    if (index == _kLogoutNavIndex) {
      await _confirmLogout();
      return;
    }
    if (_kLockedNavIndices.contains(index)) {
      final granted = await AccessGate.prompt(context);
      if (granted != true || !mounted) return;
    }
    setState(() => _selectedIndex = index);
  }

  /// Picks a profile photo, through whichever picker this platform has.
  ///
  /// `image_picker` has no Windows implementation, and this is the one place
  /// in the app that reaches it — so on the platform this product actually
  /// ships to, tapping the avatar threw MissingPluginException. `file_picker`
  /// is already a dependency here and does support Windows, so desktop gets a
  /// real file dialog rather than a disabled button.
  Future<String?> _chooseImagePath() async {
    if (Platform.isAndroid || Platform.isIOS) {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
      return picked?.path;
    }
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      dialogTitle: 'Choose a profile photo',
    );
    return result?.files.single.path;
  }

  Future<void> _pickProfileImage() async {
    final path = await _chooseImagePath();
    final image = path == null ? null : XFile(path);

    if (image != null) {
      // Copy image to app documents directory
      final appDir = await getApplicationDocumentsDirectory();
      final fileName = 'profile_image_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final savedImage = File('${appDir.path}/$fileName');
      await File(image.path).copy(savedImage.path);
      
      setState(() {
        _profileImagePath = savedImage.path;
      });
      await _saveUserProfile();
    }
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
          style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary, fontWeight: FontWeight.bold),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Profile Picture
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
                          color: GlassLiquidTheme.accentBlue,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.camera_alt, color: Colors.white, size: 20),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              // Username field
              TextField(
                controller: nameController,
                style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                decoration: InputDecoration(
                  labelText: 'Username',
                  labelStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary),
                  enabledBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: GlassLiquidTheme.accentBlue),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              // Phone field
              TextField(
                controller: phoneController,
                style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                decoration: InputDecoration(
                  labelText: 'Phone Number',
                  labelStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary),
                  hintText: 'e.g., 0751234567',
                  hintStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textTertiary),
                  enabledBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: GlassLiquidTheme.accentBlue),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                keyboardType: TextInputType.phone,
              ),
              const SizedBox(height: 16),
              // Email field
              TextField(
                controller: emailController,
                style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                decoration: InputDecoration(
                  labelText: 'Email',
                  labelStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary),
                  enabledBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: GlassLiquidTheme.accentBlue),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'Cancel',
              style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary),
            ),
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
            child: Text(
              'Save',
              style: GoogleFonts.poppins(color: GlassLiquidTheme.accentBlue, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        // If not on Dashboard, navigate back to Dashboard instead of exiting
        if (_selectedIndex != 0) {
          setState(() {
            _selectedIndex = 0;
          });
          return false;
        }
        // On Dashboard, allow the system back to close the app
        return true;
      },
      child: Consumer<ThemeProvider>(
        builder: (context, themeProvider, child) {
          return Scaffold(
            body: Container(
              decoration: BoxDecoration(
                gradient: themeProvider.backgroundGradient,
                  ),
              child: SafeArea(
                child: Row(
                  children: [
                    _buildSidebar(),
                    Expanded(
                      child: FadeTransition(
                        opacity: _fadeAnimation,
                        child: _buildMainContent(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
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
                Expanded(
                  child: _buildNavigationItems(),
                ),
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
          onTap: () {
            setState(() {
              _selectedIndex = 0;
            });
          },
          borderRadius: BorderRadius.circular(20),
          hoverColor: Colors.white.withOpacity(0.06),
          splashColor: Colors.white.withOpacity(0.1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              StandardItems.companyName,
                              style: GoogleFonts.poppins(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: GlassLiquidTheme.textPrimary,
                              ),
                            ),
                            Text(
                              'Vehicle Sales Management',
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                color: GlassLiquidTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavigationItems() {
    final navigationItems = [
      {'icon': FontAwesomeIcons.house, 'title': 'Dashboard', 'index': 0},
      {'icon': FontAwesomeIcons.users, 'title': 'Customers', 'index': 1},
      {'icon': FontAwesomeIcons.car, 'title': 'Vehicles', 'index': 8},
      {'icon': FontAwesomeIcons.fileInvoice, 'title': 'Invoices & Quotes', 'index': 2},
      {'icon': FontAwesomeIcons.creditCard, 'title': 'Payments', 'index': 3},
      {'icon': FontAwesomeIcons.fileLines, 'title': 'Demand Letters', 'index': 4},
      {'icon': FontAwesomeIcons.bell, 'title': 'Reminders', 'index': 5},
      {'icon': FontAwesomeIcons.chartBar, 'title': 'Reports', 'index': 6},
      {'icon': FontAwesomeIcons.gear, 'title': 'Settings', 'index': 7},
      {
        'icon': FontAwesomeIcons.rightFromBracket,
        'title': 'Log out',
        'index': _kLogoutNavIndex,
      },
    ];

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.6,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: navigationItems.map((item) {
        final isSelected = _selectedIndex == item['index'];
        return Consumer<SalesProvider>(
          builder: (context, salesProvider, child) {
            return Container(
              margin: const EdgeInsets.only(bottom: 6),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => _openTab(item['index'] as int),
                  borderRadius: BorderRadius.circular(12),
                  onHover: (isHovering) {
                    setState(() {
                      _hoveredNavIndex = isHovering ? item['index'] as int : null;
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: (_hoveredNavIndex == item['index'])
                          ? const Color(0xFFFFF1E6)
                          : (isSelected ? Colors.white.withOpacity(0.14) : Colors.transparent),
                      borderRadius: BorderRadius.circular(12),
                      border: (_hoveredNavIndex == item['index'])
                          ? Border.all(color: const Color(0xFFFFE4C7), width: 1)
                          : (isSelected ? Border.all(color: Colors.white.withOpacity(0.4), width: 1) : null),
                      boxShadow: (_hoveredNavIndex == item['index'])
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
                          item['icon'] as IconData,
                          color: (_hoveredNavIndex == item['index'])
                              ? Colors.black
                              : (isSelected ? Colors.white : Colors.white.withOpacity(0.7)),
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Text(
                          item['title'] as String,
                          style: GoogleFonts.poppins(
                            color: (_hoveredNavIndex == item['index'])
                                ? Colors.black
                                : (isSelected ? GlassLiquidTheme.textPrimary : GlassLiquidTheme.textSecondary),
                            fontWeight: (isSelected || _hoveredNavIndex == item['index'])
                                ? FontWeight.w600
                                : FontWeight.normal,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      }).toList(),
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
                          color: GlassLiquidTheme.accentBlue,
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
                          color: GlassLiquidTheme.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      Text(
                        _userEmail,
                        style: GoogleFonts.poppins(
                          color: GlassLiquidTheme.textSecondary,
                          fontSize: 12,
                        ),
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

  Widget _buildMainContent() {
    return Consumer<SalesProvider>(
      builder: (context, salesProvider, child) {
        switch (_selectedIndex) {
          case 0:
            return GlassDashboardScreen(onOpenTab: _openTab);
          case 1:
            return const CustomersScreen();
          case 2:
            return const InvoicesScreen();
          case 3:
            return EnhancedPaymentsScreen();
          case 4:
            return EnhancedDemandLettersScreen();
          case 5:
            return const EnhancedRemindersScreen();
          case 6:
            return EnhancedReportsScreen();
          case 7:
            return const SettingsScreen();
          case 8:
            return const VehiclesScreen();
          default:
            return GlassDashboardScreen(onOpenTab: _openTab);
        }
      },
    );
  }
}