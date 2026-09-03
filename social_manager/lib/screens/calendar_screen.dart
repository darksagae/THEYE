import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/social_manager_database.dart';
import '../models/platform.dart';
import '../models/post_status.dart';
import 'package:theye_ui/theme.dart';

/// A month, with what goes out on each day.
///
/// The screen this product gets opened for. A list of scheduled posts sorted
/// by time answers "what is next"; only a calendar answers "is Thursday
/// empty", which is the question somebody planning a week actually has.
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  final _db = SocialDatabase.instance;
  final _month = DateFormat('MMMM yyyy');
  final _time = DateFormat('HH:mm');

  List<Map<String, Object?>> _targets = const [];
  DateTime _cursor = DateTime.now();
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
      _targets = queue;
      _loading = false;
    });
  }

  /// Platform colours, so a month reads at a glance without a legend being
  /// the only way to tell one from another.
  static Color _colourOf(String platformId) => switch (platformId) {
    'facebook' => GlassLiquidTheme.accentBlue,
    'instagram' => GlassLiquidTheme.accentPurple,
    'youtube' => GlassLiquidTheme.accentRed,
    'tiktok' => GlassLiquidTheme.accentGreen,
    _ => GlassLiquidTheme.textTertiary,
  };

  List<Map<String, Object?>> _on(DateTime day) => [
    for (final t in _targets)
      if (t['scheduled_for'] case final String raw)
        if (DateTime.tryParse(raw) case final at?)
          if (at.year == day.year &&
              at.month == day.month &&
              at.day == day.day)
            t,
  ];

  @override
  Widget build(BuildContext context) {
    final first = DateTime(_cursor.year, _cursor.month);
    final daysInMonth = DateTime(_cursor.year, _cursor.month + 1, 0).day;
    // Monday-first, which is how a week is planned here.
    final leading = (first.weekday - 1) % 7;
    final today = DateTime.now();

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.calendar_month,
        title: 'Calendar',
        pill: _loading ? null : '${_targets.length} scheduled',
        actions: [
          GlassActionButton(
            icon: Icons.chevron_left,
            label: 'Previous',
            onPressed: () => setState(
              () => _cursor = DateTime(_cursor.year, _cursor.month - 1),
            ),
          ),
          GlassActionButton(
            icon: Icons.chevron_right,
            label: 'Next',
            onPressed: () => setState(
              () => _cursor = DateTime(_cursor.year, _cursor.month + 1),
            ),
          ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      _month.format(_cursor),
                      style: GlassLiquidTheme.heading3,
                    ),
                    const SizedBox(width: GlassLiquidTheme.spacingLarge),
                    for (final p in Platform.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 14),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: _colourOf(p.id),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              p.label,
                              style: GlassLiquidTheme.caption.copyWith(
                                color: GlassLiquidTheme.textTertiary,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                Row(
                  children: [
                    for (final d in const [
                      'Mon',
                      'Tue',
                      'Wed',
                      'Thu',
                      'Fri',
                      'Sat',
                      'Sun',
                    ])
                      Expanded(
                        child: Text(
                          d,
                          textAlign: TextAlign.center,
                          style: GlassLiquidTheme.caption.copyWith(
                            fontWeight: FontWeight.w600,
                            color: GlassLiquidTheme.textTertiary,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: GridView.builder(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 7,
                          childAspectRatio: 1.15,
                          mainAxisSpacing: 6,
                          crossAxisSpacing: 6,
                        ),
                    itemCount: leading + daysInMonth,
                    itemBuilder: (context, i) {
                      if (i < leading) return const SizedBox.shrink();
                      final day = DateTime(
                        _cursor.year,
                        _cursor.month,
                        i - leading + 1,
                      );
                      return _cell(day, today);
                    },
                  ),
                ),
              ],
            ),
    );
  }

  Widget _cell(DateTime day, DateTime today) {
    final entries = _on(day);
    final isToday = day.year == today.year &&
        day.month == today.month &&
        day.day == today.day;

    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: isToday ? 0.10 : 0.04),
        borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusSmall),
        border: Border.all(
          color: isToday
              ? GlassLiquidTheme.accentBlue.withValues(alpha: 0.7)
              : Colors.white.withValues(alpha: 0.10),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${day.day}',
            style: GlassLiquidTheme.caption.copyWith(
              fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
              color: isToday ? GlassLiquidTheme.textPrimary : GlassLiquidTheme.textTertiary,
            ),
          ),
          const SizedBox(height: 2),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                for (final t in entries.take(3))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: _colourOf(t['platform'] as String),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            _time.format(
                              DateTime.parse(t['scheduled_for'] as String),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 9.5,
                              color: t['status'] == TargetStatus.failed.id
                                  ? GlassLiquidTheme.accentOrange
                                  : GlassLiquidTheme.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (entries.length > 3)
                  Text(
                    '+${entries.length - 3} more',
                    style: TextStyle(fontSize: 9, color: GlassLiquidTheme.textTertiary),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
