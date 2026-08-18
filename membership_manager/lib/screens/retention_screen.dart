import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/membership_manager_database.dart';

/// Who is drifting away, and who has told you they are going.
///
/// The research is consistent on this: visit frequency is the leading
/// indicator, because a member who stops coming stops paying a month or two
/// later. Catching them while they are still paying is the whole argument for
/// the software — and `check_ins` has been recording exactly what that needs
/// since the first schema, with nothing ever reading one back.
///
/// The list is deliberately short. A retention report that names half the
/// membership gets ignored by the second week, so a member only appears when
/// they have gone quiet **and** their own rate has actually fallen.
class RetentionScreen extends StatefulWidget {
  const RetentionScreen({super.key});

  @override
  State<RetentionScreen> createState() => _RetentionScreenState();
}

class _RetentionScreenState extends State<RetentionScreen> {
  final _db = MembershipDatabase.instance;

  List<AtRiskMember> _atRisk = const [];
  List<Map<String, Object?>> _holds = const [];
  int _quietDays = 21;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final atRisk = await _db.atRiskMembers(quietDays: _quietDays);
    final holds = await _db.holds();
    if (!mounted) return;
    setState(() {
      _atRisk = atRisk;
      _holds = holds;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('d MMM');

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.favorite_border,
        title: 'Retention',
        pill: _loading ? null : '${_atRisk.length} at risk',
        actions: [
          for (final days in const [14, 21, 30])
            GlassActionButton(
              icon: days == _quietDays
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              label: 'Quiet $days days',
              onPressed: () {
                setState(() => _quietDays = days);
                _load();
              },
            ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                _sectionTitle('At risk'),
                const SizedBox(height: 4),
                Text(
                  'Paid-up members who have gone quiet for more than '
                  '$_quietDays days and are coming less than they used to. '
                  'Members on hold are left out — they told you they were '
                  'going.',
                  style: GlassLiquidTheme.caption.copyWith(
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                if (_atRisk.isEmpty)
                  const GlassEmptyState(
                    icon: Icons.sentiment_satisfied_outlined,
                    title: 'Nobody is drifting',
                    subtitle:
                        'Every paid-up member is coming about as often as '
                        'they always did.',
                  )
                else
                  GlassDataTable(
                    columns: const [
                      'No.',
                      'Name',
                      'Phone',
                      'Last seen',
                      'Quiet for',
                      'Was coming',
                      'Now',
                    ],
                    rows: [
                      for (final member in _atRisk)
                        [
                          Text(member.memberNo),
                          Text(member.name),
                          Text(member.phone),
                          Text(fmt.format(member.lastSeen)),
                          Text(
                            '${member.quietForDays} days',
                            style: const TextStyle(
                              color: GlassLiquidTheme.accentOrange,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          // Both numbers, not one score. "Was coming six
                          // times, now once" is a sentence the front desk can
                          // act on; a risk percentage is not.
                          Text('${member.visitsEarlier}×'),
                          Text('${member.visitsRecent}×'),
                        ],
                    ],
                  ),
                const SizedBox(height: GlassLiquidTheme.spacingLarge),
                _sectionTitle('On hold'),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                if (_holds.isEmpty)
                  const GlassEmptyState(
                    icon: Icons.pause_circle_outline,
                    title: 'Nobody is paused',
                    subtitle: 'Pause a membership from the Members screen.',
                  )
                else
                  GlassDataTable(
                    columns: const [
                      'No.',
                      'Name',
                      'Phone',
                      'Paused',
                      'Back on',
                      'Reason',
                    ],
                    rows: [
                      for (final hold in _holds)
                        [
                          Text((hold['member_no'] ?? '') as String),
                          Text((hold['name'] ?? '') as String),
                          Text((hold['phone'] ?? '') as String),
                          Text(
                            fmt.format(
                              DateTime.parse(hold['started_on'] as String),
                            ),
                          ),
                          Text(
                            fmt.format(
                              DateTime.parse(hold['ends_on'] as String),
                            ),
                          ),
                          Text(
                            ((hold['reason'] ?? '') as String).isEmpty
                                ? '—'
                                : hold['reason'] as String,
                          ),
                        ],
                    ],
                  ),
              ],
            ),
    );
  }

  Widget _sectionTitle(String text) =>
      Text(text, style: GlassLiquidTheme.heading3);
}
