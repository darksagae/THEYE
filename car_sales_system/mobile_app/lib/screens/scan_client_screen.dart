import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/supabase_service.dart';
import '../config/app_branding.dart';
import '../utils/scanner_support.dart';

class ScanClientScreen extends StatefulWidget {
  const ScanClientScreen({super.key});

  @override
  State<ScanClientScreen> createState() => _ScanClientScreenState();
}

class _ScanClientScreenState extends State<ScanClientScreen> {
  final _nameController = TextEditingController();
  final _payloadController = TextEditingController();
  String? _deviceId;
  String? _token;
  Map<String, dynamic>? _scannedCompany;
  bool _approved = false;
  bool _processing = false;

  @override
  void dispose() {
    _nameController.dispose();
    _payloadController.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture cap) async {
    final codes = cap.barcodes;
    if (codes.isEmpty) return;
    final raw = codes.first.rawValue;
    if (raw == null) return;
    _handlePayload(raw);
  }

  /// Parses a pairing payload, whether it came from the camera or was pasted
  /// on a desktop build. One parser, so the two entry points cannot diverge.
  void _handlePayload(String raw) {
    if (_processing) return;
    try {
      _processing = true;
      final jsonData = json.decode(raw);
      final deviceId = jsonData['device_id']?.toString();
      final token = jsonData['token']?.toString();
      if (deviceId == null || token == null) throw Exception('Invalid QR');

      // The system publishes its company block in the pairing QR; adopt it so
      // this control panel identifies as that dealership. Older systems only
      // send 'app', so fall back to that.
      final company = jsonData['company'];
      if (company is Map) {
        _scannedCompany = Map<String, dynamic>.from(company);
      } else if (jsonData['app'] != null) {
        _scannedCompany = {'name': jsonData['app'].toString()};
      }

      setState(() {
        _deviceId = deviceId;
        _token = token;
        final scannedName = (_scannedCompany?['name'] ?? '').toString().trim();
        if (scannedName.isNotEmpty && _nameController.text.trim().isEmpty) {
          _nameController.text = scannedName;
        }
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Invalid pairing code: $e',
                style: GoogleFonts.plusJakartaSans()),
            backgroundColor: Colors.red),
      );
    } finally {
      _processing = false;
    }
  }

  Future<void> _approve() async {
    final name = _nameController.text.trim();
    if (_deviceId == null) return;
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Enter client name', style: GoogleFonts.plusJakartaSans()), backgroundColor: Colors.orange),
      );
      return;
    }
    setState(() => _approved = true);
    final ok = await SupabaseService.approveDesktopClient(deviceId: _deviceId!, clientName: name);
    if (ok && _scannedCompany != null) {
      // Rebrand the control panel to the system it just paired with.
      await AppBranding.applyFromSystem(_scannedCompany!);
    }
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _approved = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to approve client', style: GoogleFonts.plusJakartaSans()), backgroundColor: Colors.red),
      );
    }
  }

  Widget _buildScanner() => MobileScanner(
        onDetect: _onDetect,
        controller: MobileScannerController(
          detectionSpeed: DetectionSpeed.noDuplicates,
          facing: CameraFacing.back,
        ),
      );

  /// Desktop path. `mobile_scanner` ships no Linux/Windows implementation, so
  /// on those platforms the operator copies the payload out of the desktop's
  /// pairing screen (it is the same JSON the QR encodes) and pastes it here.
  Widget _buildManualEntry() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(Icons.qr_code_2_rounded,
              size: 64, color: Colors.white.withValues(alpha: 0.5)),
          const SizedBox(height: 16),
          Text(
            'No camera on this device',
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
                color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            'Open the pairing screen on the desktop system and paste its '
            'pairing code below — it is the same data the QR contains.',
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
                color: Colors.white60, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _payloadController,
            maxLines: 5,
            style: GoogleFonts.robotoMono(color: Colors.white, fontSize: 12),
            decoration: InputDecoration(
              labelText: 'Pairing code',
              hintText: '{"device_id":"…","token":"…"}',
              labelStyle: GoogleFonts.plusJakartaSans(color: Colors.white70),
              hintStyle: GoogleFonts.robotoMono(color: Colors.white24, fontSize: 11),
              enabledBorder: const OutlineInputBorder(
                  borderSide: BorderSide(color: Colors.white30)),
              focusedBorder: const OutlineInputBorder(
                  borderSide: BorderSide(color: Colors.white70)),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 48,
            child: OutlinedButton.icon(
              onPressed: _readPastedPayload,
              icon: const Icon(Icons.check),
              label: const Text('Read pairing code'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white30),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Feeds a pasted payload through exactly the same parser the camera uses,
  /// so desktop pairing and phone pairing cannot drift apart.
  void _readPastedPayload() {
    final raw = _payloadController.text.trim();
    if (raw.isEmpty) return;
    _handlePayload(raw);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: LayoutBuilder(
          builder: (context, constraints) {
            return FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                cameraScanSupported ? 'Scan Desktop QR' : 'Pair With Desktop',
                style: GoogleFonts.plusJakartaSans(color: Colors.white),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            );
          },
        ),
        backgroundColor: Colors.black,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      backgroundColor: Colors.black,
      body: Column(
        children: [
          Expanded(
            child: cameraScanSupported ? _buildScanner() : _buildManualEntry(),
          ),
          if (_deviceId != null) ...[
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Device: $_deviceId', style: GoogleFonts.plusJakartaSans(color: Colors.white70)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _nameController,
                    style: GoogleFonts.plusJakartaSans(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Client Name (admin sets)',
                      labelStyle: GoogleFonts.plusJakartaSans(color: Colors.white70),
                      enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white30)),
                      focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white70)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 48,
                    child: ElevatedButton(
                      onPressed: _approved ? null : _approve,
                      child: _approved ? const CircularProgressIndicator(color: Colors.white, strokeWidth: 2) : const Text('Approve'),
                    ),
                  ),
                ],
              ),
            )
          ],
        ],
      ),
    );
  }
}



