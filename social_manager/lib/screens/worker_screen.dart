import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../services/worker_client.dart';
import '../services/worker_config.dart';
import '../services/worker_sync.dart';
import 'widgets.dart';

/// Where the operator points this install at their scheduling worker.
///
/// Two fields and a health check, and the screen exists mainly to be honest
/// about a distinction that is otherwise invisible: **this app never holds a
/// platform token.** What is typed here reaches a worker the operator deployed
/// into their own Cloudflare account, and that worker holds the credentials.
/// If somebody copies `social.db` onto a memory stick, nothing on it can post.
class WorkerScreen extends StatefulWidget {
  const WorkerScreen({super.key});

  @override
  State<WorkerScreen> createState() => _WorkerScreenState();
}

class _WorkerScreenState extends State<WorkerScreen> {
  final _url = TextEditingController();
  final _token = TextEditingController();

  WorkerHealth? _health;
  bool _loading = true;
  bool _checking = false;
  String _message = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final config = await WorkerConfig.load();
    if (!mounted) return;
    setState(() {
      _url.text = config.baseUrl;
      _token.text = config.installToken;
      _loading = false;
    });
    if (config.isConfigured) await _check();
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _message = '';
    });
    final client = WorkerClient(
      config: WorkerConfig(baseUrl: _url.text, installToken: _token.text),
    );
    final health = await client.health();
    client.close();
    if (!mounted) return;
    setState(() {
      _health = health;
      _checking = false;
      _message = health == null
          ? 'No answer. Check the address, and that the install token matches '
                'the one set with `wrangler secret put INSTALL_TOKEN`.'
          : '';
    });
  }

  Future<void> _save() async {
    await WorkerConfig(
      baseUrl: _url.text.trim(),
      installToken: _token.text.trim(),
    ).save();
    await _check();
    if (_health != null) {
      final sync = await WorkerSync.load();
      final linked = await sync.linkChannels();
      if (!mounted) return;
      setState(() {
        _message = linked == 0
            ? 'Connected. No accounts are connected at the worker yet — use '
                  'Connect on the Connections tab.'
            : 'Connected, and matched $linked account'
                  '${linked == 1 ? '' : 's'} with the worker.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final configured = _url.text.trim().isNotEmpty && _token.text.trim().isNotEmpty;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.cloud_sync,
        title: 'Worker',
        pill: _loading
            ? null
            : !configured
            ? 'not set up'
            : _health == null
            ? 'not answering'
            : 'connected',
        actions: [
          GlassActionButton(
            icon: Icons.wifi_tethering,
            label: 'Check',
            onPressed: () {
              if (!_checking) _check();
            },
          ),
          GlassActionButton(
            icon: Icons.save,
            label: 'Save',
            onPressed: () => _save(),
          ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                const NoteCard(
                  icon: Icons.lock_outline,
                  title: 'No password on this machine can post anything',
                  body:
                      'Social Manager never holds a Facebook or Instagram '
                      'token. They live in the worker you deployed, in your own '
                      'Cloudflare account. This app knows an address and a '
                      'token that lets it queue work there — nothing more.',
                ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                GlassCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      GlassInputField(
                        controller: _url,
                        labelText: 'Worker address',
                        hintText: 'https://social-worker.your-name.workers.dev',
                      ),
                      const SizedBox(height: GlassLiquidTheme.spacingMedium),
                      GlassInputField(
                        controller: _token,
                        labelText: 'Install token',
                        hintText: 'the value you set with wrangler secret put',
                        obscureText: true,
                      ),
                    ],
                  ),
                ),
                if (_message.isNotEmpty) ...[
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                  NoteCard(
                    icon: _health == null
                        ? Icons.error_outline
                        : Icons.check_circle_outline,
                    title: _health == null ? 'Not reachable' : 'Reachable',
                    body: _message,
                    accent: _health == null
                        ? GlassLiquidTheme.accentOrange
                        : GlassLiquidTheme.accentGreen,
                  ),
                ],
                if (_health != null) ...[
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                  GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _row('Graph API version', _health!.graphVersion),
                        _row('Public media address', _health!.mediaPublicBase),
                      ],
                    ),
                  ),
                  if (!_health!.mediaLooksConfigured) ...[
                    const SizedBox(height: GlassLiquidTheme.spacingMedium),
                    const NoteCard(
                      icon: Icons.warning_amber,
                      title: 'Instagram will have nowhere to fetch pictures from',
                      body:
                          'The worker has no public media address set. '
                          'Instagram does not accept image files — it fetches '
                          'them from a URL — so until MEDIA_PUBLIC_BASE points '
                          'at your R2 bucket, every Instagram post will fail '
                          'with an error about the media rather than about '
                          'this setting.',
                      accent: GlassLiquidTheme.accentOrange,
                    ),
                  ],
                ],
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                const NoteCard(
                  icon: Icons.science_outlined,
                  title: 'Leave the Meta app in Development mode',
                  body:
                      'Meta grants every permission with no App Review to '
                      'people holding a role on the app — and it is your app '
                      'and your Page, so that is you. Switching it to Live '
                      'mode starts a two-to-six week review you do not need '
                      'for your own accounts. Meta asks that production apps '
                      'be Live; running your own tooling on your own accounts '
                      'is not that.',
                ),
              ],
            ),
    );
  }

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        SizedBox(
          width: 180,
          child: Text(label, style: GlassLiquidTheme.caption),
        ),
        Expanded(child: Text(value, style: GlassLiquidTheme.bodyMedium)),
      ],
    ),
  );
}
