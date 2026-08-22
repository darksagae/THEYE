import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/secondary_manager_database.dart';
import 'widgets.dart';

/// Marks entry: one class, one subject, one component, one paper at a time.
///
/// Selectors rather than a single grid, because that is how marks arrive. A
/// subject teacher holds one class list for one paper of one component —
/// nobody sits down with every mark for every subject at once, and a screen
/// that pretends otherwise is a screen that gets marks entered in the wrong
/// column.
///
/// The paper selector is the part that matters. A subject's paper count is a
/// property of the subject and it has just moved for every A-level subject, so
/// the papers offered here come from the subject rather than from a constant.
///
/// The class and the term come from [ExamsScreen] above it — chosen once for
/// marks, results and ranking together.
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
  Map<int, double> _scores = {};
  GradeScale? _scale;

  int? _subjectId;
  int? _componentId;
  int _paper = 1;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Map<String, Object?>? get _subject {
    final match = _subjects.where((s) => s['id'] == _subjectId);
    return match.isEmpty ? null : match.first;
  }

  Future<void> _load() async {
    final subjects = await _db.subjects(level: widget.level);
    if (_subjectId == null || !subjects.any((s) => s['id'] == _subjectId)) {
      _subjectId = subjects.isEmpty ? null : subjects.first['id'] as int;
    }

    final components = await _db.componentsFor(widget.level);
    if (_componentId == null || !components.any((c) => c.id == _componentId)) {
      _componentId = components.isEmpty ? null : components.first.id;
    }

    final students = await _db.students(classId: widget.classId);

    final scores = <int, double>{};
    if (_subjectId != null && _componentId != null) {
      for (final student in students) {
        final marks = await _db.marksFor(
          studentId: student['id'] as int,
          termId: widget.termId,
        );
        for (final mark in marks) {
          if (mark['subject_id'] == _subjectId &&
              mark['component_id'] == _componentId &&
              mark['paper'] == _paper) {
            scores[student['id'] as int] = (mark['score'] as num).toDouble();
          }
        }
      }
    }

    final scale = await _db.activeScale(widget.level);

    if (!mounted) return;
    setState(() {
      _subjects = subjects;
      _components = components;
      _students = students;
      _scores = scores;
      _scale = scale;
      _loading = false;
    });
  }

  Future<void> _enter(Map<String, Object?> student) async {
    if (_subjectId == null || _componentId == null) return;
    final existing = _scores[student['id'] as int];
    final controller = TextEditingController(
      text: existing == null ? '' : _trimZero(existing),
    );
    String? error;

    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: (student['name'] ?? '') as String,
          icon: Icons.edit_note,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${_subject?['name']}  ·  paper $_paper  ·  '
                '${_components.firstWhere((c) => c.id == _componentId).name}',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              GlassInputField(
                controller: controller,
                labelText: 'Score out of 100',
                keyboardType: TextInputType.number,
                onSubmitted: (_) => Navigator.of(context).pop('save'),
              ),
              if (error != null) ...[
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                Text(
                  error!,
                  style: GlassLiquidTheme.caption.copyWith(
                    color: GlassLiquidTheme.accentOrange,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            if (existing != null)
              GlassDialogButton(
                label: 'Clear',
                onPressed: () => Navigator.of(context).pop('clear'),
              ),
            GlassDialogButton(
              label: 'Cancel',
              onPressed: () => Navigator.of(context).pop(),
            ),
            GlassDialogButton(
              label: 'Save',
              primary: true,
              onPressed: () {
                final value = double.tryParse(controller.text.trim());
                if (value == null || value < 0 || value > 100) {
                  setInner(() => error = 'Enter a score between 0 and 100');
                  return;
                }
                Navigator.of(context).pop('save');
              },
            ),
          ],
        ),
      ),
    );

    final typed = controller.text.trim();
    controller.dispose();
    if (result == null) return;

    if (result == 'clear') {
      await _db.deleteMark(
        studentId: student['id'] as int,
        subjectId: _subjectId!,
        termId: widget.termId,
        componentId: _componentId!,
        paper: _paper,
      );
    } else {
      await _db.saveMark(
        studentId: student['id'] as int,
        subjectId: _subjectId!,
        termId: widget.termId,
        componentId: _componentId!,
        paper: _paper,
        score: double.parse(typed),
      );
    }
    await _load();
  }

  static String _trimZero(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final papers = (_subject?['papers'] ?? 1) as int;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FilterBar(
          children: [
            GlassSelect<int>(
              label: 'Subject',
              value: _subjectId ?? -1,
              width: 260,
              options: [
                for (final s in _subjects)
                  (s['id'] as int, (s['name'] ?? '') as String),
              ],
              onChanged: (id) {
                setState(() {
                  _subjectId = id;
                  _paper = 1;
                });
                _load();
              },
            ),
            GlassSelect<int>(
              label: 'Component',
              value: _componentId ?? -1,
              // "Continuous Assessment  20%" is the longest label this ever
              // holds, and it is the one that tells a teacher which of the two
              // marks they are entering.
              width: 252,
              options: [
                for (final c in _components)
                  (c.id, '${c.name}  ${c.weight.round()}%'),
              ],
              onChanged: (id) {
                setState(() => _componentId = id);
                _load();
              },
            ),
            if (papers > 1)
              GlassSelect<int>(
                label: 'Paper',
                value: _paper,
                width: 130,
                options: [
                  for (var p = 1; p <= papers; p++) (p, 'Paper $p'),
                ],
                onChanged: (p) {
                  setState(() => _paper = p);
                  _load();
                },
              ),
          ],
        ),
        const SizedBox(height: GlassLiquidTheme.spacingSmall),
        Padding(
          padding: const EdgeInsets.symmetric(
            vertical: GlassLiquidTheme.spacingSmall,
          ),
          child: Text(
            _students.isEmpty
                ? 'Nobody in this class'
                : '${_scores.length} of ${_students.length} entered',
            style: GlassLiquidTheme.caption.copyWith(
              color: GlassLiquidTheme.textTertiary,
            ),
          ),
        ),
        Expanded(child: _table()),
      ],
    );
  }

  Widget _table() {
    if (_students.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.people_outline,
        title: 'Nobody in this class yet',
      );
    }
    if (_subjectId == null || _componentId == null) {
      return const GlassEmptyState(
        icon: Icons.tune,
        title: 'Pick a subject and a component',
      );
    }

    return SingleChildScrollView(
      child: GlassDataTable(
        columns: const ['', 'Adm. no', 'Student', 'Score', 'Grade', ''],
        rows: [for (final student in _students) _studentRow(student)],
      ),
    );
  }

  List<Widget> _studentRow(Map<String, Object?> student) {
    final score = _scores[student['id'] as int];
    return [
      PersonPhoto(
        name: (student['name'] ?? '') as String,
        photoPath: student['photo_path'] as String?,
        size: 30,
      ),
      Text((student['admission_no'] ?? '') as String),
      Text((student['name'] ?? '') as String),
      // A dash, never a zero. "Not marked yet" and "scored nothing" are
      // different facts, and only one of them belongs on a report.
      Text(
        score == null ? '—' : _trimZero(score),
        style: TextStyle(color: score == null ? Colors.white38 : Colors.white),
      ),
      Text(
        score == null ? '—' : (_scale?.gradeFor(score) ?? ''),
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      GlassActionButton(
        icon: Icons.edit,
        label: 'Enter',
        onPressed: () => _enter(student),
      ),
    ];
  }
}
