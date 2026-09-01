import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:theye_ui/theme.dart';
import '../database/database_helper.dart';
import '../services/company/developer_contact.dart';
import '../widgets/glass_container.dart';
import 'email_config_screen.dart';
import 'pdf_management_screen.dart';
import 'data_management_screen.dart';
import 'performance_screen.dart';
import 'performance/performance_metrics_screen.dart';
import 'background/background_settings_screen.dart';
import 'invoice_formats_screen.dart';
import 'theme_screen.dart';
import 'contact_forwarding_screen.dart';
import 'setup/setup_wizard_screen.dart';
import '../services/machine_relay_service.dart';
import '../services/company/company_config.dart';
import '../utils/access_gate.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          color: Color(0xFF0A0A0A), // Pure black background
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
        child: Column(
              children: [
                Row(
          children: [
            Icon(
              Icons.settings,
                      size: 32,
                      color: Colors.white,
            ),
                    const SizedBox(width: 12),
            Text(
              'Settings',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                        color: GlassLiquidTheme.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 32),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _section('Company setup'),
                        _buildSettingsCard(
                          context,
                          'Company profile',
                          'Name, logo, bank, address, invoice format, online/offline',
                          Icons.business,
                          () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    const SetupWizardScreen(editingExisting: true),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildSettingsCard(
                          context,
                          'Invoice formats',
                          'Preview dealer layouts and pick the one this company uses',
                          Icons.receipt_long,
                          () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const InvoiceFormatsScreen(),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildSettingsCard(
                          context,
                          'Theme',
                          'App colors and appearance',
                          Icons.palette,
                          () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const ThemeScreen(),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildSettingsCard(
                          context,
                          'WhatsApp',
                          'Contact forwarding and WhatsApp sending',
                          Icons.chat,
                          () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ContactForwardingScreen(
                                  onClose: () => Navigator.pop(context),
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildSettingsCard(
                          context,
                          'Email Configuration',
                          'Configure SMTP settings for email functionality',
                          Icons.email,
                          () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const EmailConfigScreen(),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 24),
                        _section('Access code'),
                        _buildSettingsCard(
                          context,
                          'Access code',
                          'Set the PIN for Payments, Demand Letters, Reminders, and Reports',
                          Icons.lock,
                          () => AccessGate.showChangeDialog(context),
                        ),
                        const SizedBox(height: 24),
                        _section('System'),
                        _buildSettingsCard(
                          context,
                          'Database Status',
                          'Check database connection and view status',
                          Icons.storage,
                          () async {
                            final dbHelper = DatabaseHelper();
                            try {
                              final db = await dbHelper.database;
                              final result = await db.rawQuery('SELECT COUNT(*) as count FROM ura_cif_database');
                              final count = result.first['count'] as int;
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('✅ Database connected! $count vehicles in URA database.'),
                                    backgroundColor: Colors.green,
                                  ),
                                );
                              }
                            } catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('❌ Database error: $e'),
                                    backgroundColor: Colors.red,
                                  ),
                                );
                              }
                            }
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildSettingsCard(
                          context,
                          'Recreate Database',
                          'Force database recreation (for testing)',
                          Icons.refresh,
                          () async {
                            try {
                              final dbHelper = DatabaseHelper();
                              await dbHelper.recreateDatabase();
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Database recreated successfully!'),
                                  backgroundColor: Colors.green,
                                ),
                              );
                            } catch (e) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Error recreating database: $e'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildSettingsCard(
                          context,
                          'Check Database Schema',
                          'Check database table structure',
                          Icons.table_chart,
                          () async {
                            try {
                              final dbHelper = DatabaseHelper();
                              final schema = await dbHelper.getDatabaseSchema();
                              showDialog(
                                context: context,
                                builder: (context) => AlertDialog(
                                  title: const Text('Database Schema'),
                                  content: SingleChildScrollView(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: schema.entries.map((entry) {
                                        return Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Table: ${entry.key}',
                                              style: const TextStyle(fontWeight: FontWeight.bold),
                                            ),
                                            Text('Columns: ${entry.value.join(', ')}'),
                                            const SizedBox(height: 8),
                                          ],
                                        );
                                      }).toList(),
                                    ),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(context),
                                      child: const Text('Close'),
                                    ),
                                  ],
                                ),
                              );
                            } catch (e) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Error checking schema: $e'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildSettingsCard(
                          context,
                          'URA PDF Management',
                          'Manage URA database with PDF integration and Magic Lookup',
                          Icons.auto_awesome,
                          () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const PdfManagementScreen(),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildSettingsCard(
                          context,
                          'Data Management',
                          'Backup, restore, import, and export data',
                          Icons.storage,
                          () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const DataManagementScreen(),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildSettingsCard(
                          context,
                          'Performance Monitor',
                          'Monitor system performance and optimization',
                          Icons.speed,
                          () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const PerformanceScreen(),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildSettingsCard(
                          context,
                          'Performance Metrics',
                          'View detailed performance metrics and statistics',
                          Icons.analytics,
                          () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const PerformanceMetricsScreen(),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildSettingsCard(
                          context,
                          'Background Settings',
                          'Customize app background and appearance',
                          Icons.image,
                          () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const BackgroundSettingsScreen(),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildSettingsCard(
                          context,
                          'Machine Portal Settings',
                          CompanyConfig.instance.profile.hasOwnCloud
                              ? 'Connect this machine to your company cloud'
                              : 'Offline mode — no cloud connection',
                          Icons.settings_remote,
                          () => _showMachinePortalSettings(context),
                        ),
                        const SizedBox(height: 16),
                        _buildSettingsCard(
                          context,
                          'System Information',
                          'View system details and version',
                          Icons.info,
                          () {
                            // Show system info dialog
                          },
                        ),
                        const SizedBox(height: 24),
                        _section('Help'),
                        _buildSettingsCard(
                          context,
                          'Contact support',
                          DeveloperContact.developerEmail,
                          Icons.support_agent,
                          () async {
                            // Copied rather than launched: a dealership PC
                            // often has no mail client configured, and a
                            // mailto: that silently does nothing is worse
                            // than an address on the clipboard.
                            await Clipboard.setData(
                              const ClipboardData(
                                text: DeveloperContact.developerEmail,
                              ),
                            );
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'support@7void.uk copied to the clipboard',
                                ),
                              ),
                            );
                          },
                        ),
                      ],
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

  Widget _section(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        title,
        style: GoogleFonts.poppins(
          color: GlassLiquidTheme.textSecondary,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.6,
        ),
      ),
    );
  }

  void _showMachinePortalSettings(BuildContext context) {
    final relay = MachineRelayService();
    final idController = TextEditingController(text: relay.machineId);
    final pwdController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A1A),
        title: Text('Machine Portal Settings', style: TextStyle(color: GlassLiquidTheme.textPrimary)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: idController,
              style: TextStyle(color: GlassLiquidTheme.textPrimary),
              decoration: InputDecoration(
                labelText: 'Machine ID (e.g. M001)',
                labelStyle: TextStyle(color: GlassLiquidTheme.textSecondary),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: pwdController,
              obscureText: true,
              style: TextStyle(color: GlassLiquidTheme.textPrimary),
              decoration: InputDecoration(
                labelText: 'Machine Password',
                labelStyle: TextStyle(color: GlassLiquidTheme.textSecondary),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              CompanyConfig.instance.profile.hasOwnCloud
                  ? 'Relay URL: ${CompanyConfig.instance.profile.cloudApiUrl}'
                  : 'Offline mode — cloud relay is disabled',
              style: TextStyle(color: GlassLiquidTheme.textTertiary, fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (idController.text.isNotEmpty && pwdController.text.isNotEmpty) {
                await relay.updateConfig(
                  machineId: idController.text.trim(),
                  password: pwdController.text.trim(),
                );
                if (context.mounted) Navigator.pop(context);
              }
            },
            child: const Text('Save & Connect'),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsCard(
    BuildContext context,
    String title,
    String description,
    IconData icon,
    VoidCallback onTap,
  ) {
    return GlassContainer(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: GlassLiquidTheme.accentBlue.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  icon,
                  color: GlassLiquidTheme.accentBlue,
                  size: 24,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
            Text(
                      title,
                      style: GoogleFonts.poppins(
                fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: GlassLiquidTheme.textPrimary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        color: GlassLiquidTheme.textSecondary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.arrow_forward_ios,
                color: Colors.white60,
                size: 16,
              ),
            ],
          ),
        ),
      ),
    );
  }
}