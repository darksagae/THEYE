import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'company_logo.dart';
import 'glass_container.dart';
import 'glass_liquid_theme.dart';

/// Choose the company's logo, and see it.
///
/// This exists because the four products built on this package shipped with no
/// way to set a logo at all: the wizard never asked, no screen offered it, and
/// `PosConfig.importLogo` was unreachable from any UI. Every one of these
/// products is sold on "your name and your logo on every document", so that was
/// the whole premise undelivered.
///
/// Two routes in, deliberately:
///
///  - the native file dialog, matching what the shipped products do; and
///  - a plain path field, because the native dialog on Linux shells out to
///    zenity, which a minimal kiosk box — exactly where a till lands — often
///    does not have. Without the fallback the logo becomes unsettable on the
///    machines most likely to need it set remotely.
class LogoPicker extends StatefulWidget {
  const LogoPicker({
    super.key,
    required this.onImport,
    required this.loadBytes,
    this.initials = '',
    this.fallbackIcon,
    this.specText,
    this.onChanged,
    this.label = 'logo',
  });

  /// Copies the chosen file into the product's own folder. Each product hands
  /// over its own config's importer — this widget knows nothing about either.
  final Future<void> Function(String sourcePath) onImport;

  /// Current logo bytes, or null when none is set.
  final Future<Uint8List?> Function() loadBytes;

  final String initials;
  final IconData? fallbackIcon;

  /// e.g. "PNG with transparent background, square, 512x512 minimum".
  final String? specText;

  /// Called after a successful import, so a wizard step can re-validate.
  final VoidCallback? onChanged;

  /// What this picker is choosing, lower case — e.g. 'logo' or 'login image'.
  /// Only changes the wording; everything else about the widget is identical
  /// whichever image it is picking.
  final String label;

  @override
  State<LogoPicker> createState() => _LogoPickerState();
}

String _titleCase(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

class _LogoPickerState extends State<LogoPicker> {
  final _path = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  Future<void> _import(String sourcePath) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final file = File(sourcePath);
    if (!await file.exists()) {
      setState(() {
        _busy = false;
        _error = 'No file at that path';
      });
      return;
    }
    // A logo far over the documented size is nearly always a photo pasted in by
    // mistake, and it ends up scaled into every receipt.
    final bytes = await file.length();
    if (bytes > 4 * 1024 * 1024) {
      setState(() {
        _busy = false;
        _error = 'That file is ${(bytes / 1048576).toStringAsFixed(1)} MB. '
            'Logos should be under 1 MB.';
      });
      return;
    }
    await widget.onImport(sourcePath);
    if (!mounted) return;
    setState(() => _busy = false);
    await _refresh();
    widget.onChanged?.call();
  }

  Future<void> _browse() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
      );
      final path = result?.files.single.path;
      if (path != null) await _import(path);
    } catch (e) {
      // No zenity, no portal — say so and point at the field below rather than
      // leaving a button that silently does nothing.
      if (mounted) {
        setState(
          () => _error = 'No file dialog available here. Paste the path below.',
        );
      }
    }
  }

  bool _hasLogo = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final bytes = await widget.loadBytes();
    if (mounted) setState(() => _hasLogo = bytes != null && bytes.isNotEmpty);
  }

  @override
  Widget build(BuildContext context) {
    final hasLogo = _hasLogo;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(
                  GlassLiquidTheme.radiusMedium,
                ),
                border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
              ),
              padding: const EdgeInsets.all(8),
              child: CompanyLogo(
                key: ValueKey(hasLogo),
                loadBytes: widget.loadBytes,
                initials: widget.initials,
                fallbackIcon: widget.fallbackIcon,
              ),
            ),
            const SizedBox(width: GlassLiquidTheme.spacingMedium),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    hasLogo ? '${_titleCase(widget.label)} set' : 'No ${widget.label} yet',
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: GlassLiquidTheme.textPrimary,
                    ),
                  ),
                  Text(
                    hasLogo
                        ? 'Shown on every screen and document.'
                        : 'Until one is set, screens show the company initials '
                              '— never anyone else\'s mark.',
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: GlassLiquidTheme.textTertiary,
                    ),
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingSmall),
                  GlassButton(
                    onPressed: _busy ? null : _browse,
                    child: Text(hasLogo ? 'Replace ${widget.label}' : 'Choose ${widget.label}'),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: GlassLiquidTheme.spacingMedium),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: GlassInputField(
                controller: _path,
                labelText: 'or paste a file path',
                hintText: '/home/you/logo.png',
                // Without this nothing rebuilds as the path is typed, so the
                // Import button stays disabled forever and the field looks
                // broken.
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: GlassLiquidTheme.spacingSmall),
            GlassButton(
              onPressed: _busy || _path.text.trim().isEmpty
                  ? null
                  : () => _import(_path.text.trim()),
              child: const Text('Import'),
            ),
          ],
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: GlassLiquidTheme.spacingSmall),
            child: Text(
              _error!,
              style: GoogleFonts.poppins(
                fontSize: 12,
                color: GlassLiquidTheme.error,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: GlassLiquidTheme.spacingSmall),
          child: Text(
            widget.specText ?? '',
            style: GoogleFonts.poppins(
              fontSize: 11,
              color: GlassLiquidTheme.textDisabled,
            ),
          ),
        ),
      ],
    );
  }
}
