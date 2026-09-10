import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../services/pairing_service.dart';
import '../services/remote_command_service.dart';
import 'package:theye_ui/theme.dart';
import '../services/remote_command_executor.dart';
import '../widgets/company_logo.dart';
import '../models/standard_items.dart';

class PairingLockScreen extends StatefulWidget {
  const PairingLockScreen({super.key});

  @override
  State<PairingLockScreen> createState() => _PairingLockScreenState();
}

class _PairingLockScreenState extends State<PairingLockScreen> {
  final PairingService _pairingService = PairingService();
  final RemoteCommandService _remoteService = RemoteCommandService();
  Map<String, dynamic>? _payload;
  bool _isLoading = true;
  Timer? _pollTimer;

  String? _status;
  String? _assignedClientName;

  @override
  void initState() {
    super.initState();
    _loadPayload();
  }

  Future<void> _loadPayload() async {
    final data = await _pairingService.buildPairingPayload();
    
    // Check if we have internet connectivity before initializing remote service.
    //
    // `checkConnectivity` returns a *list* in connectivity_plus 6 — a machine
    // can be on Wi-Fi and Ethernet at once. Comparing that list to
    // `ConnectivityResult.none` is never equal, so `hasInternet` was
    // unconditionally true and this screen started remote services and polling
    // on a machine with no connection at all.
    final connectivityResult = await Connectivity().checkConnectivity();
    final bool hasInternet = connectivityResult
        .any((r) => r != ConnectivityResult.none);
    
    // Even if we don't have internet, we should still show the UI
    // But we won't initialize remote services or start polling
    
    setState(() {
      _payload = data;
      _isLoading = false;
    });
    
    // Initialize remote service and start polling only if we have connectivity
    if (hasInternet) {
      try {
        await _remoteService.initialize();
        _startPolling();
      } catch (e) {
        // If initialization fails, we continue without remote services
        // but still show the QR code for manual pairing when internet returns
        print('Failed to initialize remote service: $e');
      }
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      if (_payload == null) return;
      final res = await _remoteService.pollPairingApproval(deviceId: _payload!['device_id']);
      if (!mounted || res == null) return;
      final status = res['status'] as String?;
      final clientName = res['client_name'] as String?;
      setState(() {
        _status = status;
        _assignedClientName = clientName;
      });
      if (status == 'approved' && clientName != null && clientName.isNotEmpty) {
        _pollTimer?.cancel();
        // Immediately register this desktop with the approved name
        try {
          await _remoteService.registerClient(
            overrideClientName: clientName,
            overrideClientId: _payload!['device_id'],
          );
          // Force one immediate last_seen update so mobile shows live status
          await _remoteService.updateLastSeen();
          // Start background heartbeat (updates last_seen every few seconds)
          await RemoteCommandExecutor().initialize();
        } catch (_) {}
        await _pairingService.markPaired(clientName: clientName);
        if (!mounted) return;
        Navigator.of(context).pushReplacementNamed('/');
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: _isLoading
                ? const CircularProgressIndicator()
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const SizedBox(
                        height: 72,
                        child: CompanyLogo(height: 72),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        StandardItems.companyName,
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.4,
                          color: GlassLiquidTheme.textSecondary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Admin Pairing Required',
                        style: GoogleFonts.poppins(
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          color: GlassLiquidTheme.textPrimary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'This desktop is locked until an admin approves it.\nScan the QR with the mobile admin app to pair.',
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          color: GlassLiquidTheme.textSecondary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      Container(
                        decoration: BoxDecoration(
                          color: GlassLiquidTheme.glassPrimary,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: GlassLiquidTheme.glassBorder),
                        ),
                        padding: const EdgeInsets.all(16),
                        child: QrImageView(
                          data: jsonEncode(_payload),
                          version: QrVersions.auto,
                          size: 220,
                          backgroundColor: GlassLiquidTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Device ID: ${_payload!['device_id']}',
                        style: GoogleFonts.poppins(fontSize: 12, color: GlassLiquidTheme.textSecondary),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      const SizedBox(height: 12),
                      Text(
                        _status == 'approved'
                            ? 'Approved by admin. Assigning client: ${_assignedClientName ?? ''}'
                            : 'Waiting for admin approval…',
                        style: GoogleFonts.poppins(fontSize: 14, color: GlassLiquidTheme.textSecondary),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 18,
                        width: 18,
                        child: const CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 40,
                        child: ElevatedButton(
                          onPressed: () async {
                            setState(() => _isLoading = true);
                            await _pairingService.rotatePairingToken();
                            await _loadPayload();
                            setState(() => _isLoading = false);
                          },
                          child: const Text('Regenerate QR'),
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


