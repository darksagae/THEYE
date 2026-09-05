import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/school_manager_database.dart';
import 'widgets.dart';
import 'package:theye_ui/theme.dart';

/// The one screen a head teacher opens first.
///
/// Three questions, in the order they get asked: **who is here**, **what has
/// been marked**, and **what has been paid**. Everything on it is a number
/// somebody is answerable for at a staff meeting.
///
/// The uncomfortable figure is on it deliberately. Classes with nothing marked
/// this term are invisible until the week report cards are due, and by then
/// the marks are a fortnight of evenings away.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _db = SchoolDatabase.instance;
  final _money = NumberFormat('#,##0');

  SchoolSummary? _summary;
  Institution? _school;
  List<String> _terms = const [];
  List<_ClassRow> _classes = const [];
  String? _term;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final school = await _db.institution();
    final terms = await _db.markTerms();
    _term ??= terms.isEmpty ? _defaultTerm() : terms.first;
    final summary = await _db.dashboardSummary(term: _term);

    final classes = <_ClassRow>[];
    for (final row in await _db.classes()) {
      final id = row['id'] as int;
      final roll = await _db.students(classId: id);
      final marked = <int>{
        for (final mark in await _db.marksFor(id, _term!))
          mark['student_id'] as int,
      };
      classes.add(
        _ClassRow(
          name: (row['name'] ?? '') as String,
          roll: roll.length,
          marked: marked.length,
        ),
      );
    }

    if (!mounted) return;
    setState(() {
      _school = school;
      _terms = terms;
      _summary = summary;
      _classes = classes;
      _loading = false;
    });
  }

  /// "2026 T3" — derived from the calendar so a school with no marks yet still
  /// lands on the term it is actually in.
  static String _defaultTerm() {
    final now = DateTime.now();
    final term = now.month <= 4 ? 1 : (now.month <= 8 ? 2 : 3);
    return '${now.year} T$term';
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.space_dashboard_outlined,
        title: 'Dashboard',
        pill: _term,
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
                        GlassSelect<String>(
                          label: 'Term',
                          value: _term ?? '',
                          options: [for (final t in _terms) (t, t)],
                          onChanged: (t) {
                            setState(() {
                              _term = t;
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
                if (summary.classes > summary.classesWithMarks) ...[
                  _unmarkedWarning(summary),
                  const SizedBox(height: GlassLiquidTheme.spacingLarge),
                ],
                Text(
                  '${_school?.classNoun ?? 'Class'}es',
                  style: GlassLiquidTheme.heading3,
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                _classTable(),
              ],
            ),
    );
  }

  Widget _cards(SchoolSummary summary) {
    final outstanding = summary.feesBilled - summary.feesCollected;
    final rollTaken =
        summary.presentToday + summary.absentToday + summary.lateToday;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Four across on a desktop, fewer on a narrow window. A stat card that
        // shrinks below about 210px stops being readable at a glance, which is
        // the only thing it is for.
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
              // The tab this card is a number pulled from. A head teacher
              // reading "3 of 8 classes marked" wants Exams under their
              // finger, not a stat to admire.
              String openTab,
            })>[
              (
                title: 'Pupils',
                value: '${summary.students}',
                icon: Icons.groups_outlined,
                colour: GlassLiquidTheme.accentBlue,
                badge: '${summary.classes} classes',
                openTab: 'Pupils',
              ),
              (
                title: 'Subjects',
                value: '${summary.subjects}',
                icon: Icons.menu_book_outlined,
                colour: GlassLiquidTheme.accentPurple,
                badge: null,
                openTab: 'Exams',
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
                openTab: 'Attendance',
              ),
              (
                title: 'Marks entered',
                value: '${summary.marksEntered}',
                icon: Icons.edit_note_outlined,
                colour: GlassLiquidTheme.accentBlue,
                badge:
                    '${summary.classesWithMarks} of ${summary.classes} classes',
                openTab: 'Exams',
              ),
              (
                title: 'Fees billed',
                value: _money.format(summary.feesBilled),
                icon: Icons.receipt_long_outlined,
                colour: GlassLiquidTheme.accentPurple,
                badge: null,
                openTab: 'Fee Desk',
              ),
              (
                title: 'Fees collected',
                value: _money.format(summary.feesCollected),
                icon: Icons.payments_outlined,
                colour: GlassLiquidTheme.accentGreen,
                badge: summary.feesBilled <= 0
                    ? null
                    : '${(summary.feesCollected / summary.feesBilled * 100).round()}'
                          '% of billed',
                openTab: 'Fee Desk',
              ),
              (
                title: 'Outstanding',
                value: _money.format(outstanding < 0 ? 0 : outstanding),
                icon: Icons.account_balance_wallet_outlined,
                colour: outstanding > 0
                    ? GlassLiquidTheme.accentOrange
                    : GlassLiquidTheme.accentGreen,
                badge: null,
                openTab: 'Fee Desk',
              ),
            ])
              SizedBox(
                width: width,
                child: GlassStatCard(
                  onTap: () => PosShellNav.of(context)?.open(card.openTab),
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

  Widget _unmarkedWarning(SchoolSummary summary) {
    final n = summary.classes - summary.classesWithMarks;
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
                      ? '1 class has no marks for ${summary.term}'
                      : '$n classes have no marks for ${summary.term}',
                  style: GlassLiquidTheme.bodyLarge.copyWith(
                    color: GlassLiquidTheme.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'A class with nothing entered is invisible until the week '
                  'report cards are due, and by then the marks are a '
                  'fortnight of evenings away. Enter them on Exams.',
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
      );
    }
    return GlassDataTable(
      columns: const ['Class', 'On roll', 'Marked this term'],
      rows: [
        for (final row in _classes)
          [
            Text(row.name),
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
    required this.roll,
    required this.marked,
  });

  final String name;
  final int roll;

  /// How many of the class have at least one mark this term. Not a percentage
  /// of papers: a teacher wants to know whose row is still empty.
  final int marked;
}
