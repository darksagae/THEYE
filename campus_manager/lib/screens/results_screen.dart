import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/campus_manager_database.dart';
import 'widgets.dart';

/// Marks entry, one course register at a time.
///
/// A course and a semester rather than a class and a term, because that is the
/// list a lecturer actually holds: everybody sitting CSC1101 this semester,
/// whichever programme or year they are on. The attempt number is shown beside
/// a retake so nobody enters last year's mark against this year's row.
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

    if (!mounted) return;
    setState(() {
      _policy = policy;
      _semesters = semesters;
      _courses = courses;
      _register = register;
      _loading = false;
    });
  }

  Future<void> _enterScore(Map<String, Object?> row) async {
    final existing = (row['score'] as num?)?.toDouble();
    final controller = TextEditingController(
      text: existing == null ? '' : _trimZero(existing),
    );
    String? error;

    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: (row['name'] ?? '') as String,
          icon: Icons.edit_note,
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

    // Cleared means "not marked yet", which is a different fact from zero and
    // is skipped by the GPA rather than counted as a fail.
    await _db.recordScore(
      row['enrolment_id'] as int,
      result == 'clear' ? null : double.parse(typed),
    );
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
        columns: const ['Reg. no', 'Student', 'Attempt', 'Score', 'Grade', ''],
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
                      : Colors.white70,
                ),
              ),
              // A dash, never a zero. "Not marked yet" and "scored nothing"
              // are different facts and a GPA must not confuse them.
              Text(
                row['score'] == null
                    ? '—'
                    : _trimZero((row['score'] as num).toDouble()),
                style: TextStyle(
                  color: row['score'] == null ? Colors.white38 : Colors.white,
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
                onPressed: () => _enterScore(row),
              ),
            ],
        ],
      ),
    );
  }
}
