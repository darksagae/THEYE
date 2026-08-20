import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/school_manager_database.dart';
import '../services/report_card_pdf.dart';

/// Marks entry, and the report card that falls out of it.
///
/// The database has had `subjects` and `marks` since the first schema and no
/// screen has ever read them — so a school could be billed, registered and
/// audited here, and still had to keep its grades in a book. This is that
/// screen.
///
/// Laid out as a class-and-term grid rather than a form per student, because
/// that is how marks physically arrive: one subject teacher, one class list,
/// one column at a time.
class GradebookScreen extends StatefulWidget {
  const GradebookScreen({super.key});

  @override
  State<GradebookScreen> createState() => _GradebookScreenState();
}

class _GradebookScreenState extends State<GradebookScreen> {
  final _db = SchoolDatabase.instance;

  Institution? _school;
  List<Map<String, Object?>> _classes = const [];
  List<Map<String, Object?>> _subjects = const [];
  List<Map<String, Object?>> _students = const [];

  /// (studentId, subjectId) -> score.
  Map<(int, int), double> _marks = {};

  int? _classId;
  String _term = _defaultTerm();
  bool _loading = true;

  /// "2026 T3" — a sane starting point rather than a blank field, derived from
  /// the calendar so a teacher opening this in September is not typing the
  /// year in by hand every time.
  static String _defaultTerm() {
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
    final subjects = await _db.subjects();
    _classId ??= classes.isEmpty ? null : classes.first['id'] as int;

    final students = _classId == null
        ? <Map<String, Object?>>[]
        : (await _db.students())
              .where((s) => s['class_id'] == _classId)
              .toList();

    final marks = <(int, int), double>{};
    if (_classId != null) {
      for (final row in await _db.marksFor(_classId!, _term)) {
        marks[(row['student_id'] as int, row['subject_id'] as int)] =
            (row['score'] as num).toDouble();
      }
    }

    if (!mounted) return;
    setState(() {
      _school = school;
      _classes = classes;
      _subjects = subjects;
      _students = students;
      _marks = marks;
      _loading = false;
    });
  }

