import 'package:flutter/material.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:theye_ui/theme.dart';

import 'guest_sign_in.dart';

/// The visitor's way in.
///
/// Deliberately a separate sheet rather than a third option on the sign-in
/// form. A guest is not signing in to *this* shop — they are signing in to
/// their own, at somebody else's counter — and putting the two on one form
/// invites a member of staff to type their counter password into the cloud
/// field and be told, confusingly, that it is wrong.
///
/// It says out loud what will and will not happen, because a shopkeeper
/// lending their machine deserves to know before they hand over the keyboard.
/// [portalUrl] comes from whichever config the calling product actually uses.
/// Five of the twelve keep their own `PosConfig`, so reading this package's
/// would be empty for them — see `GuestSignIn.begin`.
Future<bool> showGuestSignIn(
  BuildContext context, {
  required String product,
  required String portalUrl,
  required Future<Database> Function() openScratch,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => _GuestDialog(
      product: product,
      portalUrl: portalUrl,
      openScratch: openScratch,
    ),
  );
  return result ?? false;
}

class _GuestDialog extends StatefulWidget {
  const _GuestDialog({
    required this.product,
    required this.portalUrl,
    required this.openScratch,
  });

  final String product;
  final String portalUrl;
  final Future<Database> Function() openScratch;

  @override
  State<_GuestDialog> createState() => _GuestDialogState();
}

class _GuestDialogState extends State<_GuestDialog> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await GuestSignIn.begin(
      username: _username.text.trim(),
      password: _password.text,
      product: widget.product,
      portalUrl: widget.portalUrl,
      openScratch: widget.openScratch,
    );
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _busy = false;
        _error = error;
      });
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: GlassLiquidTheme.surfaceDialog,
      title: const Text('Sign in as a visitor'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Use your own cloud account. Your records are fetched to this '
              'computer for as long as you are signed in, and deleted when you '
              'sign out.',
              style: GlassLiquidTheme.bodySmall,
            ),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            Text(
              // The owner's reassurance, and it is a fact about the file path
              // rather than a promise: the scratch database is in temp, and
              // the Excel companion reads a fixed path a guest is never at.
              "This computer's own records and its Excel workbook are not "
              'opened, and nothing you do here is saved to them.',
              style: GlassLiquidTheme.caption,
            ),
            const SizedBox(height: GlassLiquidTheme.spacingMedium),
            TextField(
              controller: _username,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Your cloud username or email',
              ),
            ),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            TextField(
              controller: _password,
              obscureText: true,
              onSubmitted: (_) => _busy ? null : _go(),
              decoration: const InputDecoration(labelText: 'Your password'),
            ),
            if (_error != null) ...[
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Text(_error!,
                  style: GlassLiquidTheme.bodySmall
                      .copyWith(color: GlassLiquidTheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _go,
          child: Text(_busy ? 'Fetching your records…' : 'Sign in'),
        ),
      ],
    );
  }
}
