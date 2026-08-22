import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/school_manager_database.dart';

/// The whole class as a spreadsheet, and one Save.
///
/// It used to be a dialog per mark. Forty pupils by eight subjects is three
/// hundred and twenty dialogs, each a click to open, a number, and a click to
/// close, and a class teacher with a pile of scripts simply does not do that —
/// they keep the marks in a book, which is the thing the software was supposed
/// to replace.
///
/// So every cell is a field, tabbing moves along the row, the total updates as
/// it is typed, and nothing reaches the database until Save. Typing across a
/// whole class before looking up is the point.
class MarksEntrySection extends StatefulWidget {
  const MarksEntrySection({
    super.key,
    required this.classId,
    required this.term,
    this.onSaved,
  });

  final int classId;
  final String term;

  /// Lets the screen above refresh its term list once a brand-new term has
  /// marks against it for the first time.
  final Future<void> Function()? onSaved;

  @override
  State<MarksEntrySection> createState() => _MarksEntrySectionState();
}

class _MarksEntrySectionState extends State<MarksEntrySection> {
  final _db = SchoolDatabase.instance;

  Institution? _school;
  List<Map<String, Object?>> _subjects = const [];
  List<Map<String, Object?>> _students = const [];
  Map<(int, int), double> _saved = const {};

  /// What the grid is handed, built once per reload rather than once per
  /// keystroke — and the token that tells it a reload has actually happened.
  Map<(int, int), double> _gridValues = const {};
  int _generation = 0;

  /// Edits not yet written, keyed by (studentId, subjectId). A null value is a
  /// cleared mark — which is how a mark entered against the wrong child is
  /// taken back, and is not the same as a zero.
  final _pending = <(int, int), double?>{};
  final _invalid = <(int, int)>{};

  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final school = await _db.institution();
    final subjects = await _db.subjects();
    final students = await _db.students(classId: widget.classId);

    final saved = <(int, int), double>{};
    for (final row in await _db.marksFor(widget.classId, widget.term)) {
      saved[(row['student_id'] as int, row['subject_id'] as int)] =
          (row['score'] as num).toDouble();
    }

    if (!mounted) return;
    setState(() {
      _school = school;
      _subjects = subjects;
      _students = students;
      _saved = saved;
      _gridValues = {
        for (final entry in saved.entries)
          (entry.key.$1, subjects.indexWhere((s) => s['id'] == entry.key.$2)):
              entry.value,
      };
      _generation++;
      _pending.clear();
      _invalid.clear();
      _loading = false;
    });
  }

  Future<void> _save() async {
    if (_pending.isEmpty || _invalid.isNotEmpty) return;
    setState(() => _saving = true);

    // Column index back to subject id. The grid speaks in positions because it
    // knows nothing about subjects; the database speaks in ids.
    final marks = <(int, int), double?>{
      for (final entry in _pending.entries) entry.key: entry.value,
    };

    try {
      final written = await _db.saveMarks(term: widget.term, marks: marks);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$written mark${written == 1 ? '' : 's'} saved for ${widget.term}',
          ),
        ),
      );
      await widget.onSaved?.call();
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
    if (_subjects.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.menu_book_outlined,
        title: 'No subjects yet',
        subtitle: 'Add a subject before marks can be entered.',
      );
    }
    if (_students.isEmpty) {
      return GlassEmptyState(
        icon: Icons.people_outline,
        title:
            'Nobody in this ${_school?.classNoun.toLowerCase() ?? 'class'} yet',
      );
    }

    final school = _school;
    final dirty = _pending.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _invalid.isNotEmpty
                    ? '${_invalid.length} cell'
                          '${_invalid.length == 1 ? '' : 's'} out of range — '
                          'a mark is 0 to 100'
                    : dirty
                    ? '${_pending.length} unsaved '
                          'change${_pending.length == 1 ? '' : 's'}'
                    : 'Marks out of 100 per subject. Totals add up as you type.',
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
        Expanded(
          child: SingleChildScrollView(
            child: GlassMarkGrid(
              columns: [
                for (final (index, subject) in _subjects.indexed)
                  (
                    title: '${index + 1}. ${subject['name']}',
                    subtitle: '/100',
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
              codeFor: school?.gradeFor,
              onChanged: (edit) {
                final key = (edit.rowId, _subjects[edit.columnIndex]['id'] as int);
                setState(() {
                  if (!edit.valid) {
                    _invalid.add(key);
                    // Drop anything half-typed for this cell, or the count of
                    // unsaved changes keeps a value the teacher has since
                    // typed over with a typo.
                    _pending.remove(key);
                    return;
                  }
                  _invalid.remove(key);
                  // Typing a mark back to what it already was is not a change,
                  // and counting it as one would leave "3 unsaved changes" on
                  // screen after somebody undid all three.
                  if (_saved[key] == edit.value) {
                    _pending.remove(key);
                  } else {
                    _pending[key] = edit.value;
                  }
                });
              },
            ),
          ),
        ),
      ],
    );
  }
}
