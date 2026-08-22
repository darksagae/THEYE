import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/secondary_manager_database.dart';
import 'widgets.dart';

/// The whole class as a spreadsheet: students down, subjects across, one Save.
///
/// It used to be a dialog per mark — pick a subject, then click Enter on each
/// of thirty rows, then pick the next subject. Eight subjects by thirty is two
/// hundred and forty dialogs, and a teacher with a pile of scripts does not do
/// that; they keep the marks in a book, which is the thing this was supposed
/// to replace.
///
/// **The component and the paper stay selectors, and the subjects become
/// columns.** A mark belongs to a component and a paper, and mixing continuous
/// assessment into an examination column would be a wrong mark rather than an
/// untidy one. The paper selector is the part that matters: a subject's paper
/// count is a property of the subject and it has just moved for every A-level
/// subject, so the papers offered come from the subjects rather than from a
/// constant.
///
/// A student who does not take a subject gets a cell that says so. At A-level
/// most of the grid is that — a PCM candidate has no History column to fill —
/// and a blank cell there would look like a mark somebody forgot.
class MarksSection extends StatefulWidget {
  const MarksSection({
    super.key,
    required this.classId,
    required this.termId,
    required this.level,
  });

  final int classId;
  final int termId;
  final String level;

  @override
  State<MarksSection> createState() => _MarksSectionState();
}

class _MarksSectionState extends State<MarksSection> {
  final _db = SecondaryDatabase.instance;

  List<Map<String, Object?>> _subjects = const [];
  List<AssessmentComponent> _components = const [];
  List<Map<String, Object?>> _students = const [];
  Map<(int, int), double> _saved = const {};

  /// What the grid is handed, built once per reload rather than once per
  /// keystroke — and the token that tells it a reload has actually happened.
  Map<(int, int), double> _gridValues = const {};
  int _generation = 0;

  /// Which subjects each student actually takes. The reason a cell is greyed.
  Map<int, Set<int>> _taken = const {};
  GradeScale? _scale;

  /// Edits not yet written, keyed by (studentId, subjectId). A null value is a
  /// cleared mark, which is not the same as a zero.
  final _pending = <(int, int), double?>{};
  final _invalid = <(int, int)>{};

  int? _componentId;
  int _paper = 1;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// The most papers any subject at this level is examined in — how many the
  /// paper selector offers.
  int get _maxPapers => _subjects.fold<int>(
    1,
    (most, s) => (s['papers'] as int) > most ? s['papers'] as int : most,
  );

  Future<void> _load() async {
    final subjects = await _db.subjects(level: widget.level);
    final components = await _db.componentsFor(widget.level);
    if (_componentId == null || !components.any((c) => c.id == _componentId)) {
      _componentId = components.isEmpty ? null : components.first.id;
    }
    final students = await _db.students(classId: widget.classId);

    final saved = <(int, int), double>{};
    final taken = <int, Set<int>>{};
    for (final student in students) {
      final id = student['id'] as int;
      taken[id] = {
        for (final subject in await _db.subjectsOf(id)) subject['id'] as int,
      };
      if (_componentId == null) continue;
      for (final mark in await _db.marksFor(studentId: id, termId: widget.termId)) {
        if (mark['component_id'] == _componentId && mark['paper'] == _paper) {
          saved[(id, mark['subject_id'] as int)] =
              (mark['score'] as num).toDouble();
        }
      }
    }

    final scale = await _db.activeScale(widget.level);

    if (!mounted) return;
    setState(() {
      _subjects = subjects;
      _components = components;
      _students = students;
      _saved = saved;
      _gridValues = {
        for (final entry in saved.entries)
          (entry.key.$1, subjects.indexWhere((s) => s['id'] == entry.key.$2)):
              entry.value,
      };
      _generation++;
      _taken = taken;
      _scale = scale;
      _pending.clear();
      _invalid.clear();
      _loading = false;
    });
  }

