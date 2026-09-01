import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/social_manager_database.dart';
import '../models/platform.dart';
import '../models/post_status.dart';
import 'widgets.dart';
import 'package:theye_ui/theme.dart';

/// The one screen somebody opens first: what goes out today, what broke, and
/// which connections are about to die.
///
/// The uncomfortable numbers are on it deliberately. A dead token and an
/// abandoned post are both invisible until somebody goes looking, and both of
/// them mean a post that a client believes went out did not.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _db = SocialDatabase.instance;
  final _time = DateFormat('d MMM, HH:mm');

  List<Map<String, Object?>> _accounts = const [];
  List<Map<String, Object?>> _queue = const [];
  List<Map<String, Object?>> _posts = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // Token state is a function of the clock, so it is recomputed when
    // somebody looks rather than on a timer nobody asked for.
    await _db.refreshTokenStates();
    final accounts = await _db.channels();
    final queue = await _db.queue();
    final posts = await _db.posts();
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _queue = queue;
      _posts = posts;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final endOfDay = DateTime(now.year, now.month, now.day, 23, 59, 59);

    final dueToday = _queue.where((t) {
      final raw = t['scheduled_for'] as String?;
      if (raw == null) return false;
      final when = DateTime.tryParse(raw);
      return when != null && !when.isAfter(endOfDay);
    }).length;

    final broken = _queue
        .where((t) => t['status'] == TargetStatus.failed.id)
        .length;
    final drafts = _posts
        .where((p) => p['status'] == PostStatus.draft.id)
        .length;
    final partly = _posts
        .where((p) => p['status'] == PostStatus.partlySent.id)
        .length;
    final unhealthy = _accounts
        .where((a) => a['token_state'] != TokenState.connected.id)
        .length;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.space_dashboard_outlined,
        title: 'Dashboard',
        pill: _loading ? null : '${_accounts.length} accounts',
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
          : ListView(
              children: [
                _cards(
                  dueToday: dueToday,
                  broken: broken,
                  drafts: drafts,
                  partly: partly,
                  unhealthy: unhealthy,
                ),
                const SizedBox(height: GlassLiquidTheme.spacingLarge),
                if (partly > 0) ...[
                  _warning(
                    Icons.call_split,
                    partly == 1
                        ? '1 post went out on some platforms and not others'
                        : '$partly posts went out on some platforms and not '
                              'others',
                    'A post is only "sent" when every platform took it. These '
                        'are the ones where one did and one did not — the '
                        'failure is on the post, with the reason.',
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                ],
                if (unhealthy > 0) ...[
                  _warning(
                    Icons.key_off_outlined,
                    unhealthy == 1
                        ? '1 connection needs attention'
                        : '$unhealthy connections need attention',
                    'TikTok access tokens last 24 hours and YouTube’s last '
                        'about one. A connection that dies quietly on a Friday '
                        'is a week of posts that never went out.',
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                ],
                Text('Connections', style: GlassLiquidTheme.heading3),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                _connections(),
                const SizedBox(height: GlassLiquidTheme.spacingLarge),
                Text('Next out', style: GlassLiquidTheme.heading3),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                _next(),
              ],
            ),
    );
  }

  Widget _cards({
    required int dueToday,
    required int broken,
    required int drafts,
    required int partly,
    required int unhealthy,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth / 240).floor().clamp(1, 4);
        final width =
            (constraints.maxWidth -
                (columns - 1) * GlassLiquidTheme.spacingMedium) /
            columns;
        return Wrap(
          spacing: GlassLiquidTheme.spacingMedium,
          runSpacing: GlassLiquidTheme.spacingMedium,
          children: [
            for (final c in <({
              String title,
              String value,
              IconData icon,
              Color colour,
              String? badge,
            })>[
              (
                title: 'Out today',
                value: '$dueToday',
                icon: Icons.send_outlined,
                colour: GlassLiquidTheme.accentBlue,
                badge: '${_queue.length} queued in all',
              ),
              (
                title: 'Drafts',
                value: '$drafts',
                icon: Icons.edit_note_outlined,
                colour: GlassLiquidTheme.accentPurple,
                badge: null,
              ),
              (
                title: 'Needs a retry',
                value: '$broken',
                icon: Icons.error_outline,
                colour: broken > 0
                    ? GlassLiquidTheme.accentOrange
                    : GlassLiquidTheme.accentGreen,
                badge: broken > 0 ? 'on the Queue' : null,
              ),
              (
                title: 'Connections',
                value: '${_accounts.length - unhealthy}',
                icon: Icons.link,
                colour: unhealthy > 0
                    ? GlassLiquidTheme.accentOrange
                    : GlassLiquidTheme.accentGreen,
                badge: unhealthy > 0 ? '$unhealthy not healthy' : 'all healthy',
              ),
            ])
              SizedBox(
                width: width,
                child: GlassStatCard(
                  title: c.title,
                  value: c.value,
                  icon: c.icon,
                  color: c.colour,
                  badge: c.badge,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _warning(IconData icon, String headline, String detail) {
    return GlassPanel(
      child: Row(
        children: [
          Icon(icon, size: 20, color: GlassLiquidTheme.accentOrange),
          const SizedBox(width: GlassLiquidTheme.spacingMedium),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  headline,
                  style: GlassLiquidTheme.bodyLarge.copyWith(
                    color: GlassLiquidTheme.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: GlassLiquidTheme.caption.copyWith(
                    height: 1.4,
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _connections() {
    if (_accounts.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.link_off,
        title: 'Nothing connected yet',
        subtitle: 'Add an account on Connections.',
      );
    }
    return GlassDataTable(
      columnSpacing: 28,
      columns: const ['Platform', 'Account', 'State', 'Expires'],
      rows: [
        for (final a in _accounts)
          [
            Text(
              Platform.byId(a['platform'] as String)?.label ??
                  a['platform'] as String,
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                InitialsAvatar(name: (a['handle'] ?? '') as String, size: 28),
                const SizedBox(width: GlassLiquidTheme.spacingSmall),
                Text((a['handle'] ?? '') as String),
              ],
            ),
            _stateChip((a['token_state'] ?? '') as String),
            Text(
              a['expires_at'] == null
                  ? 'no expiry of its own'
                  : _time.format(DateTime.parse(a['expires_at'] as String)),
              style: TextStyle(color: GlassLiquidTheme.textSecondary),
            ),
          ],
      ],
    );
  }

  Widget _stateChip(String state) => GlassChip(
    label: state,
    color: switch (state) {
      'connected' => GlassLiquidTheme.accentGreen,
      'expiring' => GlassLiquidTheme.accentOrange,
      _ => GlassLiquidTheme.accentRed,
    },
  );

  Widget _next() {
    final next = _queue.take(6).toList();
    if (next.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.event_available_outlined,
        title: 'Nothing scheduled',
        subtitle: 'Write something on Composer.',
      );
    }
    return GlassDataTable(
      columnSpacing: 28,
      columns: const ['When', 'Platform', 'Account', 'Post', 'State'],
      rows: [
        for (final t in next)
          [
            Text(
              t['scheduled_for'] == null
                  ? '—'
                  : _time.format(DateTime.parse(t['scheduled_for'] as String)),
            ),
            Text(
              Platform.byId(t['platform'] as String)?.label ??
                  t['platform'] as String,
            ),
            Text((t['handle'] ?? '') as String),
            Text(
              (t['title'] as String).isEmpty
                  ? 'Untitled'
                  : t['title'] as String,
            ),
            Text(
              (t['status'] ?? '') as String,
              style: TextStyle(
                color: t['status'] == TargetStatus.failed.id
                    ? GlassLiquidTheme.accentOrange
                    : GlassLiquidTheme.textSecondary,
              ),
            ),
          ],
      ],
    );
  }
}
