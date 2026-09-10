import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:file_picker/file_picker.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theme.dart';
import '../widgets/glass_container.dart';
import '../database/database_helper.dart';
import '../models/invoice.dart';
import '../models/vehicle.dart';
import '../services/company/company_config.dart';
import '../services/data_management/data_management_service.dart';
import '../services/backup_service.dart';
import '../services/vehicle_service.dart';
import '../utils/uganda_formatters.dart';

class DataManagementScreen extends StatefulWidget {
  const DataManagementScreen({super.key});

  @override
  State<DataManagementScreen> createState() => _DataManagementScreenState();
}

class _DataManagementScreenState extends State<DataManagementScreen> {
  final DataManagementService _dataService = DataManagementService();
  Map<String, dynamic>? _databaseStats;
  bool _isLoading = false;

  bool _autoBackupEnabled = true;
  DateTime? _autoBackupLastRun;
  String _autoBackupFolder = '';
  bool _autoBackupRunning = false;

  @override
  void initState() {
    super.initState();
    _loadDatabaseStats();
    _loadAutoBackupStatus();
  }

  Future<void> _loadAutoBackupStatus() async {
    final enabled = await BackupService.isEnabled();
    final last = await BackupService.lastRunAt();
    final override = await BackupService.folderOverride();
    if (!mounted) return;
    setState(() {
      _autoBackupEnabled = enabled;
      _autoBackupLastRun = last;
      _autoBackupFolder = override;
    });
  }

