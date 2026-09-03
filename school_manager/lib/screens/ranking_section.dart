import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/school_manager_database.dart';
import 'widgets.dart';
import 'package:theye_ui/theme.dart';

/// The class in order, subject by subject — the sheet a head teacher pins up.
///
/// Every subject is a column with its grade underneath the mark, because a
/// bare 58 says nothing on its own and the letter is what a parent reads. The
/// class mean sits in the banner, since the first question asked of any set of
/// results is how the class did, not how one child did.
///
/// **Ordered by average, shown by total.** They have not all sat the same
/// number of subjects — a child missing one paper would win on average and
/// lose on total for a reason that has nothing to do with how they did — so
/// the order comes from the average. Where everybody has every subject, which
/// is the usual case, the two give the same order.
///
/// Ties share a position. Two on 71.4 are both second and the next is fourth.
class RankingSection extends StatefulWidget {
  const RankingSection({
    super.key,
    required this.classId,
    required this.term,
    required this.className,
  });

  final int classId;
  final String term;
  final String className;

  @override
  State<RankingSection> createState() => _RankingSectionState();
}

class _RankingSectionState extends State<RankingSection> {
  final _db = SchoolDatabase.instance;
  final _score = NumberFormat('#,##0.#');

  SchoolRanking? _ranking;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ranking = await _db.classRanking(
      classId: widget.classId,
      term: widget.term,
    );
    if (!mounted) return;
    setState(() {
      _ranking = ranking;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final ranking = _ranking!;

    if (ranking.subjects.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.menu_book_outlined,
        title: 'No subjects yet',
      );
    }
    if (ranking.rows.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.people_outline,
        title: 'Nobody in this class',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _banner(ranking),
        const SizedBox(height: GlassLiquidTheme.spacingMedium),
        Expanded(
          child: SingleChildScrollView(
            child: GlassDataTable(
              columnSpacing: 22,
              columns: [
                'Rank',
                'Pupil',
                for (final subject in ranking.subjects)
                  (subject['name'] ?? '') as String,
                'Total',
                '%',
              ],
              rows: [for (final row in ranking.rows) _row(ranking, row)],
            ),
          ),
        ),
      ],
    );
  }

  /// The class mean, up top and in the school's own green.
  ///
  /// A percentage as well as a mark out of the total, because a head teacher
  /// compares terms and the subject count changes between them.
  Widget _banner(SchoolRanking ranking) {
    final mean = ranking.classMeanTotal;
    final meanAverage = ranking.classMeanAverage;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: GlassLiquidTheme.accentGreen.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
        border: Border.all(
          color: GlassLiquidTheme.accentGreen.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.className.toUpperCase(),
                  style: GlassLiquidTheme.heading3.copyWith(
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  // Saying which number the order comes from, because the two
                  // can disagree: a pupil who sat two subjects of four can
                  // place above one who sat all four and scored more in total.
                  '${widget.term}  ·  ${ranking.ranked} of '
                  '${ranking.rows.length} ranked  ·  '
                  '${ranking.subjects.length} subjects  ·  '
                  'ordered by average',
                  style: GlassLiquidTheme.caption.copyWith(
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Class mean',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                mean == null
                    ? '—'
                    : '${_score.format(mean)}/${_score.format(ranking.maxTotal)}',
                style: GlassLiquidTheme.heading3.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (meanAverage != null)
                Text(
                  '${meanAverage.round()}%   '
                  '${ranking.school.gradeFor(meanAverage)}',
                  style: GlassLiquidTheme.caption.copyWith(
                    color: GlassLiquidTheme.accentGreen,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _row(SchoolRanking ranking, SchoolRankedRow row) {
    return [
      PositionBadge(position: row.position),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InitialsAvatar(name: row.name, size: 30),
          const SizedBox(width: GlassLiquidTheme.spacingSmall),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                row.name,
                style: TextStyle(
                  color: GlassLiquidTheme.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                row.admissionNo,
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
            ],
          ),
        ],
      ),
      for (final subject in ranking.subjects)
        _mark(ranking, row.scores[subject['id'] as int]),
      Text(
        row.total == null ? '—' : _score.format(row.total),
        style: TextStyle(
          fontWeight: FontWeight.w700,
          color: row.total == null ? GlassLiquidTheme.textTertiary : GlassLiquidTheme.textPrimary,
        ),
      ),
      Text(
        row.average == null ? '—' : '${row.average!.round()}%',
        style: TextStyle(
          color: row.average == null
              ? GlassLiquidTheme.textTertiary
              : GlassLiquidTheme.accentGreen,
          fontWeight: FontWeight.w600,
        ),
      ),
    ];
  }

  /// A mark with its grade under it. An unmarked subject is a dash — "not
  /// marked yet" and "scored nothing" are different facts about a child.
  Widget _mark(SchoolRanking ranking, double? score) {
    if (score == null) {
      return Text('—', style: TextStyle(color: GlassLiquidTheme.textTertiary));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _score.format(score),
          style: TextStyle(
            color: GlassLiquidTheme.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          ranking.school.gradeFor(score),
          style: GlassLiquidTheme.caption.copyWith(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: GlassLiquidTheme.accentBlue,
          ),
        ),
      ],
    );
  }
}
