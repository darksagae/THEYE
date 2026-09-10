import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theye_ui/theme.dart';

import '../services/auth_service.dart';

/// PIN for Payments, Demand Letters, Reminders, Reports, and Settings.
///
/// Set from Company Profile, by an admin only -- see [showChangeDialog].
/// Everything else about the tabs stays on the sidebar; this only guards
/// what a click on one of those lands on.
class AccessGate {
  AccessGate._();

  static const String defaultCode = '235711';
  static const String _prefsKey = 'theye_access_code';

  static Future<String> currentCode() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_prefsKey)?.trim() ?? '';
    return stored.isEmpty ? defaultCode : stored;
  }

  static Future<void> setCode(String code) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, code.trim());
  }

  static Future<bool> prompt(BuildContext context) async {
    final expected = await currentCode();
    if (!context.mounted) return false;
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: GlassLiquidTheme.surfaceDialog,
          title: Text(
            'Access Code',
            style: GoogleFonts.poppins(
                color: GlassLiquidTheme.textPrimary, fontWeight: FontWeight.bold),
          ),
          content: TextField(
            controller: controller,
            obscureText: true,
            keyboardType: TextInputType.number,
            autofocus: true,
            style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary, fontSize: 18),
            decoration: InputDecoration(
              hintText: 'Enter access code',
              hintStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textTertiary),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Colors.white24),
              ),
            ),
            onSubmitted: (value) {
              if (value == expected) {
                Navigator.of(ctx).pop(true);
              } else {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(
                    content: Text('Incorrect access code',
                        style: GoogleFonts.poppins()),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('Cancel',
                  style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary)),
            ),
            TextButton(
              onPressed: () {
                if (controller.text == expected) {
                  Navigator.of(ctx).pop(true);
                } else {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(
                      content: Text('Incorrect access code',
                          style: GoogleFonts.poppins()),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              },
              child: Text('OK', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary)),
            ),
          ],
        );
      },
    );
    return ok ?? false;
  }

  /// Opens the change-code dialog -- refused outright for anyone signed in
  /// as a plain user. This is the "ultimate" in "only the admin has ultimate
  /// changes": knowing the current code is not enough on its own, because
  /// staff working the four gated screens day to day are exactly who is
  /// most likely to know it.
  static Future<void> showChangeDialog(BuildContext context) async {
    if (!await AuthService().isCurrentUserAdmin()) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Only an admin can change the access code',
                style: GoogleFonts.poppins()),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }
    if (!context.mounted) return;

    final current = TextEditingController();
    final next = TextEditingController();
    final confirm = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: GlassLiquidTheme.surfaceDialog,
          title: Text(
            'Access code',
            style: GoogleFonts.poppins(
                color: GlassLiquidTheme.textPrimary, fontWeight: FontWeight.bold),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Protects Payments, Demand Letters, Reminders, Reports, and Settings.',
                style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 16),
              _field(current, 'Current code'),
              const SizedBox(height: 12),
              _field(next, 'New code'),
              const SizedBox(height: 12),
              _field(confirm, 'Confirm new code'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel',
                  style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary)),
            ),
            TextButton(
              onPressed: () async {
                final expected = await currentCode();
                if (current.text != expected) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(
                        content: Text('Current code is incorrect',
                            style: GoogleFonts.poppins()),
                        backgroundColor: Colors.red,
                      ),
                    );
                  }
                  return;
                }
                if (next.text.trim().length < 4) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(
                        content: Text('New code must be at least 4 digits',
                            style: GoogleFonts.poppins()),
                        backgroundColor: Colors.red,
                      ),
                    );
                  }
                  return;
                }
                if (next.text != confirm.text) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(
                        content: Text('New codes do not match',
                            style: GoogleFonts.poppins()),
                        backgroundColor: Colors.red,
                      ),
                    );
                  }
                  return;
                }
                await setCode(next.text.trim());
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Access code updated',
                          style: GoogleFonts.poppins()),
                      backgroundColor: Colors.green,
                    ),
                  );
                }
              },
              child: Text('Save',
                  style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary)),
            ),
          ],
        );
      },
    );
  }

  static Widget _field(TextEditingController c, String label) {
    return TextField(
      controller: c,
      obscureText: true,
      keyboardType: TextInputType.number,
      style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary),
        border: const OutlineInputBorder(),
      ),
    );
  }
}
