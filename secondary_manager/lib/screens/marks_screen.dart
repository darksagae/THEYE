import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/secondary_manager_database.dart';
import 'widgets.dart';

/// Marks entry: one class, one subject, one component, one paper at a time.
///
/// Four selectors rather than a single grid, because that is how marks arrive.
/// A subject teacher holds one class list for one paper of one component —
/// nobody sits down with every mark for every subject at once, and a screen
/// that pretends otherwise is a screen that gets marks entered in the wrong
/// column.
///
/// The paper selector is the part that matters. A subject's paper count is a
/// property of the subject and it has just moved for every A-level subject, so
/// the papers offered here come from the subject rather than from a constant.
class MarksScreen extends StatefulWidget {
  const MarksScreen({super.key});

  @override
  State<MarksScreen> createState() => _MarksScreenState();
}

class _MarksScreenState extends State<MarksScreen> {
  final _db = SecondaryDatabase.instance;

  List<Map<String, Object?>> _classes = const [];
  List<Map<String, Object?>> _subjects = const [];
  List<Map<String, Object?>> _terms = const [];
  List<AssessmentComponent> _components = const [];
  List<Map<String, Object?>> _students = const [];
  Map<int, double> _scores = {};
  GradeScale? _scale;

  int? _classId;
  int? _subjectId;
  int? _termId;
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
    final classes = await _db.classes();
    _classId ??= classes.isEmpty ? null : classes.first['id'] as int;
    final terms = await _db.terms();
    _termId ??= (await _db.currentTerm())?['id'] as int?;

    final level = _classId == null
        ? SecondaryDatabase.levelO
        : (classes.firstWhere((c) => c['id'] == _classId)['level'] ?? 'o')
              as String;

    final subjects = await _db.subjects(level: level);
    if (_subjectId == null ||
        !subjects.any((s) => s['id'] == _subjectId)) {
      _subjectId = subjects.isEmpty ? null : subjects.first['id'] as int;
    }

    final components = await _db.componentsFor(level);
    if (_componentId == null ||
        !components.any((c) => c.id == _componentId)) {
      _componentId = components.isEmpty ? null : components.first.id;
    }

    final students = _classId == null
        ? <Map<String, Object?>>[]
        : await _db.students(classId: _classId);

    final scores = <int, double>{};
    if (_subjectId != null && _termId != null && _componentId != null) {
      for (final student in students) {
        final marks = await _db.marksFor(
          studentId: student['id'] as int,
          termId: _termId!,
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

    final scale = await _db.activeScale(level);

    if (!mounted) return;
    setState(() {
      _classes = classes;
      _subjects = subjects;
      _terms = terms;
      _components = components;
      _students = students;
      _scores = scores;
      _scale = scale;
      _loading = false;
    });
  }

  Future<void> _enter(Map<String, Object?> student) async {
    if (_subjectId == null || _termId == null || _componentId == null) return;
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
        termId: _termId!,
        componentId: _componentId!,
        paper: _paper,
      );
    } else {
      await _db.saveMark(
        studentId: student['id'] as int,
        subjectId: _subjectId!,
        termId: _termId!,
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
    final papers = (_subject?['papers'] ?? 1) as int;
    final marked = _scores.length;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.edit_note,
        title: 'Marks',
        pill: _students.isEmpty
            ? null
            : '$marked of ${_students.length} entered',
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _row('Class', [
                  for (final c in _classes)
                    SelectablePill(
                      label: (c['name'] ?? '') as String,
                      selected: c['id'] == _classId,
                      accent: c['level'] == SecondaryDatabase.levelA
                          ? GlassLiquidTheme.accentPurple
                          : null,
                      onTap: () {
                        setState(() {
                          _classId = c['id'] as int;
                          _subjectId = null;
                          _componentId = null;
                          _paper = 1;
                        });
                        _load();
                      },
                    ),
                ]),
                _row('Term', [
                  for (final t in _terms)
                    SelectablePill(
                      label: (t['name'] ?? '') as String,
                      selected: t['id'] == _termId,
                      onTap: () {
                        setState(() => _termId = t['id'] as int);
                        _load();
                      },
                    ),
                ]),
                _row('Subject', [
                  for (final s in _subjects)
                    SelectablePill(
                      label: (s['name'] ?? '') as String,
                      selected: s['id'] == _subjectId,
                      onTap: () {
                        setState(() {
                          _subjectId = s['id'] as int;
                          _paper = 1;
                        });
                        _load();
                      },
                    ),
                ]),
                _row('Component', [
                  for (final c in _components)
                    SelectablePill(
                      label: '${c.name}  ${c.weight.round()}%',
                      selected: c.id == _componentId,
                      onTap: () {
                        setState(() => _componentId = c.id);
                        _load();
                      },
                    ),
                ]),
                if (papers > 1)
                  _row('Paper', [
                    for (var p = 1; p <= papers; p++)
                      SelectablePill(
                        label: 'Paper $p',
                        selected: p == _paper,
                        accent: GlassLiquidTheme.accentOrange,
                        onTap: () {
                          setState(() => _paper = p);
                          _load();
                        },
                      ),
                  ]),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                Expanded(child: _table()),
              ],
            ),
    );
  }

  Widget _row(String label, List<Widget> children) {
    if (children.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: GlassLiquidTheme.spacingSmall),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 84,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                label,
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final child in children)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: child,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _table() {
    if (_students.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.people_outline,
        title: 'Nobody in this class yet',
      );
    }
    if (_subjectId == null || _componentId == null || _termId == null) {
      return const GlassEmptyState(
        icon: Icons.tune,
        title: 'Pick a subject, a term and a component',
      );
    }

    return SingleChildScrollView(
      child: GlassDataTable(
        columns: const ['', 'Adm. no', 'Student', 'Score', 'Grade', ''],
        rows: [
          for (final student in _students)
            _studentRow(student),
        ],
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
