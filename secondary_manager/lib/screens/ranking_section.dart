import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/secondary_manager_database.dart';
import '../services/result_slip_pdf.dart';
import 'widgets.dart';
import 'package:theye_ui/theme.dart';

/// A class placed in order, and every report card in it at once.
///
/// **What "in order" means is not the same at the two levels**, and the column
/// heading says which it is. O-level is ordered by average mark, because the
/// aggregate was removed and there is nothing else. A-level is ordered by UACE
/// points, which is the number the whole level is read for. Neither shows a
/// division, at either level: both were abolished.
///
/// Equal results **share a position**. Two students on 68.4 are both second
/// and the next is fourth — breaking the tie on alphabetical order would
/// invent a difference between two identical results, and the one placed lower
/// would be right to ask what they did wrong.
class RankingSection extends StatefulWidget {
  const RankingSection({
    super.key,
    required this.classId,
    required this.termId,
    required this.className,
  });

  final int classId;
  final int termId;
  final String className;

  @override
  State<RankingSection> createState() => _RankingSectionState();
}

class _RankingSectionState extends State<RankingSection> {
  final _db = SecondaryDatabase.instance;
  final _score = NumberFormat('#,##0.0');

  List<RankedResult> _rows = const [];
  bool _loading = true;
  bool _generating = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await _db.classRanking(
      classId: widget.classId,
      termId: widget.termId,
    );
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  bool get _isALevel => _rows.any((r) => r.slip != null && r.slip!.isALevel);

  /// The mean of those who were marked.
  ///
  /// Averaging in a student nobody has marked yet as a zero would drag a class
  /// mean down by a clerical delay — which is the figure a head teacher takes
  /// to a staff meeting.
  double? get _classMean {
    final scores = [
      for (final row in _rows)
        if (row.score case final s?) s,
    ];
    if (scores.isEmpty) return null;
    return scores.reduce((a, b) => a + b) / scores.length;
  }

