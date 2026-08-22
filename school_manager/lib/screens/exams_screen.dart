import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/school_manager_database.dart';
import 'marks_entry_section.dart';
import 'ranking_section.dart';
import 'report_cards_section.dart';
import 'widgets.dart';

/// Everything to do with an examination, behind one tab.
///
/// The Gradebook was marks entry with a report-card button on the end of every
/// row, and nothing else: no way to see a class in order, and no way to print
/// more than one card at a time — so a school of four hundred generated four
/// hundred report cards by clicking four hundred buttons.
///
/// Three sections now, over one class and one term chosen once:
///
///  * **Marks entry** — the whole class as a grid, one Save.
///  * **Results & ranking** — the class in order, with the class mean.
///  * **Report cards** — one, a class, or the whole school.
///
/// Both filters are dropdowns rather than rows of chips. A school open five
/// years has fifteen terms, and fifteen chips scroll off the side of a screen.
class ExamsScreen extends StatefulWidget {
  const ExamsScreen({super.key});

  @override
  State<ExamsScreen> createState() => _ExamsScreenState();
}

enum _Section { marks, ranking, cards }

class _ExamsScreenState extends State<ExamsScreen> {
  final _db = SchoolDatabase.instance;

  Institution? _school;
  List<Map<String, Object?>> _classes = const [];
  List<String> _terms = const [];
  _Section _section = _Section.marks;
  int? _classId;
  String _term = defaultTerm();
  bool _loading = true;

  /// "2026 T3" — a sane starting point rather than a blank field, derived from
  /// the calendar so a teacher opening this in September is not typing the
  /// year in by hand every time.
  static String defaultTerm() {
    final now = DateTime.now();
    final term = now.month <= 4 ? 1 : (now.month <= 8 ? 2 : 3);
    return '${now.year} T$term';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final school = await _db.institution();
    final classes = await _db.classes();
    final terms = await _db.markTerms();
    _classId ??= classes.isEmpty ? null : classes.first['id'] as int;
    if (terms.isNotEmpty && !terms.contains(_term)) _term = terms.first;
    if (!mounted) return;
    setState(() {
      _school = school;
      _classes = classes;
      _terms = terms;
      _loading = false;
    });
  }

  /// A term nobody has marked yet has to be typeable, or the very first marks
  /// of a new term have nowhere to go.
  Future<void> _newTerm() async {
    final controller = TextEditingController(text: _term);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: 'Term',
        icon: Icons.event_note,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'A term is whatever this school calls it. Keep the shape the '
              'same across the year — "2026 T1", "2026 T2" — and the list '
              'sorts itself.',
              style: GlassLiquidTheme.caption.copyWith(
                height: 1.4,
                color: GlassLiquidTheme.textTertiary,
              ),
            ),
            const SizedBox(height: GlassLiquidTheme.spacingMedium),
            GlassInputField(
              controller: controller,
              labelText: 'Term',
              hintText: '2026 T3',
              onSubmitted: (_) => Navigator.of(context).pop(true),
            ),
          ],
        ),
        actions: [
          GlassDialogButton(
            label: 'Cancel',
            onPressed: () => Navigator.of(context).pop(false),
          ),
          GlassDialogButton(
            label: 'Use',
            primary: true,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    final term = controller.text.trim();
    controller.dispose();
    if (ok != true || term.isEmpty) return;
    setState(() => _term = term);
    await _load();
  }

  Future<void> _addSubject() async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: 'Add a subject',
        icon: Icons.menu_book,
        content: GlassInputField(
          controller: controller,
          labelText: 'Subject name',
          hintText: 'Mathematics',
          onSubmitted: (_) => Navigator.of(context).pop(true),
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
    );
    final name = controller.text.trim();
    controller.dispose();
    if (ok != true || name.isEmpty) return;
    await _db.addSubject(name);
    setState(() {});
    await _load();
  }

  String get _className {
    final match = _classes.where((c) => c['id'] == _classId);
    return match.isEmpty ? '' : (match.first['name'] ?? '') as String;
  }

  @override
  Widget build(BuildContext context) {
    final noun = _school?.classNoun ?? 'Class';

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.assignment_outlined,
        title: 'Exams',
        pill: _className.isEmpty ? null : '$_className  ·  $_term',
        actions: [
          GlassActionButton(
            icon: Icons.event_note,
            label: 'Change term',
            onPressed: _newTerm,
          ),
          GlassActionButton(
            icon: Icons.menu_book,
            label: 'Add subject',
            onPressed: _addSubject,
          ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FilterBar(
                  children: [
                    GlassSelect<int>(
                      label: noun,
                      value: _classId ?? -1,
                      options: [
                        for (final c in _classes)
                          (c['id'] as int, (c['name'] ?? '') as String),
                      ],
                      onChanged: (id) => setState(() => _classId = id),
                    ),
                    GlassSelect<String>(
                      label: 'Term',
                      value: _term,
                      options: [
                        for (final t in {_term, ..._terms}) (t, t),
                      ],
                      onChanged: (t) => setState(() => _term = t),
                    ),
                  ],
                ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                GlassSegmented<_Section>(
                  selected: _section,
                  onChanged: (s) => setState(() => _section = s),
                  options: const [
                    (_Section.marks, 'Marks entry', null),
                    (_Section.ranking, 'Results & ranking', null),
                    (_Section.cards, 'Report cards', null),
                  ],
                ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                Expanded(child: _body()),
              ],
            ),
    );
  }

  Widget _body() {
    final classId = _classId;
    if (classId == null) {
      return const GlassEmptyState(
        icon: Icons.meeting_room_outlined,
        title: 'No classes yet',
      );
    }

    // Keyed on the filters so changing either rebuilds the section from the
    // database, rather than leaving the previous class's marks on screen while
    // it reloads.
    final key = ValueKey('${_section.name}-$classId-$_term');
    return switch (_section) {
      _Section.marks => MarksEntrySection(
        key: key,
        classId: classId,
        term: _term,
        onSaved: _load,
      ),
      _Section.ranking => RankingSection(
        key: key,
        classId: classId,
        term: _term,
        className: _className,
      ),
      _Section.cards => ReportCardsSection(
        key: key,
        classId: classId,
        term: _term,
        className: _className,
      ),
    };
  }
}
