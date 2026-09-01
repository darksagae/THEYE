import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/campus_manager_database.dart';
import 'widgets.dart';
import 'package:theye_ui/theme.dart';

/// Marks entry, one course register at a time.
///
/// A course and a semester rather than a class and a term, because that is the
/// list a lecturer actually holds: everybody sitting CSC1101 this semester,
/// whichever programme or year they are on. The attempt number is shown beside
/// a retake so nobody enters last year's mark against this year's row.
///
/// Marks go in **per component** — the tests, the assignment, the university
/// examination — because that is how the regulation assesses a course and how
/// a lecturer actually has them. The total is computed, never typed, so it
/// cannot disagree with the parts it is made of.
///
/// A component nobody has marked yet is **missing, not zero**: the weights
/// re-normalise over whatever is in, so a register with coursework entered
/// and the examination still to come shows real coursework marks rather than
/// a column of apparent failures.
class ResultsScreen extends StatefulWidget {
  const ResultsScreen({super.key});

  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends State<ResultsScreen> {
  final _db = CampusDatabase.instance;

  List<Map<String, Object?>> _semesters = const [];
  List<Map<String, Object?>> _courses = const [];
  List<Map<String, Object?>> _register = const [];
  List<AssessmentComponent> _components = const [];
  Map<int, Map<int, double>> _componentScores = const {};
  CampusPolicy? _policy;

  int? _semesterId;
  int? _courseId;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final policy = await _db.policy();
    final components = await _db.components();
    final semesters = await _db.semesters();
    final courses = await _db.courses();
    _semesterId ??= (await _db.currentSemester())?['id'] as int?;
    _courseId ??= courses.isEmpty ? null : courses.first['id'] as int;

    final register = (_semesterId == null || _courseId == null)
        ? <Map<String, Object?>>[]
        : await _db.courseRegister(
            courseId: _courseId!,
            semesterId: _semesterId!,
          );
    final componentScores = (_semesterId == null || _courseId == null)
        ? <int, Map<int, double>>{}
        : await _db.componentScoresForRegister(
            courseId: _courseId!,
            semesterId: _semesterId!,
          );

    if (!mounted) return;
    setState(() {
      _policy = policy;
      _semesters = semesters;
      _courses = courses;
      _register = register;
      _components = components;
      _componentScores = componentScores;
      _loading = false;
    });
  }

  Future<void> _enterMarks(Map<String, Object?> row) async {
    final enrolmentId = row['enrolment_id'] as int;
    final existing = Map<int, double>.from(_componentScores[enrolmentId] ?? {});
    final controllers = {
      for (final component in _components)
        component.id: TextEditingController(
          text: existing[component.id] == null
              ? ''
              : _trimZero(existing[component.id]!),
        ),
    };

    // A total already recorded without a breakdown — a migrated legacy mark,
    // or one typed in directly. Shown so it is not silently overwritten by an
    // empty form.
    final legacyTotal = existing.isEmpty
        ? (row['score'] as num?)?.toDouble()
        : null;

    double? runningTotal() {
      final scores = <int, double>{};
      for (final component in _components) {
        final value = double.tryParse(controllers[component.id]!.text.trim());
        if (value != null) scores[component.id] = value;
      }
      return CampusDatabase.weightedTotal(_components, scores);
    }

    String? error;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) {
          final total = runningTotal();
          return GlassDialog(
            title: (row['name'] ?? '') as String,
            icon: Icons.edit_note,
            width: 460,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${row['registration_no']}'
                  '${(row['attempt'] as int) > 1 ? '  ·  attempt ${row['attempt']}' : ''}',
                  style: GlassLiquidTheme.caption.copyWith(
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
                if (legacyTotal != null) ...[
                  const SizedBox(height: GlassLiquidTheme.spacingSmall),
                  Text(
                    'A total of ${_trimZero(legacyTotal)} is recorded with no '
                    'breakdown. Entering components replaces it.',
                    style: GlassLiquidTheme.caption.copyWith(
                      color: GlassLiquidTheme.accentOrange,
                    ),
                  ),
                ],
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                for (final component in _components) ...[
                  Row(
                    children: [
                      Expanded(
                        child: GlassInputField(
                          controller: controllers[component.id]!,
                          labelText:
                              '${component.name}  (${_trimZero(component.weight)}%)',
                          hintText: 'Out of 100',
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setInner(() {}),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingSmall),
                ],
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Course mark',
                      style: GlassLiquidTheme.bodyMedium.copyWith(
                        color: GlassLiquidTheme.textSecondary,
                      ),
                    ),
                    Text(
                      total == null ? '—' : _trimZero(total),
                      style: GlassLiquidTheme.bodyMedium.copyWith(
                        fontWeight: FontWeight.w700,
                        color: GlassLiquidTheme.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  // Said out loud, because it is the rule most likely to be
                  // mistaken for a bug when the exam has not been marked.
                  'Blank means not marked. The weights re-normalise over '
                  'whatever is entered, so a missing component does not '
                  'count as a zero.',
                  style: GlassLiquidTheme.caption.copyWith(
                    color: GlassLiquidTheme.textTertiary,
                    height: 1.4,
                  ),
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
              if (existing.isNotEmpty || legacyTotal != null)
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
                  for (final component in _components) {
                    final text = controllers[component.id]!.text.trim();
                    if (text.isEmpty) continue;
                    final value = double.tryParse(text);
                    if (value == null || value < 0 || value > 100) {
                      setInner(
                        () => error =
                            '${component.name} must be between 0 and 100',
                      );
                      return;
                    }
                  }
                  Navigator.of(context).pop('save');
                },
              ),
            ],
          );
        },
      ),
    );