  /// Every report card in the class, in one go.
  ///
  /// Students with no marks are **skipped, and counted in what is reported
  /// back**. Printing a slip for somebody with nothing on it would be
  /// inventing a document, and silently skipping them is how a class of thirty
  /// quietly produces twenty-six report cards on the morning they are handed
  /// out.
  Future<void> _bulk({bool wholeSchool = false}) async {
    var ready = _rows
        .where((r) => r.slip != null)
        .map((r) => r.slip!)
        .toList();
    var roll = _rows.length;

    if (wholeSchool) {
      // Every class, not only the one on screen. The end-of-term batch.
      ready = [];
      roll = 0;
      for (final klass in await _db.classes()) {
        final rows = await _db.classRanking(
          classId: klass['id'] as int,
          termId: widget.termId,
        );
        roll += rows.length;
        ready.addAll([
          for (final row in rows)
            if (row.slip case final slip?) slip,
        ]);
      }
    }

    if (ready.isEmpty) {
      _say(
        wholeSchool
            ? 'No marks this term anywhere — nothing to print.'
            : 'No marks in this class yet — nothing to print.',
      );
      return;
    }
    final skipped = roll - ready.length;

    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: 'Generate ${ready.length} report cards',
        icon: Icons.picture_as_pdf,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'One PDF per student for '
              '${wholeSchool ? 'the whole school' : widget.className}, '
              'saved to the reports folder.',
              style: GlassLiquidTheme.bodyMedium.copyWith(color: GlassLiquidTheme.textPrimary),
            ),
            if (skipped > 0) ...[
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Text(
                skipped == 1
                    ? '1 student has no marks this term and will be skipped.'
                    : '$skipped students have no marks this term and will be '
                          'skipped.',
                style: GlassLiquidTheme.caption.copyWith(
                  height: 1.4,
                  color: GlassLiquidTheme.accentOrange,
                ),
              ),
            ],
          ],
        ),
        actions: [
          GlassDialogButton(
            label: 'Cancel',
            onPressed: () => Navigator.of(context).pop(false),
          ),
          GlassDialogButton(
            label: 'Generate',
            primary: true,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _generating = true);
    String? directory;
    var written = 0;
    for (final slip in ready) {
      final path = await ResultSlipPdf.save(slip);
      directory ??= path.substring(0, path.lastIndexOf(RegExp(r'[/\\]')));
      written++;
    }
    if (!mounted) return;
    setState(() => _generating = false);
    _say(
      '$written report card${written == 1 ? '' : 's'} saved to $directory'
      '${skipped == 0 ? '' : '  ·  $skipped skipped for having no marks'}',
    );
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_rows.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.people_outline,
        title: 'Nobody in this class',
      );
    }

    final placed = _rows.where((r) => r.position != null).length;
    final isA = _isALevel;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _banner(placed, isA),
        const SizedBox(height: GlassLiquidTheme.spacingMedium),
        Row(
          children: [
            Expanded(
              child: Text(
                'Ordered by ${isA ? 'UACE points' : 'average mark'}. '
                'No aggregate and no division at either level — both were '
                'removed.',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
            ),
            GlassActionButton(
              icon: _generating ? Icons.hourglass_top : Icons.folder_copy,
              label: _generating ? 'Generating…' : 'Bulk (class)',
              onPressed: _generating ? () {} : _bulk,
            ),
            const SizedBox(width: GlassLiquidTheme.spacingSmall),
            GlassActionButton(
              icon: Icons.apartment,
              label: 'Bulk (school)',
              onPressed: _generating
                  ? () {}
                  : () => _bulk(wholeSchool: true),
            ),
          ],
        ),
        const SizedBox(height: GlassLiquidTheme.spacingMedium),
        Expanded(
          child: SingleChildScrollView(
            child: GlassDataTable(
              columnSpacing: 28,
              columns: isA
                  ? const [
                      'Pos',
                      '',
                      'Student',
                      'Adm. no',
                      'Points',
                      'Principal passes',
                      'Subjects',
                    ]
                  : const [
                      'Pos',
                      '',
                      'Student',
                      'Adm. no',
                      'Average',
                      'Result',
                      'Subjects',
                    ],
              rows: [for (final row in _rows) _row(row, isA)],
            ),
          ),
        ),
      ],
    );
  }

  /// The class mean, up top.
  ///
  /// The first question asked of any set of results is how the class did, not
  /// how one student did, and it was the one number this screen made somebody
  /// work out for themselves.
  Widget _banner(int placed, bool isA) {
    final mean = _classMean;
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
                  style: GlassLiquidTheme.heading3.copyWith(letterSpacing: 0.6),
                ),
                const SizedBox(height: 2),
                Text(
                  '${isA ? 'A-level' : 'O-level'}  ·  $placed of '
                  '${_rows.length} ranked',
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
                isA ? 'Mean points' : 'Class mean',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                mean == null
                    ? '—'
                    : isA
                    ? _score.format(mean)
                    : '${_score.format(mean)}%',
                style: GlassLiquidTheme.heading3.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _row(RankedResult row, bool isA) {
    final slip = row.slip;
    return [
      PositionBadge(position: row.position),
      PersonPhoto(name: row.name, photoPath: row.photoPath, size: 30),
      Text(row.name),
      Text(row.admissionNo, style: TextStyle(color: GlassLiquidTheme.textSecondary)),
      // "Not marked" is a dash, never a zero — a zero here is a student who
      // sat the papers and scored nothing, which is a different conversation.
      Text(
        slip == null
            ? '—'
            : isA
            ? '${slip.uacePoints}'
            : _score.format(slip.average),
        style: TextStyle(
          color: slip == null ? GlassLiquidTheme.textTertiary : GlassLiquidTheme.textPrimary,
          fontWeight: FontWeight.w600,
        ),
      ),
      if (isA)
        Text(
          slip == null ? '—' : '${slip.principalPasses}',
          style: TextStyle(color: GlassLiquidTheme.textSecondary),
        )
      else
        Text(
          slip == null ? '—' : slip.resultCode,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: slip == null
                ? GlassLiquidTheme.textTertiary
                : slip.failedRules.isEmpty
                ? GlassLiquidTheme.accentGreen
                : GlassLiquidTheme.accentOrange,
          ),
        ),
      Text(
        slip == null ? '—' : '${slip.lines.length}',
        style: TextStyle(color: GlassLiquidTheme.textSecondary),
      ),
    ];
  }
}
