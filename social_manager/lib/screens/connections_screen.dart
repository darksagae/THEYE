import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/social_manager_database.dart';
import '../models/platform.dart';
import 'widgets.dart';

/// The accounts this install posts to, and how healthy each connection is.
///
/// In phase one an account is a **record, not a credential**: nothing here
/// holds a token and nothing here can publish. It exists so the composer knows
/// what a post can be aimed at, and so the product can be honest about the gap
/// between "an account is listed" and "an account is connected".
///
/// The audited flag on TikTok is surfaced rather than hidden. An unaudited
/// client posts privately, to at most five accounts a day, and the restriction
/// is enforced by TikTok regardless of what the request asks for — an operator
/// who is not told that will conclude the software is broken.
class ConnectionsScreen extends StatefulWidget {
  const ConnectionsScreen({super.key});

  @override
  State<ConnectionsScreen> createState() => _ConnectionsScreenState();
}

class _ConnectionsScreenState extends State<ConnectionsScreen> {
  final _db = SocialDatabase.instance;
  final _when = DateFormat('d MMM yyyy, HH:mm');

  List<Map<String, Object?>> _accounts = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await _db.refreshTokenStates();
    final accounts = await _db.channels();
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _loading = false;
    });
  }

  Future<void> _add() async {
    final handle = TextEditingController();
    final display = TextEditingController();
    var platform = Platform.facebook;
    var audited = false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: 'Add an account',
          icon: Icons.add_link,
          width: 580,
          content: SizedBox(
            width: 540,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GlassSelect<String>(
                  label: 'Platform',
                  value: platform.id,
                  width: 300,
                  options: [
                    for (final p in Platform.values) (p.id, p.label),
                  ],
                  onChanged: (id) => setInner(
                    () => platform = Platform.byId(id) ?? Platform.facebook,
                  ),
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                Text(
                  platform.accountNote,
                  style: GlassLiquidTheme.caption.copyWith(
                    color: GlassLiquidTheme.accentOrange,
                  ),
                ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                GlassInputField(
                  controller: handle,
                  labelText: 'Handle or page name',
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                GlassInputField(
                  controller: display,
                  labelText: 'Display name (optional)',
                ),
                if (platform == Platform.tiktok) ...[
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: audited,
                    title: const Text(
                      'This TikTok API client has passed the audit',
                      style: TextStyle(color: Colors.white, fontSize: 13),
                    ),
                    subtitle: Text(
                      'Leave unticked until TikTok approves it. Until then '
                      'posts are visible only to the account owner and at '
                      'most five accounts a day may post at all.',
                      style: GlassLiquidTheme.caption.copyWith(
                        height: 1.35,
                        color: GlassLiquidTheme.textTertiary,
                      ),
                    ),
                    onChanged: (v) => setInner(() => audited = v ?? false),
                  ),
                ],
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                Text(
                  'Nothing is signed in to yet. This records which accounts '
                  'exist so posts can be aimed at them; the OAuth connection '
                  'arrives with the scheduling worker.',
                  style: GlassLiquidTheme.caption.copyWith(
                    height: 1.4,
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            GlassDialogButton(
              label: 'Cancel',
              onPressed: () => Navigator.of(context).pop(false),
            ),
            GlassDialogButton(
              label: 'Add',
              primary: true,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
    );

    final values = (
      handle: handle.text,
      display: display.text,
      platform: platform,
      audited: audited,
    );
    handle.dispose();
    display.dispose();
    if (ok != true) return;

    try {
      await _db.addChannel(
        platform: values.platform,
        handle: values.handle,
        displayName: values.display,
        accountType: values.platform.accountNote,
        audited: values.audited,
      );
      await _load();
    } on ArgumentError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.link,
        title: 'Connections',
        pill: _loading ? null : '${_accounts.length}',
        actions: [
          GlassActionButton(
            icon: Icons.add,
            label: 'Add account',
            onPressed: _add,
          ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                _phaseNote(),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                if (_accounts.isEmpty)
                  const GlassEmptyState(
                    icon: Icons.link_off,
                    title: 'Nothing connected yet',
                    subtitle: 'Add the accounts this business posts from.',
                  )
                else
                  for (final a in _accounts) _card(a),
              ],
            ),
    );
  }

  Widget _phaseNote() => GlassPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(
              Icons.info_outline,
              size: 18,
              color: GlassLiquidTheme.accentBlue,
            ),
            const SizedBox(width: GlassLiquidTheme.spacingSmall),
            Text(
              'What each platform will let you do',
              style: GlassLiquidTheme.bodyLarge.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: GlassLiquidTheme.spacingSmall),
        for (final p in Platform.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: RichText(
              text: TextSpan(
                style: GlassLiquidTheme.caption.copyWith(
                  height: 1.4,
                  color: GlassLiquidTheme.textTertiary,
                ),
                children: [
                  TextSpan(
                    text: '${p.label}: ',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  TextSpan(text: PlatformPolicy.forPlatform(p).note),
                ],
              ),
            ),
          ),
      ],
    ),
  );

  Widget _card(Map<String, Object?> a) {
    final platform = Platform.byId(a['platform'] as String);
    final state = (a['token_state'] ?? '') as String;
    final expires = a['expires_at'] as String?;

    return Padding(
      padding: const EdgeInsets.only(bottom: GlassLiquidTheme.spacingSmall),
      child: GlassPanel(
        child: Row(
          children: [
            InitialsAvatar(name: (a['handle'] ?? '') as String, size: 42),
            const SizedBox(width: GlassLiquidTheme.spacingMedium),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (a['handle'] ?? '') as String,
                    style: GlassLiquidTheme.bodyLarge.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${platform?.label ?? ''}  ·  '
                    '${(a['account_type'] ?? '') as String}'
                    '${expires == null ? '' : '  ·  expires ${_when.format(DateTime.parse(expires))}'}',
                    style: GlassLiquidTheme.caption.copyWith(
                      color: GlassLiquidTheme.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            if (platform == Platform.tiktok && a['audited'] != 1)
              Padding(
                padding: const EdgeInsets.only(
                  right: GlassLiquidTheme.spacingSmall,
                ),
                child: GlassChip(
                  label: 'unaudited',
                  color: GlassLiquidTheme.accentOrange,
                ),
              ),
            GlassChip(
              label: state,
              color: switch (state) {
                'connected' => GlassLiquidTheme.accentGreen,
                'expiring' => GlassLiquidTheme.accentOrange,
                _ => GlassLiquidTheme.accentRed,
              },
            ),
            const SizedBox(width: GlassLiquidTheme.spacingSmall),
            GlassActionButton(
              icon: Icons.link_off,
              label: 'Disconnect',
              onPressed: () async {
                await _db.disconnectChannel(a['id'] as int);
                await _load();
              },
            ),
          ],
        ),
      ),
    );
  }
}