  Future<void> _save() async {
    if (_pending.isEmpty || _invalid.isNotEmpty || _componentId == null) return;
    setState(() => _saving = true);

    try {
      final written = await _db.saveMarks(
        termId: widget.termId,
        componentId: _componentId!,
        paper: _paper,
        marks: Map.of(_pending),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$written mark${written == 1 ? '' : 's'} saved'),
        ),
      );
      await _load();
    } on ArgumentError catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final dirty = _pending.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FilterBar(
          children: [
            GlassSelect<int>(
              label: 'Component',
              value: _componentId ?? -1,
              // "Continuous Assessment  20%" is the longest label this holds,
              // and it is the one that tells a teacher which of the two marks
              // they are entering.
              width: 252,
              options: [
                for (final c in _components)
                  (c.id, '${c.name}  ${c.weight.round()}%'),
              ],
              onChanged: (id) {
                setState(() {
                  _componentId = id;
                  _loading = true;
                });
                _load();
              },
            ),
            if (_maxPapers > 1)
              GlassSelect<int>(
                label: 'Paper',
                value: _paper,
                width: 130,
                options: [
                  for (var p = 1; p <= _maxPapers; p++) (p, 'Paper $p'),
                ],
                onChanged: (p) {
                  setState(() {
                    _paper = p;
                    _loading = true;
                  });
                  _load();
                },
              ),
          ],
        ),
        const SizedBox(height: GlassLiquidTheme.spacingMedium),
        Row(
          children: [
            Expanded(
              child: Text(
                _invalid.isNotEmpty
                    ? '${_invalid.length} cell'
                          '${_invalid.length == 1 ? '' : 's'} out of range — '
                          'a score is 0 to 100'
                    : dirty
                    ? '${_pending.length} unsaved '
                          'change${_pending.length == 1 ? '' : 's'}'
                    : 'Scores out of 100. Totals add up as you type.',
                style: GlassLiquidTheme.caption.copyWith(
                  color: _invalid.isNotEmpty
                      ? GlassLiquidTheme.accentRed
                      : dirty
                      ? GlassLiquidTheme.accentOrange
                      : GlassLiquidTheme.textTertiary,
                ),
              ),
            ),
            GlassActionButton(
              icon: _saving ? Icons.hourglass_top : Icons.save_outlined,
              label: _saving
                  ? 'Saving…'
                  : dirty
                  ? 'Save ${_pending.length}'
                  : 'Save',
              // Refusing rather than hiding: a Save that vanishes when a cell
              // is wrong leaves somebody hunting for the button instead of for
              // the typo the message is pointing at.
              onPressed: (!dirty || _invalid.isNotEmpty || _saving)
                  ? () {}
                  : _save,
            ),
          ],
        ),
        const SizedBox(height: GlassLiquidTheme.spacingSmall),
        Expanded(child: _grid()),
      ],
    );
  }

  Widget _grid() {
    if (_subjects.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.menu_book_outlined,
        title: 'No subjects at this level yet',
        subtitle: 'Add them on Curriculum.',
      );
    }
    if (_students.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.people_outline,
        title: 'Nobody in this class yet',
      );
    }
    if (_componentId == null) {
      return const GlassEmptyState(
        icon: Icons.tune,
        title: 'No assessment components at this level',
      );
    }

    return SingleChildScrollView(
      child: GlassMarkGrid(
        columns: [
          for (final subject in _subjects)
            (
              title: (subject['code'] ?? '') as String,
              subtitle: (subject['name'] ?? '') as String,
            ),
        ],
        rows: [
          for (final student in _students)
            (
              id: student['id'] as int,
              title: (student['name'] ?? '') as String,
              subtitle: (student['admission_no'] ?? '') as String,
            ),
        ],
        values: _gridValues,
        generation: _generation,
        // The total across subjects is not a number this level reports — an
        // O-level result is per subject and an A-level one is points — so the
        // column would be arithmetic nobody asked for.
        showTotal: false,
        columnWidth: 88,
        codeFor: _scale?.gradeFor,
        enabledAt: (studentId, columnIndex) {
          final subject = _subjects[columnIndex];
          // A subject with fewer papers than the one selected has no Paper 2
          // to mark, and a student who does not take it has nothing at all.
          if ((subject['papers'] as int) < _paper) return false;
          return _taken[studentId]?.contains(subject['id'] as int) ?? false;
        },
        onChanged: (edit) {
          final key = (edit.rowId, _subjects[edit.columnIndex]['id'] as int);
          setState(() {
            if (!edit.valid) {
              _invalid.add(key);
              // Drop anything half-typed for this cell, or the count of
              // unsaved changes keeps a value the teacher has since typed over
              // with a typo.
              _pending.remove(key);
              return;
            }
            _invalid.remove(key);
            // Typing a mark back to what it already was is not a change, and
            // counting it as one would leave "3 unsaved changes" on screen
            // after somebody undid all three.
            if (_saved[key] == edit.value) {
              _pending.remove(key);
            } else {
              _pending[key] = edit.value;
            }
          });
        },
      ),
    );
  }
}