    final typed = {
      for (final component in _components)
        component.id: controllers[component.id]!.text.trim(),
    };
    for (final controller in controllers.values) {
      controller.dispose();
    }
    if (result == null) return;

    if (result == 'clear') {
      // Cleared means "not marked yet", which is a different fact from zero
      // and is skipped by the GPA rather than counted as a fail.
      await _db.recordScore(enrolmentId, null);
    } else {
      for (final component in _components) {
        final text = typed[component.id]!;
        await _db.recordComponentScore(
          enrolmentId: enrolmentId,
          componentId: component.id,
          score: text.isEmpty ? null : double.parse(text),
        );
      }
    }
    await _load();
  }

  static String _trimZero(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final policy = _policy;
    final marked = _register.where((r) => r['score'] != null).length;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.edit_note,
        title: 'Results',
        pill: _register.isEmpty
            ? null
            : '$marked of ${_register.length} marked',
      ),
      child: _loading || policy == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_semesters.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final s in _semesters)
                        SelectablePill(
                          label: (s['name'] ?? '') as String,
                          selected: s['id'] == _semesterId,
                          onTap: () {
                            setState(() => _semesterId = s['id'] as int);
                            _load();
                          },
                        ),
                    ],
                  ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                if (_courses.isNotEmpty)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final c in _courses)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: SelectablePill(
                              label: (c['code'] ?? '') as String,
                              selected: c['id'] == _courseId,
                              onTap: () {
                                setState(() => _courseId = c['id'] as int);
                                _load();
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                Expanded(child: _registerTable(policy)),
              ],
            ),
    );
  }

  Widget _registerTable(CampusPolicy policy) {
    if (_courses.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.menu_book_outlined,
        title: 'No courses yet',
        subtitle: 'Add them on the Programmes screen.',
      );
    }
    if (_register.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.people_outline,
        title: 'Nobody is enrolled on this course this semester',
        subtitle: 'Enrol students first.',
      );
    }

    return SingleChildScrollView(
      child: GlassDataTable(
        columnSpacing: 24,
        columns: [
          'Reg. no',
          'Student',
          'Attempt',
          for (final component in _components) component.name,
          'Mark',
          'Grade',
          '',
        ],
        rows: [
          for (final row in _register)
            [
              Text((row['registration_no'] ?? '') as String),
              Text((row['name'] ?? '') as String),
              Text(
                (row['attempt'] as int) > 1 ? '${row['attempt']}' : '1',
                style: TextStyle(
                  color: (row['attempt'] as int) > 1
                      ? GlassLiquidTheme.accentOrange
                      : GlassLiquidTheme.textSecondary,
                ),
              ),
              for (final component in _components)
                Text(
                  _componentScores[row['enrolment_id']]?[component.id] == null
                      ? '—'
                      : _trimZero(
                          _componentScores[row['enrolment_id']]![component.id]!,
                        ),
                  style: TextStyle(
                    color:
                        _componentScores[row['enrolment_id']]?[component.id] ==
                            null
                        ? GlassLiquidTheme.textTertiary
                        : GlassLiquidTheme.textSecondary,
                  ),
                ),
              // A dash, never a zero. "Not marked yet" and "scored nothing"
              // are different facts and a GPA must not confuse them.
              Text(
                row['score'] == null
                    ? '—'
                    : _trimZero((row['score'] as num).toDouble()),
                style: TextStyle(
                  color: row['score'] == null ? GlassLiquidTheme.textTertiary : GlassLiquidTheme.textPrimary,
                ),
              ),
              Text(
                row['score'] == null
                    ? '—'
                    : policy.gradeFor((row['score'] as num).toDouble()),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              GlassActionButton(
                icon: Icons.edit,
                label: 'Enter',
                onPressed: () => _enterMarks(row),
              ),
            ],
        ],
      ),
    );
  }
}
