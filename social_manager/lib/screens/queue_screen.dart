import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/social_manager_database.dart';
import '../models/platform.dart';
import '../models/post_status.dart';

/// What will go out, when, and what went wrong with the ones that did not.
///
/// The status wording here is deliberate. A target says `scheduled`, not
/// `will post at 06:00` — because in phase one **nothing publishes itself**.
/// A queue that implied otherwise would be the single most dishonest screen in
/// the product: an operator would go home on Friday believing a Saturday post
/// was handled.
class QueueScreen extends StatefulWidget {
  const QueueScreen({super.key});

  @override
  State<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends State<QueueScreen> {
  final _db = SocialDatabase.instance;
  final _when = DateFormat('EEE d MMM, HH:mm');

  List<Map<String, Object?>> _queue = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final queue = await _db.queue();
    if (!mounted) return;
    setState(() {
      _queue = queue;
      _loading = false;
    });
  }

  Future<void> _cancel(int targetId, String platform) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: 'Cancel this $platform post?',
        icon: Icons.cancel_outlined,
        content: Text(
          'It comes off the queue. The post itself and its caption are kept — '
          'only this platform’s copy is called off.',
          style: GlassLiquidTheme.bodyMedium.copyWith(
            height: 1.5,
            color: Colors.white,
          ),
        ),
        actions: [
          GlassDialogButton(
            label: 'Keep it',
            onPressed: () => Navigator.of(context).pop(false),
          ),
          GlassDialogButton(
            label: 'Cancel it',
            primary: true,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _db.cancelTarget(targetId);
    await _load();
  }

  /// Marks a target sent by hand, for the operator who has just pasted it into
  /// the platform themselves.
  ///
  /// This is the honest completion of the hand-off loop: without it the queue
  /// fills with posts that went out weeks ago and the product starts lying
  /// about its own state.
  Future<void> _markPosted(int targetId) async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: 'Mark as posted',
        icon: Icons.check_circle_outline,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'You posted this yourself. Recording it here keeps the queue and '
              'the calendar honest.',
              style: GlassLiquidTheme.caption.copyWith(
                height: 1.4,
                color: GlassLiquidTheme.textTertiary,
              ),
            ),
            const SizedBox(height: GlassLiquidTheme.spacingMedium),
            GlassInputField(
              controller: controller,
              labelText: 'Link or post id (optional)',
            ),
          ],
        ),
        actions: [
          GlassDialogButton(
            label: 'Cancel',
            onPressed: () => Navigator.of(context).pop(false),
          ),
          GlassDialogButton(
            label: 'Mark posted',
            primary: true,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    final reference = controller.text.trim();
    controller.dispose();
    if (ok != true) return;

    // A reference of "manual" rather than an empty string, because
    // markSent refuses to overwrite an id that is already there — and an
    // empty one would let a second click through.
    await _db.markSent(targetId, reference.isEmpty ? 'manual' : reference);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final failed = _queue
        .where((t) => t['status'] == TargetStatus.failed.id)
        .length;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.pending_actions,
        title: 'Queue',
        pill: _loading ? null : '${_queue.length} waiting',
        actions: [
          GlassActionButton(
            icon: Icons.refresh,
            label: 'Refresh',
            onPressed: _load,
          ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _banner(failed),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                Expanded(
                  child: _queue.isEmpty
                      ? const GlassEmptyState(
                          icon: Icons.event_available_outlined,
                          title: 'Nothing waiting',
                          subtitle: 'Schedule something on Composer.',
                        )
                      : SingleChildScrollView(child: _table()),
                ),
              ],
            ),
    );
  }

  /// Says plainly that nothing self-publishes yet. Every social tool on the
  /// market does, so the assumption has to be actively removed.
  Widget _banner(int failed) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
    decoration: BoxDecoration(
      color: GlassLiquidTheme.accentOrange.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
      border: Border.all(
        color: GlassLiquidTheme.accentOrange.withValues(alpha: 0.35),
      ),
    ),
    child: Row(
      children: [
        const Icon(
          Icons.info_outline,
          size: 18,
          color: GlassLiquidTheme.accentOrange,
        ),
        const SizedBox(width: GlassLiquidTheme.spacingMedium),
        Expanded(
          child: Text(
            'Nothing here publishes on its own yet. These are the times you '
            'planned; use Copy & open on the Composer, then mark each one '
            'posted. Connected publishing arrives with the scheduling worker.'
            '${failed == 0 ? '' : '  $failed need a retry.'}',
            style: GlassLiquidTheme.caption.copyWith(
              height: 1.45,
              color: Colors.white,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _table() => GlassDataTable(
    columnSpacing: 24,
    columns: const [
      'When',
      'Platform',
      'Account',
      'Post',
      'State',
      'Tries',
      '',
    ],
    rows: [
      for (final t in _queue)
        [
          Text(
            t['scheduled_for'] == null
                ? '—'
                : _when.format(DateTime.parse(t['scheduled_for'] as String)),
          ),
          Text(
            Platform.byId(t['platform'] as String)?.label ??
                t['platform'] as String,
          ),
          Text((t['handle'] ?? '') as String),
          Text(
            (t['title'] as String).isEmpty ? 'Untitled' : t['title'] as String,
          ),
          _state(t),
          Text(
            '${t['attempts']}',
            style: TextStyle(
              color: (t['attempts'] as int) > 0
                  ? GlassLiquidTheme.accentOrange
                  : Colors.white54,
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(Icons.check_circle_outline, size: 17),
                color: GlassLiquidTheme.accentGreen,
                tooltip: 'Mark posted',
                visualDensity: VisualDensity.compact,
                onPressed: () => _markPosted(t['id'] as int),
              ),
              IconButton(
                icon: const Icon(Icons.cancel_outlined, size: 17),
                color: GlassLiquidTheme.accentRed,
                tooltip: 'Cancel',
                visualDensity: VisualDensity.compact,
                onPressed: () => _cancel(
                  t['id'] as int,
                  Platform.byId(t['platform'] as String)?.label ?? '',
                ),
              ),
            ],
          ),
        ],
    ],
  );

  Widget _state(Map<String, Object?> t) {
    final status = (t['status'] ?? '') as String;
    final error = (t['last_error'] ?? '') as String;
    if (status != TargetStatus.failed.id) {
      return Text(status, style: const TextStyle(color: Colors.white70));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'failed',
          style: TextStyle(
            color: GlassLiquidTheme.accentOrange,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (error.isNotEmpty)
          SizedBox(
            width: 220,
            child: Text(
              error,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10.5, color: Colors.white54),
            ),
          ),
      ],
    );
  }
}