  void _loadDatabaseStats() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final stats = await _dataService.getDatabaseStatistics();
      setState(() {
        _databaseStats = stats;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error loading database stats: ${e.toString()}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: FaIcon(FontAwesomeIcons.arrowLeft, color: GlassLiquidTheme.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Data Management',
          style: GoogleFonts.poppins(
            color: GlassLiquidTheme.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: Container(
        decoration: BoxDecoration(
          color: GlassLiquidTheme.currentBackground,
        ),
        child: SafeArea(
          child: Column(
            children: [
              _buildHeader(),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      _buildDatabaseStats(),
                      const SizedBox(height: 24),
                      _buildBackupRestoreSection(),
                      const SizedBox(height: 24),
                      _buildAutomaticBackupSection(),
                      const SizedBox(height: 24),
                      _buildImportExportSection(),
                      const SizedBox(height: 24),
                      _buildDataValidationSection(),
                      const SizedBox(height: 24),
                      _buildDataCleanupSection(),
                      const SizedBox(height: 24),
                      _buildVehicleManagementSection(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.all(24),
      child: Row(
        children: [
          Icon(
            FontAwesomeIcons.database,
            color: GlassLiquidTheme.textPrimary,
            size: 28,
          ),
          const SizedBox(width: 16),
          Text(
            'Data Management',
            style: GoogleFonts.poppins(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: GlassLiquidTheme.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDatabaseStats() {
    return GlassContainer(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Database Statistics',
            style: GoogleFonts.poppins(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: GlassLiquidTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 16),
          if (_isLoading)
            const Center(child: CircularProgressIndicator())
          else if (_databaseStats != null) ...[
            _buildStatRow('Customers', _databaseStats!['customerCount'].toString()),
            _buildStatRow('Vehicles', _databaseStats!['vehicleCount'].toString()),
            _buildStatRow('Invoices', _databaseStats!['invoiceCount'].toString()),
            _buildStatRow('Payments', _databaseStats!['paymentCount'].toString()),
            _buildStatRow('Reminders', _databaseStats!['reminderCount'].toString()),
            _buildStatRow('Demand Letters', _databaseStats!['letterCount'].toString()),
            Divider(color: GlassLiquidTheme.borderStandard),
            _buildStatRow('Total Revenue', UgandaFormatters.formatCurrency(_databaseStats!['totalRevenue'])),
            _buildStatRow('Total Paid', UgandaFormatters.formatCurrency(_databaseStats!['totalPaid'])),
            _buildStatRow('Outstanding', UgandaFormatters.formatCurrency(_databaseStats!['outstanding'])),
            _buildStatRow('Database Size', '${(_databaseStats!['databaseSize'] / 1024).toStringAsFixed(1)} KB'),
          ] else
            const Text('Failed to load statistics', style: TextStyle(color: Colors.red)),
        ],
      ),
    );
  }

  Widget _buildStatRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: GoogleFonts.poppins(
              color: GlassLiquidTheme.textSecondary,
              fontSize: 14,
            ),
          ),
          Text(
            value,
            style: GoogleFonts.poppins(
              color: GlassLiquidTheme.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBackupRestoreSection() {
    return GlassContainer(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Backup & Restore',
            style: GoogleFonts.poppins(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: GlassLiquidTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _buildActionButton(
                  'Create Backup',
                  FontAwesomeIcons.download,
                  GlassLiquidTheme.accentBlue,
                  () => _createBackup(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildActionButton(
                  'Restore Data',
                  FontAwesomeIcons.upload,
                  Colors.green,
                  () => _restoreData(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAutomaticBackupSection() {
    final lastRun = _autoBackupLastRun;
    final statusText = lastRun == null
        ? 'No backup yet'
        : 'Last backup: ${_formatAgo(lastRun)}';
    final folderText = _autoBackupFolder.isEmpty
        ? 'Auto-detected (OneDrive, if signed in on this PC)'
        : _autoBackupFolder;

    return GlassContainer(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Automatic Backup',
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: GlassLiquidTheme.textPrimary,
                  ),
                ),
              ),
              Switch(
                value: _autoBackupEnabled,
                activeColor: GlassLiquidTheme.accentBlue,
                onChanged: (value) async {
                  await BackupService.setEnabled(value);
                  setState(() => _autoBackupEnabled = value);
                },
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'A copy of the database and a full Excel workbook, written to a '
            'local folder once a day -- point that folder at a synced '
            'OneDrive and both back themselves up automatically.',
            style: GoogleFonts.poppins(
              fontSize: 13,
              color: GlassLiquidTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            statusText,
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: GlassLiquidTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            folderText,
            style: GoogleFonts.poppins(
              fontSize: 12,
              color: GlassLiquidTheme.textTertiary,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _buildActionButton(
                  _autoBackupRunning ? 'Backing up…' : 'Backup Now',
                  FontAwesomeIcons.cloudArrowUp,
                  Colors.green,
                  _autoBackupRunning ? () {} : () => _runAutoBackupNow(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildActionButton(
                  'Change Folder',
                  FontAwesomeIcons.folderOpen,
                  Colors.orange,
                  () => _changeAutoBackupFolder(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _formatAgo(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} h ago';
    return '${d.inDays} day${d.inDays == 1 ? '' : 's'} ago';
  }

  Future<void> _runAutoBackupNow() async {
    setState(() => _autoBackupRunning = true);
    try {
      final result = await BackupService.runNow();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Backup saved to ${result.folder}'),
          backgroundColor: Colors.green,
          duration: const Duration(seconds: 4),
        ),
      );
      await _loadAutoBackupStatus();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Backup failed: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _autoBackupRunning = false);
    }
  }

  Future<void> _changeAutoBackupFolder() async {
    final controller = TextEditingController(text: _autoBackupFolder);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: GlassLiquidTheme.surfaceDialog,
        title: Text('Backup Folder', style: TextStyle(color: GlassLiquidTheme.textPrimary)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Leave blank to auto-detect OneDrive. Set this to the exact '
              'OneDrive-synced folder on this PC to be sure.',
              style: GoogleFonts.poppins(fontSize: 12, color: GlassLiquidTheme.textSecondary),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              style: TextStyle(color: GlassLiquidTheme.textPrimary),
              decoration: InputDecoration(
                labelText: 'Folder path',
                labelStyle: TextStyle(color: GlassLiquidTheme.textSecondary),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result == null) return;
    await BackupService.setFolderOverride(result);
    await _loadAutoBackupStatus();
  }

  Widget _buildImportExportSection() {
    return GlassContainer(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Import & Export',
            style: GoogleFonts.poppins(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: GlassLiquidTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _buildActionButton(
                  'Export Customers',
                  FontAwesomeIcons.users,
                  Colors.orange,
                  () => _exportData('customers'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildActionButton(
                  'Export Vehicles',
                  FontAwesomeIcons.car,
                  Colors.purple,
                  () => _exportData('vehicles'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildActionButton(
                  'Export Invoices',
                  FontAwesomeIcons.fileInvoice,
                  GlassLiquidTheme.accentBlue,
                  () => _exportData('invoices'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildActionButton(
                  'Import Data',
                  FontAwesomeIcons.fileImport,
                  Colors.green,
                  () => _importData(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDataValidationSection() {
    return GlassContainer(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Data Validation',
            style: GoogleFonts.poppins(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: GlassLiquidTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _buildActionButton(
                  'Validate Data',
                  FontAwesomeIcons.circleCheck,
                  GlassLiquidTheme.accentBlue,
                  () => _validateData(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildActionButton(
                  'Refresh Stats',
                  FontAwesomeIcons.arrowsRotate,
                  Colors.orange,
                  () => _loadDatabaseStats(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDataCleanupSection() {
    return GlassContainer(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Data Cleanup',
            style: GoogleFonts.poppins(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: GlassLiquidTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _buildActionButton(
                  'Cleanup Data',
                  FontAwesomeIcons.broom,
                  Colors.red,
                  () => _cleanupData(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton(String title, IconData icon, Color color, VoidCallback onTap) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: color.withOpacity(0.1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: color.withOpacity(0.3),
              width: 1,
            ),
          ),
          child: Column(
            children: [
              FaIcon(
                icon,
                color: color,
                size: 24,
              ),
              const SizedBox(height: 8),
              Text(
                title,
                style: GoogleFonts.poppins(
                  color: GlassLiquidTheme.textPrimary,
                  fontWeight: FontWeight.w500,
                  fontSize: 12,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _createBackup() async {
    try {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Creating backup...'),
          backgroundColor: GlassLiquidTheme.accentBlue,
        ),
      );

      final filePath = await _dataService.backupAllData();
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Backup created successfully!\nSaved to: $filePath'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 5),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error creating backup: ${e.toString()}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _restoreData() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );

      if (result != null && result.files.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Restoring data...'),
            backgroundColor: GlassLiquidTheme.accentBlue,
          ),
        );

        final success = await _dataService.restoreData(result.files.first.path!);
        
        if (mounted) {
          if (success) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Data restored successfully!'),
                backgroundColor: Colors.green,
              ),
            );
            _loadDatabaseStats();
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Failed to restore data'),
                backgroundColor: Colors.red,
              ),
            );
          }
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error restoring data: ${e.toString()}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _exportData(String dataType) async {
    try {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Exporting $dataType...'),
          backgroundColor: GlassLiquidTheme.accentBlue,
        ),
      );

      final filePath = await _dataService.exportToCSV(dataType);
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$dataType exported successfully!\nSaved to: $filePath'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 5),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error exporting $dataType: ${e.toString()}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _importData() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv'],
      );

      if (result != null && result.files.isNotEmpty) {
        // Show dialog to select data type
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Select Data Type'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: Text('Customers'),
                  onTap: () {
                    Navigator.pop(context);
                    _importDataFromCSV(result.files.first.path!, 'customers');
                  },
                ),
                ListTile(
                  title: Text('Vehicles'),
                  onTap: () {
                    Navigator.pop(context);
                    _importDataFromCSV(result.files.first.path!, 'vehicles');
                  },
                ),
                ListTile(
                  title: Text('Invoices'),
                  onTap: () {
                    Navigator.pop(context);
                    _importDataFromCSV(result.files.first.path!, 'invoices');
                  },
                ),
                ListTile(
                  title: Text('Payments'),
                  onTap: () {
                    Navigator.pop(context);
                    _importDataFromCSV(result.files.first.path!, 'payments');
                  },
                ),
              ],
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error importing data: ${e.toString()}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _importDataFromCSV(String filePath, String dataType) async {
    try {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Importing $dataType...'),
          backgroundColor: GlassLiquidTheme.accentBlue,
        ),
      );

      final success = await _dataService.importFromCSV(filePath, dataType);
      
      if (mounted) {
        if (success) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('$dataType imported successfully!'),
              backgroundColor: Colors.green,
            ),
          );
          _loadDatabaseStats();
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to import $dataType'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error importing $dataType: ${e.toString()}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _validateData() async {
    try {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Validating data...'),
          backgroundColor: GlassLiquidTheme.accentBlue,
        ),
      );

      final result = await _dataService.validateDataIntegrity();
      
      if (mounted) {
        if (result['isValid']) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Data validation passed! No issues found.'),
              backgroundColor: Colors.green,
            ),
          );
        } else {
          showDialog(
            context: context,
            builder: (context) => AlertDialog(
              title: Text('Data Validation Results'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Found ${result['issueCount']} issues:'),
                  const SizedBox(height: 8),
                  ...result['issues'].map<Widget>((issue) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text('• $issue', style: TextStyle(color: Colors.red)),
                  )),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text('Close'),
                ),
                TextButton(
                  onPressed: () {
                    Navigator.pop(context);
                    _cleanupData();
                  },
                  child: Text('Cleanup Data'),
                ),
              ],
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error validating data: ${e.toString()}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _cleanupData() async {
    try {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Cleaning up data...'),
          backgroundColor: GlassLiquidTheme.accentBlue,
        ),
      );

      final success = await _dataService.cleanupData();
      
      if (mounted) {
        if (success) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Data cleanup completed successfully!'),
              backgroundColor: Colors.green,
            ),
          );
          _loadDatabaseStats();
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to cleanup data'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error cleaning up data: ${e.toString()}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Widget _buildVehicleManagementSection() {
    return GlassContainer(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Vehicle Management',
            style: GoogleFonts.poppins(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: GlassLiquidTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _buildActionButton(
                  'Update Vehicle Status',
                  FontAwesomeIcons.car,
                  GlassLiquidTheme.accentBlue,
                  () => _updateVehicleStatus(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildActionButton(
                  'Bulk Vehicle Import',
                  FontAwesomeIcons.fileImport,
                  Colors.green,
                  () => _bulkVehicleImport(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildActionButton(
                  'Vehicle Analytics',
                  FontAwesomeIcons.chartLine,
                  Colors.purple,
                  () => _showVehicleAnalytics(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildActionButton(
                  'Inventory Report',
                  FontAwesomeIcons.warehouse,
                  Colors.orange,
                  () => _generateInventoryReport(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Marks a vehicle Sold once an invoice exists for it.
  ///
  /// The button used to claim this happened unconditionally -- "This would
  /// update vehicle statuses based on sales. For now, just show a success
  /// message" -- without reading or writing a single row. A vehicle is
  /// considered sold once any non-cancelled invoice references it
  /// (`invoices.vehicleId`); a cancelled sale leaves the vehicle as it was,
  /// same as a car that came back off a fallen-through deal.
  void _updateVehicleStatus() async {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Checking vehicle statuses against invoices...'),
        backgroundColor: GlassLiquidTheme.accentBlue,
      ),
    );

    try {
      final db = await DatabaseHelper().database;
      final rows = await db.rawQuery('''
        SELECT DISTINCT vehicleId FROM invoices
        WHERE vehicleId IS NOT NULL AND status != ${InvoiceStatus.cancelled.index}
      ''');

      var updated = 0;
      for (final row in rows) {
        final vehicleId = row['vehicleId'] as int?;
        if (vehicleId == null) continue;
        final vehicle = await VehicleService().getVehicleById(vehicleId);
        if (vehicle == null || vehicle.status == VehicleStatus.sold) continue;
        await VehicleService().updateVehicleStatus(vehicleId, VehicleStatus.sold);
        updated++;
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(updated == 0
              ? 'Every vehicle status already matches its invoices'
              : 'Marked $updated vehicle${updated == 1 ? '' : 's'} Sold'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error updating vehicle statuses: ${e.toString()}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _bulkVehicleImport() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv'],
      );

      if (result != null && result.files.isNotEmpty) {
        final filePath = result.files.first.path!;
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Importing vehicles from CSV...'),
            backgroundColor: GlassLiquidTheme.accentBlue,
          ),
        );

        final success = await _dataService.importFromCSV(filePath, 'vehicles');
        
        if (mounted) {
          if (success) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Vehicles imported successfully!'),
                backgroundColor: Colors.green,
              ),
            );
            _loadDatabaseStats();
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Failed to import vehicles'),
                backgroundColor: Colors.red,
              ),
            );
          }
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error importing vehicles: ${e.toString()}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  /// Shows real numbers from [VehicleService.getVehicleStatistics] in a
  /// dialog. The button used to skip straight from "Generating..." to
  /// "generated successfully!" without reading the database at all.
  void _showVehicleAnalytics() async {
    try {
      final stats = await VehicleService().getVehicleStatistics();
      if (!mounted) return;

      final statusCounts = stats['statusCounts'] as Map<String, int>;
      final usd = NumberFormat.currency(symbol: '\$', decimalDigits: 0);

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: GlassLiquidTheme.surfaceDialog,
          title: Text('Vehicle Analytics',
              style: GoogleFonts.poppins(
                  color: GlassLiquidTheme.textPrimary, fontWeight: FontWeight.bold)),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _statRow('Total vehicles', '${stats['total']}'),
                _statRow('In stock', '${statusCounts['inStock'] ?? 0}'),
                _statRow('Reserved', '${statusCounts['reserved'] ?? 0}'),
                _statRow('Sold', '${statusCounts['sold'] ?? 0}'),
                _statRow('Out of stock', '${statusCounts['outOfStock'] ?? 0}'),
                const Divider(height: 24),
                _statRow('Average price (in stock)', usd.format(stats['averagePrice'])),
                _statRow('Total inventory value (in stock)', usd.format(stats['totalValue'])),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Close', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary)),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error generating vehicle analytics: ${e.toString()}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Widget _statRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary, fontSize: 13)),
          Text(value,
              style: GoogleFonts.poppins(
                  color: GlassLiquidTheme.textPrimary, fontWeight: FontWeight.w600, fontSize: 13)),
        ],
      ),
    );
  }

  /// Writes an Excel workbook of what is actually still on the lot --
  /// in-stock and reserved vehicles, not the whole vehicles table -- and
  /// opens it. The button used to claim this unconditionally, without
  /// writing a file: "This would generate an inventory report."
  void _generateInventoryReport() async {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Generating inventory report...'),
        backgroundColor: GlassLiquidTheme.accentBlue,
      ),
    );

    try {
      final vehicles = (await VehicleService().getAllVehicles())
          .where((v) => v.status == VehicleStatus.inStock || v.status == VehicleStatus.reserved)
          .toList();

      final workbook = Excel.createExcel();
      final sheet = workbook['Inventory'];
      const headers = [
        'Stock No', 'Make', 'Model', 'Year', 'Color', 'Mileage',
        'Price (USD)', 'Price (UGX)', 'Status', 'Added',
      ];
      for (var c = 0; c < headers.length; c++) {
        sheet.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0)).value =
            TextCellValue(headers[c]);
        sheet.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0)).cellStyle =
            CellStyle(bold: true);
      }
      for (var r = 0; r < vehicles.length; r++) {
        final v = vehicles[r];
        final row = r + 1;
        final values = [
          v.stockNo, v.make, v.model, v.year.toString(), v.color, v.mileage.toString(),
          v.priceUSD.toStringAsFixed(0), v.priceUGX.toStringAsFixed(0),
          v.status.name, UgandaFormatters.formatDate(v.createdAt),
        ];
        for (var c = 0; c < values.length; c++) {
          sheet.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: row)).value =
              TextCellValue(values[c]);
        }
      }
      if (workbook.sheets.containsKey('Sheet1')) workbook.delete('Sheet1');

      final bytes = workbook.save();
      if (bytes == null) throw Exception('Failed to generate the workbook');

      final directory = await getApplicationDocumentsDirectory();
      final fileName =
          '${CompanyConfig.instance.fileSlug}_Inventory_${DateTime.now().millisecondsSinceEpoch}.xlsx';
      final filePath = '${directory.path}/$fileName';
      await File(filePath).writeAsBytes(bytes);

      if (!mounted) return;
      try {
        await OpenFilex.open(filePath);
      } catch (_) {
        // Saved either way; the snackbar below still names where it went.
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(vehicles.isEmpty
              ? 'Nothing in stock right now -- an empty inventory report was still saved to: $filePath'
              : 'Inventory report (${vehicles.length} vehicle${vehicles.length == 1 ? '' : 's'}) saved to: $filePath'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error generating inventory report: ${e.toString()}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }
}

