import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/auth_service.dart';
import '../services/company/branding_push_service.dart';
import '../services/company/company_config.dart';
import '../utils/access_gate.dart';
import '../widgets/company_logo.dart';

/// Post-setup editor for the branding the wizard collected.
///
/// The wizard's closing screen tells the buyer they can change these later
/// under Settings → Company profile, so this is that screen: change the logo,
/// name, tagline and contact block without re-running first-run setup.
class CompanyProfileScreen extends StatefulWidget {
  const CompanyProfileScreen({super.key});

  @override
  State<CompanyProfileScreen> createState() => _CompanyProfileScreenState();
}

class _CompanyProfileScreenState extends State<CompanyProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _config = CompanyConfig.instance;
  late final CompanyProfile _profile = _config.profile;
  bool _saving = false;
  bool _dirty = false;
  bool _isAdmin = false;

  static const _bg = Color(0xFF0A0A0A);
  static const _card = Color(0xFF16181D);

  @override
  void initState() {
    super.initState();
    AuthService().isCurrentUserAdmin().then((v) {
      if (mounted) setState(() => _isAdmin = v);
    });
  }

  Future<void> _replaceLogo() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['png', 'jpg', 'jpeg'],
    );
    final path = res?.files.single.path;
    if (path == null) return;

    try {
      await _config.setLogoImage(path);
      await _config.save();
      unawaited(BrandingPushService.instance.push());
      if (mounted) {
        setState(() {});
        _toast('Logo updated everywhere, including new invoices.');
      }
    } catch (e) {
      if (mounted) _toast('Could not update the logo: $e', error: true);
    }
  }

  Future<void> _removeLogo() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _card,
        title: const Text('Remove logo?', style: TextStyle(color: Colors.white)),
        content: const Text(
          'Screens and invoices will show your company initials until you '
          'upload a new logo.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove', style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await _config.clearLogoImage();
    await _config.save();
    unawaited(BrandingPushService.instance.push());
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      await _config.save();
      // Name changes move the initials placeholder and the PDF filename slug.
      _config.brandingRevision.value++;
      unawaited(BrandingPushService.instance.push());
      if (mounted) {
        setState(() {
          _saving = false;
          _dirty = false;
        });
        _toast('Company profile saved.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        _toast('Could not save: $e', error: true);
      }
    }
  }

  void _toast(String msg, {bool error = false}) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg),
        backgroundColor: error ? Colors.red.shade700 : Colors.green.shade700,
      ));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        foregroundColor: Colors.white,
        title: Text('Company profile',
            style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          onChanged: () => setState(() => _dirty = true),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              _logoCard(),
              const SizedBox(height: 24),
              _passcodeCard(),
              const SizedBox(height: 24),
              _field(
                label: 'Company name',
                initial: _profile.companyName,
                validator: CompanyConfig.validateCompanyName,
                onChanged: (v) => _profile.companyName = v.trim(),
              ),
              _field(
                label: 'Tagline',
                initial: _profile.tagline,
                onChanged: (v) => _profile.tagline = v.trim(),
              ),
              _field(
                label: 'Address line',
                initial: _profile.addressLine,
                onChanged: (v) => _profile.addressLine = v.trim(),
              ),
              Row(children: [
                Expanded(
                  child: _field(
                    label: 'Phone 1',
                    initial: _profile.phone1,
                    onChanged: (v) => _profile.phone1 = v.trim(),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _field(
                    label: 'Phone 2',
                    initial: _profile.phone2,
                    onChanged: (v) => _profile.phone2 = v.trim(),
                  ),
                ),
              ]),
              _field(
                label: 'Email',
                initial: _profile.email,
                onChanged: (v) => _profile.email = v.trim(),
              ),
              _field(
                label: 'Default TT charge (USD)',
                initial: _profile.ttChargeUsd.toStringAsFixed(2),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                validator: (v) {
                  final parsed = double.tryParse((v ?? '').trim());
                  if (parsed == null) return 'Enter an amount, e.g. 40.00';
                  if (parsed < 0) return 'TT charge cannot be negative';
                  return null;
                },
                onChanged: (v) {
                  final parsed = double.tryParse(v.trim());
                  if (parsed != null && parsed >= 0) {
                    _profile.ttChargeUsd = parsed;
                  }
                },
              ),
              const SizedBox(height: 24),
              SizedBox(
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: _saving || !_dirty ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save),
                  label: Text(_saving ? 'Saving…' : 'Save changes'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _logoCard() {
    final hasLogo = _profile.logoPath.isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        children: [
          Container(
            width: 120,
            height: 120,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white10,
              borderRadius: BorderRadius.circular(12),
            ),
            // Reads through CompanyConfig, so it updates the moment the
            // replacement lands — same source as the title bar and invoices.
            child: const CompanyLogo(width: 100, height: 100),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Company logo',
                    style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text(
                  hasLogo
                      ? 'Shown on every screen, the invoice header and the '
                          'invoice watermark.'
                      : 'No logo set — screens show your initials. '
                          '${CompanyConfig.logoSpec}',
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
                const SizedBox(height: 14),
                Row(children: [
                  ElevatedButton.icon(
                    onPressed: _replaceLogo,
                    icon: const Icon(Icons.upload, size: 18),
                    label: Text(hasLogo ? 'Replace logo' : 'Upload logo'),
                  ),
                  if (hasLogo) ...[
                    const SizedBox(width: 12),
                    TextButton.icon(
                      onPressed: _removeLogo,
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Remove'),
                      style: TextButton.styleFrom(
                          foregroundColor: Colors.redAccent),
                    ),
                  ],
                ]),
                if (hasLogo) ...[
                  const SizedBox(height: 8),
                  Text(
                    File(_profile.logoPath).existsSync()
                        ? 'Stored in your company profile folder.'
                        : '⚠ The saved logo file is missing — upload it again.',
                    style: const TextStyle(color: Colors.white38, fontSize: 11),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The PIN that guards Payments, Demand Letters, Reminders and Reports --
  /// see `utils/access_gate.dart`. Saves itself the moment it changes, same
  /// as the logo above it, so it sits outside the Form/`_dirty` tracking the
  /// text fields below use.
  Widget _passcodeCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white10,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.lock_outline, color: Colors.white70),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Access passcode',
                    style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text(
                  'Asked for once per visit to Payments, Demand Letters, '
                  'Reminders or Reports. This is the one place it can be '
                  'changed, and only an admin account can change it.',
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
                const SizedBox(height: 14),
                if (_isAdmin)
                  ElevatedButton.icon(
                    onPressed: () => AccessGate.showChangeDialog(context),
                    icon: const Icon(Icons.password, size: 18),
                    label: const Text('Change passcode'),
                  )
                else
                  Text(
                    'Signed in as a staff account — ask an admin to change it.',
                    style: const TextStyle(
                        color: Colors.white38,
                        fontSize: 11,
                        fontStyle: FontStyle.italic),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _field({
    required String label,
    required String initial,
    required void Function(String) onChanged,
    String? Function(String?)? validator,
    TextInputType? keyboardType,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextFormField(
        initialValue: initial,
        style: const TextStyle(color: Colors.white),
        keyboardType: keyboardType,
        validator: validator,
        onChanged: onChanged,
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(color: Colors.white54),
          filled: true,
          fillColor: _card,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Colors.white12),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Colors.white38),
          ),
        ),
      ),
    );
  }
}