  Future<void> _editMark(int studentId, String studentName, int subjectId,
      String subjectName) async {
    final existing = _marks[(studentId, subjectId)];
    final controller = TextEditingController(
      text: existing == null ? '' : _trimZero(existing),
    );
    String? error;

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => GlassDialog(
          title: subjectName,
          icon: Icons.edit_note,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$studentName — $_term',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              GlassInputField(
                controller: controller,
                labelText: 'Score out of 100',
                keyboardType: TextInputType.number,
                onSubmitted: (_) => Navigator.of(context).pop(true),
              ),
              if (error != null) ...[
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                Text(
                  error!,
                  style: GlassLiquidTheme.caption.copyWith(color: Colors.orange),
                ),
              ],
            ],
          ),
          actions: [
            if (existing != null)
              GlassDialogButton(
                label: 'Clear',
                onPressed: () => Navigator.of(context).pop(false),
              ),
            GlassDialogButton(
              label: 'Save',
              primary: true,
              onPressed: () {
                final value = double.tryParse(controller.text.trim());
                if (value == null || value < 0 || value > 100) {
                  setDialogState(() => error = 'Enter a score between 0 and 100');
                  return;
                }
                Navigator.of(context).pop(true);
              },
            ),
          ],
        ),
      ),
    );

    controller.dispose();
    if (saved == null) return;

    if (saved) {
      await _db.saveMark(
        studentId: studentId,
        subjectId: subjectId,
        term: _term,
        score: double.parse(controller.text.trim()),
      );
    } else {
      await _db.deleteMark(
        studentId: studentId,
        subjectId: subjectId,
        term: _term,
      );
    }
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
    await _load();
  }

  Future<void> _editTerm() async {
    final controller = TextEditingController(text: _term);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: 'Term',
        icon: Icons.event_note,
        content: GlassInputField(
          controller: controller,
          labelText: 'Term',
          hintText: '2026 T3',
          onSubmitted: (_) => Navigator.of(context).pop(true),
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

  Future<void> _printCard(int studentId) async {
    final card = await _db.reportCardFor(studentId, _term);
    if (!mounted) return;
    if (card == null) {
      _say('No marks recorded for this student in $_term.');
      return;
    }
    final path = await ReportCardPdf.save(card);
    if (!mounted) return;
    _say('Saved to $path');
  }

  void _say(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  static String _trimZero(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const GlassScreen(
        header: GlassHeader(icon: Icons.grading, title: 'Gradebook'),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.grading,
        title: 'Gradebook — $_term',
        pill: '${_students.length} students',
        actions: [
          GlassActionButton(
            icon: Icons.event_note,
            label: 'Change term',
            onPressed: _editTerm,
          ),
          GlassActionButton(
            icon: Icons.menu_book,
            label: 'Add subject',
            onPressed: _addSubject,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_classes.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final c in _classes)
                    Padding(
                      padding: const EdgeInsets.only(
                        right: GlassLiquidTheme.spacingSmall,
                      ),
                      child: _ClassChip(
                        label: c['name'] as String,
                        selected: c['id'] == _classId,
                        onTap: () {
                          setState(() => _classId = c['id'] as int);
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          Expanded(child: _grid()),
        ],
      ),
    );
  }

  Widget _grid() {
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
        title: 'No students in this ${_school?.classNoun.toLowerCase() ?? 'class'}',
      );
    }

    return SingleChildScrollView(
      child: GlassDataTable(
        columns: [
          'Student',
          for (final s in _subjects) s['name'] as String,
          'Average',
          '',
        ],
        rows: [
          for (final student in _students)
            _row(student['id'] as int, student['name'] as String),
        ],
      ),
    );
  }

  List<Widget> _row(int studentId, String name) {
    final scores = <double>[
      for (final subject in _subjects)
        if (_marks[(studentId, subject['id'] as int)] case final s?) s,
    ];
    final average = scores.isEmpty
        ? null
        : scores.reduce((a, b) => a + b) / scores.length;

    return [
      Text(name, style: const TextStyle(color: Colors.white)),
      for (final subject in _subjects)
        _cell(
          studentId,
          name,
          subject['id'] as int,
          subject['name'] as String,
        ),
      Text(
        average == null
            ? '\u2014'
            : '${_trimZero(average)}  ${_school?.gradeFor(average) ?? ''}',
        style: TextStyle(
          color: average == null ? Colors.white38 : Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
      GlassActionButton(
        icon: Icons.picture_as_pdf,
        label: 'Report card',
        onPressed: () => _printCard(studentId),
      ),
    ];
  }

  /// A tappable score. An unmarked subject shows a dash rather than a zero —
  /// "not marked yet" and "scored nothing" are different facts and a report
  /// card must not confuse them.
  Widget _cell(int studentId, String studentName, int subjectId,
      String subjectName) {
    final score = _marks[(studentId, subjectId)];
    return InkWell(
      onTap: () => _editMark(studentId, studentName, subjectId, subjectName),
      borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusSmall),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Text(
          score == null ? '—' : _trimZero(score),
          style: TextStyle(
            color: score == null ? Colors.white38 : Colors.white,
          ),
        ),
      ),
    );
  }
}

/// A selectable class tab.
///
/// `GlassChip` in theye_ui is a static badge — it takes a colour and no tap
/// handler — so this is the selectable sibling rather than a widening of it.
/// It stays private until a second screen needs one.
class _ClassChip extends StatelessWidget {
  const _ClassChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: selected
              ? GlassLiquidTheme.accentBlue.withValues(alpha: 0.28)
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
          border: Border.all(
            color: selected
                ? GlassLiquidTheme.accentBlue
                : Colors.white.withValues(alpha: 0.16),
          ),
        ),
        child: Text(
          label,
          style: GlassLiquidTheme.bodyMedium.copyWith(
            color: Colors.white,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}
