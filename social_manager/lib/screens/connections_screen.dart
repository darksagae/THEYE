import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../db/social_manager_database.dart';
import '../models/platform.dart';
import '../services/worker_client.dart';
import '../services/worker_config.dart';
import '../services/worker_sync.dart';
import 'widgets.dart';
import 'package:theye_ui/theme.dart';

/// The accounts this install posts to, and how healthy each connection is.
///
/// An account here is still a **record, not a credential** — nothing on this
/// machine holds a token, and that stays true now that publishing works. What
/// changed is that Facebook and Instagram can now be *connected*: the operator
/// signs in at their own worker, and the worker keeps the token.
///
/// So there are two different things a row can mean, and the screen keeps them
/// apart rather than blurring them into one word:
///
///  * **linked to the worker** — this can actually publish.
///  * **listed only** — the composer can aim a post at it, and a person will
///    have to post it themselves.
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
  bool _workerConfigured = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final config = await WorkerConfig.load();
    // The worker is asked first when there is one. It holds the credentials,
    // so it is the only side that can say whether an account still works;
    // the local clock can only guess from a remembered expiry date.
    if (config.isConfigured) {
      final sync = WorkerSync(client: WorkerClient(config: config));
      await sync.linkChannels();
      sync.client.close();
    } else {
      await _db.refreshTokenStates();
    }
    final accounts = await _db.channels();
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _workerConfigured = config.isConfigured;
      _loading = false;
    });
  }

  /// Sends the operator to their own worker to sign in with Meta.
  ///
  /// It has to be a browser: a Meta sign-in involves the operator's password
  /// and possibly two-factor, and an app that put a login form in front of
  /// that would be teaching people to type their Facebook password into
  /// whatever asks. The worker handles the callback and keeps the token; this
  /// window never sees one.
  Future<void> _connect(Platform platform) async {
    final config = await WorkerConfig.load();
    if (!config.isConfigured) return;
    final client = WorkerClient(config: config);
    final url = client.connectUrl(platform.id);
    client.close();

    final launched = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          launched
              ? 'Sign in to ${platform.label} in your browser, then come back '
                    'and press Refresh.'
              : 'Could not open a browser. Go to $url yourself.',
        ),
      ),
    );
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
                    title: Text(
                      'This TikTok API client has passed the audit',
                      style: TextStyle(color: GlassLiquidTheme.textPrimary, fontSize: 13),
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
          if (_workerConfigured) ...[
            GlassActionButton(
              icon: FontAwesomeIcons.instagram,
              label: 'Connect Instagram',
              onPressed: () => _connect(Platform.instagram),
            ),
            GlassActionButton(
              icon: FontAwesomeIcons.facebook,
              label: 'Connect Facebook',
              onPressed: () => _connect(Platform.facebook),
            ),
          ],
          GlassActionButton(
            icon: Icons.refresh,
            label: 'Refresh',
            onPressed: _load,
          ),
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
                if (!_workerConfigured) ...[
                  NoteCard(
                    icon: Icons.cloud_off,
                    accent: GlassLiquidTheme.accentOrange,
                    title: 'No worker, so nothing here can publish',
                    body:
                        'Facebook and Instagram can post by themselves once a '
                        'worker is set up on the Worker tab. Until then every '
                        'account below is a name the composer can aim at, and '
                        'the posting is done by a person.',
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                ],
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
            Icon(
              Icons.info_outline,
              size: 18,
              color: GlassLiquidTheme.accentBlue,
            ),
            const SizedBox(width: GlassLiquidTheme.spacingSmall),
            Text(
              'What each platform will let you do',
              style: GlassLiquidTheme.bodyLarge.copyWith(
                color: GlassLiquidTheme.textPrimary,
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
                    style: TextStyle(
                      color: GlassLiquidTheme.textPrimary,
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
                      color: GlassLiquidTheme.textPrimary,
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
            Padding(
              padding: const EdgeInsets.only(
                right: GlassLiquidTheme.spacingSmall,
              ),
              child: GlassChip(
                // The distinction the whole screen turns on. YouTube and TikTok
                // are always hand-off in this release, and saying so on every
                // row beats an operator assuming the worker covers all four.
                label: ((a['worker_ref'] ?? '') as String).isEmpty
                    ? 'hand-off'
                    : 'publishes itself',
                color: ((a['worker_ref'] ?? '') as String).isEmpty
                    ? GlassLiquidTheme.textTertiary
                    : GlassLiquidTheme.accentBlue,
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
