import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/secondary_manager_database.dart';
import 'marks_screen.dart';
import 'ranking_section.dart';
import 'results_screen.dart';
import 'widgets.dart';

/// Everything to do with an examination, behind one tab.
///
/// Marks and Results were two destinations, and they are one job: a teacher
/// enters a class's marks and then looks at what they came to. Splitting them
/// meant re-choosing the same class and the same term on the second screen,
/// which is both tedious and the way a term's marks end up read against the
/// wrong term.
///
/// So **the class and the term are chosen once, here**, and the three sections
/// below inherit them:
///
///  * **Marks entry** — one class, one subject, one component, one paper.
///  * **Results** — one student's slip, and the single report card.
///  * **Ranking** — the class in order, and bulk report cards.
///
/// Both filters are dropdowns rather than rows of pills. A school five years
/// old has fifteen terms, and fifteen pills scroll off the side of the screen.
class ExamsScreen extends StatefulWidget {
  const ExamsScreen({super.key});

  @override
  State<ExamsScreen> createState() => _ExamsScreenState();
}

enum _Section { marks, results, ranking }

class _ExamsScreenState extends State<ExamsScreen> {
  final _db = SecondaryDatabase.instance;

  List<Map<String, Object?>> _classes = const [];
  List<Map<String, Object?>> _terms = const [];
  _Section _section = _Section.marks;
  int? _classId;
  int? _termId;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final classes = await _db.classes();
    final terms = await _db.terms();
    _classId ??= classes.isEmpty ? null : classes.first['id'] as int;
    // The current term, because that is what somebody opening this screen is
    // almost always working on. Everything else is one dropdown away.
    _termId ??= (await _db.currentTerm())?['id'] as int?;
    if (!mounted) return;
    setState(() {
      _classes = classes;
      _terms = terms;
      _loading = false;
    });
  }

  String get _level {
    final match = _classes.where((c) => c['id'] == _classId);
    return match.isEmpty
        ? SecondaryDatabase.levelO
        : (match.first['level'] ?? SecondaryDatabase.levelO) as String;
  }

  String get _className {
    final match = _classes.where((c) => c['id'] == _classId);
    return match.isEmpty ? '' : (match.first['name'] ?? '') as String;
  }

  @override
  Widget build(BuildContext context) {
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.assignment_outlined,
        title: 'Exams',
        pill: _className.isEmpty ? null : _className,
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FilterBar(
                  children: [
                    GlassSelect<int>(
                      label: 'Class',
                      value: _classId ?? -1,
                      options: [
                        for (final c in _classes)
                          (c['id'] as int, (c['name'] ?? '') as String),
                      ],
                      onChanged: (id) => setState(() => _classId = id),
                    ),
                    GlassSelect<int>(
                      label: 'Term',
                      value: _termId ?? -1,
                      options: [
                        for (final t in _terms)
                          (t['id'] as int, (t['name'] ?? '') as String),
                      ],
                      onChanged: (id) => setState(() => _termId = id),
                    ),
                  ],
                ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                GlassSegmented<_Section>(
                  selected: _section,
                  onChanged: (s) => setState(() => _section = s),
                  options: const [
                    (_Section.marks, 'Marks entry', null),
                    (_Section.results, 'Results', null),
                    (_Section.ranking, 'Ranking', null),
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
    final termId = _termId;
    if (classId == null) {
      return const GlassEmptyState(
        icon: Icons.meeting_room_outlined,
        title: 'No classes yet',
        subtitle: 'Add them on Curriculum.',
      );
    }
    if (termId == null) {
      return const GlassEmptyState(
        icon: Icons.event_outlined,
        title: 'No terms yet',
        subtitle: 'Add one on Curriculum — a mark has to belong to a term.',
      );
    }

    // Keyed on the filters so changing either rebuilds the section from the
    // database rather than leaving the previous class's marks on screen while
    // it reloads.
    final key = ValueKey('${_section.name}-$classId-$termId');
    return switch (_section) {
      _Section.marks => MarksSection(
        key: key,
        classId: classId,
        termId: termId,
        level: _level,
      ),
      _Section.results => ResultsSection(
        key: key,
        classId: classId,
        termId: termId,
      ),
      _Section.ranking => RankingSection(
        key: key,
        classId: classId,
        termId: termId,
        className: _className,
      ),
    };
  }
}
