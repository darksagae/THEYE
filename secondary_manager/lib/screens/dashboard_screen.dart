import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/secondary_manager_database.dart';
import 'widgets.dart';
import 'package:theye_ui/theme.dart';

/// The one screen a head teacher opens first.
///
/// Three questions, in the order they get asked: **who is here**, **what has
/// been marked**, and **what has been paid**. Everything on it is a number
/// somebody is answerable for at a staff meeting.
///
/// The two figures that matter most are the uncomfortable ones. Candidates
/// with no Project Work score and classes with nothing marked are what turn
/// into a Result 2 in November, and until now they were visible only to
/// somebody who printed a slip and read the reasons. A dashboard that showed
/// only enrolment and money would be a dashboard that looks healthy right up
/// to the week the results come out.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _db = SecondaryDatabase.instance;
  final _money = NumberFormat('#,##0');

  SchoolSummary? _summary;
  List<Map<String, Object?>> _terms = const [];
  List<_ClassRow> _classes = const [];
  int? _termId;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final terms = await _db.terms();
    _termId ??= (await _db.currentTerm())?['id'] as int?;
    final summary = await _db.dashboardSummary(termId: _termId);

    final classes = <_ClassRow>[];
    for (final row in await _db.classes()) {
      final id = row['id'] as int;
      final roll = await _db.students(classId: id);
      var marked = 0;
      if (_termId != null) {
        for (final student in roll) {
          final marks = await _db.marksFor(
            studentId: student['id'] as int,
            termId: _termId!,
          );
          if (marks.isNotEmpty) marked++;
        }
      }
      classes.add(
        _ClassRow(
          name: (row['name'] ?? '') as String,
          level: (row['level'] ?? SecondaryDatabase.levelO) as String,
          roll: roll.length,
          marked: marked,
        ),
      );
    }

    if (!mounted) return;
    setState(() {
      _terms = terms;
      _summary = summary;
      _classes = classes;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.space_dashboard_outlined,
        title: 'Dashboard',
        pill: summary == null || summary.termName.isEmpty
            ? null
            : summary.termName,
        actions: [
          GlassActionButton(
            icon: Icons.refresh,
            label: 'Refresh',
            onPressed: _load,
          ),
        ],
      ),
      child: _loading || summary == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                if (_terms.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(
                      bottom: GlassLiquidTheme.spacingMedium,
                    ),
                    child: FilterBar(
                      children: [
                        GlassSelect<int>(
                          label: 'Term',
                          value: _termId ?? -1,
                          options: [
                            for (final t in _terms)
                              (t['id'] as int, (t['name'] ?? '') as String),
                          ],
                          onChanged: (id) {
                            setState(() {
                              _termId = id;
                              _loading = true;
                            });
                            _load();
                          },
                        ),
                      ],
                    ),
                  ),
                _cards(summary),
                const SizedBox(height: GlassLiquidTheme.spacingLarge),
                if (summary.withoutProjectWork > 0) ...[
                  _projectWorkWarning(summary),
                  const SizedBox(height: GlassLiquidTheme.spacingLarge),
                ],
                Text('Classes', style: GlassLiquidTheme.heading3),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                _classTable(),
              ],
            ),
    );
  }

  Widget _cards(SchoolSummary summary) {
    final billed = summary.feesBilled;
    final collected = summary.feesCollected;
    final outstanding = billed - collected;
    final rollTaken =
        summary.presentToday + summary.absentToday + summary.lateToday;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Four across on a desktop, two on a narrow window. A stat card that
        // has to shrink below about 210px stops being readable at a glance,
        // which is the only thing it is for.
        final columns = (constraints.maxWidth / 240).floor().clamp(1, 4);
        final width =
            (constraints.maxWidth -
                (columns - 1) * GlassLiquidTheme.spacingMedium) /
            columns;

        return Wrap(
          spacing: GlassLiquidTheme.spacingMedium,
          runSpacing: GlassLiquidTheme.spacingMedium,
          children: [
            for (final card in <({
              String title,
              String value,
              IconData icon,
              Color colour,
              String? badge,
            })>[
              (
                title: 'Students',
                value: '${summary.students}',
                icon: Icons.groups_outlined,
                colour: GlassLiquidTheme.accentBlue,
                badge:
                    '${summary.oLevelStudents} O  ·  '
                    '${summary.aLevelStudents} A',
              ),
              (
                title: 'Classes',
                value: '${summary.classes}',
                icon: Icons.meeting_room_outlined,
                colour: GlassLiquidTheme.accentPurple,
                badge: '${summary.subjects} subjects',
              ),
              (
                title: 'Teachers',
                value: '${summary.teachers}',
                icon: Icons.school_outlined,
                colour: GlassLiquidTheme.accentGreen,
                badge: null,
              ),
              (
                title: 'Present today',
                value: rollTaken == 0 ? '—' : '${summary.presentToday}',
                icon: Icons.how_to_reg_outlined,
                colour: GlassLiquidTheme.accentGreen,
                // "Roll not taken" and "nobody came" are different facts.
                badge: rollTaken == 0
                    ? 'Roll not taken'
                    : '${summary.absentToday} absent  ·  '
                          '${summary.lateToday} late',
              ),
              (
                title: 'Marks entered',
                value: '${summary.marksEntered}',
                icon: Icons.edit_note_outlined,
                colour: GlassLiquidTheme.accentBlue,
                badge: summary.termName.isEmpty ? null : summary.termName,
              ),
              (
                title: 'Fees billed',
                value: _money.format(billed),
                icon: Icons.receipt_long_outlined,
                colour: GlassLiquidTheme.accentPurple,
                badge: null,
              ),
              (
                title: 'Fees collected',
                value: _money.format(collected),
                icon: Icons.payments_outlined,
                colour: GlassLiquidTheme.accentGreen,
                badge: billed <= 0
                    ? null
                    : '${(collected / billed * 100).round()}% of billed',
              ),
              (
                title: 'Outstanding',
                value: _money.format(outstanding < 0 ? 0 : outstanding),
                icon: Icons.account_balance_wallet_outlined,
                colour: outstanding > 0
                    ? GlassLiquidTheme.accentOrange
                    : GlassLiquidTheme.accentGreen,
                badge: null,
              ),
            ])
              SizedBox(
                width: width,
                child: GlassStatCard(
                  title: card.title,
                  value: card.value,
                  icon: card.icon,
                  color: card.colour,
                  badge: card.badge,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _projectWorkWarning(SchoolSummary summary) {
    final n = summary.withoutProjectWork;
    return GlassPanel(
      child: Row(
        children: [
          Icon(
            Icons.error_outline,
            size: 20,
            color: GlassLiquidTheme.accentOrange,
          ),
          const SizedBox(width: GlassLiquidTheme.spacingMedium),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  n == 1
                      ? '1 O-level candidate has no Project Work score'
                      : '$n O-level candidates have no Project Work score',
                  style: GlassLiquidTheme.bodyLarge.copyWith(
                    color: GlassLiquidTheme.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Project Work is mandatory and its absence fails the whole '
                  'certificate, not one subject. Each of these is a Result 2 '
                  'as things stand. Record it on Exams > Results.',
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

  Widget _classTable() {
    if (_classes.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.meeting_room_outlined,
        title: 'No classes yet',
        subtitle: 'Add them on Curriculum.',
      );
    }
    return GlassDataTable(
      columns: const ['Class', 'Level', 'On roll', 'Marked this term'],
      rows: [
        for (final row in _classes)
          [
            Text(row.name),
            Text(
              row.level == SecondaryDatabase.levelA ? 'A-level' : 'O-level',
              style: TextStyle(
                color: row.level == SecondaryDatabase.levelA
                    ? GlassLiquidTheme.accentPurple
                    : GlassLiquidTheme.textSecondary,
              ),
            ),
            Text('${row.roll}'),
            Text(
              row.roll == 0 ? '—' : '${row.marked} of ${row.roll}',
              style: TextStyle(
                color: row.roll > 0 && row.marked < row.roll
                    ? GlassLiquidTheme.accentOrange
                    : GlassLiquidTheme.textPrimary,
              ),
            ),
          ],
      ],
    );
  }
}

class _ClassRow {
  const _ClassRow({
    required this.name,
    required this.level,
    required this.roll,
    required this.marked,
  });

  final String name;
  final String level;
  final int roll;

  /// How many of the class have at least one mark this term. Not a percentage
  /// of papers: a teacher wants to know whose column is still empty.
  final int marked;
}
