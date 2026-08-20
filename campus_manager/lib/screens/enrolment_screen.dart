import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/campus_manager_database.dart';
import 'widgets.dart';

/// Registering a student for the semester's courses.
///
/// This screen is the reason Campus is not School with a setting. A school
/// pupil's subjects follow from the class they are in; a university student
/// picks a course list every semester, and the same student may sit the same
/// course twice. The attempt number is worked out by the database rather than
/// entered, so a retake is always the row after the one before it.
class EnrolmentScreen extends StatefulWidget {
  const EnrolmentScreen({super.key});

  @override
  State<EnrolmentScreen> createState() => _EnrolmentScreenState();
}

class _EnrolmentScreenState extends State<EnrolmentScreen> {
  final _db = CampusDatabase.instance;

  List<Map<String, Object?>> _students = const [];
  List<Map<String, Object?>> _semesters = const [];
  List<Map<String, Object?>> _courses = const [];
  List<Map<String, Object?>> _enrolled = const [];

  int? _studentId;
  int? _semesterId;
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final students = await _db.students(query: _query);
    final semesters = await _db.semesters();
    _semesterId ??= (await _db.currentSemester())?['id'] as int?;

    var courses = <Map<String, Object?>>[];
    var enrolled = <Map<String, Object?>>[];
    if (_studentId != null) {
      final student = students.where((s) => s['id'] == _studentId);
      if (student.isNotEmpty) {
        courses = await _db.courses(
          programmeId: student.first['programme_id'] as int?,
        );
      }
      if (_semesterId != null) {
        enrolled = await _db.enrolmentsOf(
          _studentId!,
          semesterId: _semesterId,
        );
      }
    }

    if (!mounted) return;
    setState(() {
      _students = students;
      _semesters = semesters;
      _courses = courses;
      _enrolled = enrolled;
      _loading = false;
    });
  }

  Future<void> _enrol(Map<String, Object?> course) async {
    final studentId = _studentId;
    final semesterId = _semesterId;
    if (studentId == null || semesterId == null) return;
    try {
      await _db.enrol(
        studentId: studentId,
        courseId: course['id'] as int,
        semesterId: semesterId,
      );
      await _load();
    } on ArgumentError catch (e) {
      _say(e.message.toString());
    }
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final enrolledCourseIds = {
      for (final e in _enrolled) e['course_id'] as int,
    };
    final credits = _enrolled.fold<int>(
      0,
      (sum, e) => sum + (e['credit_units'] as int),
    );

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.checklist,
        title: 'Enrolment',
        pill: _studentId == null ? null : '$credits CU this semester',
      ),
      search: GlassSearchBar(
        hintText: 'Search students',
        onChanged: (q) {
          _query = q;
          _load();
        },
      ),
      child: _loading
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
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 2, child: _studentList()),
                      const SizedBox(width: GlassLiquidTheme.spacingMedium),
                      Expanded(flex: 3, child: _courseList(enrolledCourseIds)),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _studentList() {
    if (_students.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.school_outlined,
        title: 'No students',
      );
    }
    return ListView.builder(
      itemCount: _students.length,
      itemBuilder: (context, i) {
        final s = _students[i];
        return GlassListCard(
          title: (s['name'] ?? '') as String,
          subtitle:
              '${s['registration_no']}  ·  '
              '${s['programme_code'] ?? 'no programme'}  ·  '
              'Year ${s['year_of_study']}',
          onTap: () {
            setState(() => _studentId = s['id'] as int);
            _load();
          },
        );
      },
    );
  }

  Widget _courseList(Set<int> enrolledCourseIds) {
    if (_studentId == null) {
      return const GlassEmptyState(
        icon: Icons.touch_app_outlined,
        title: 'Pick a student',
        subtitle: 'Their programme decides which courses are on offer.',
      );
    }
    if (_semesterId == null) {
      return const GlassEmptyState(
        icon: Icons.event_busy,
        title: 'No semester yet',
        subtitle: 'Add one on the Programmes screen.',
      );
    }
    if (_courses.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.menu_book_outlined,
        title: 'No courses on this programme',
      );
    }

    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Courses on offer', style: GlassLiquidTheme.heading3),
          const SizedBox(height: GlassLiquidTheme.spacingSmall),
          Expanded(
            child: ListView.builder(
              itemCount: _courses.length,
              itemBuilder: (context, i) {
                final c = _courses[i];
                final already = enrolledCourseIds.contains(c['id'] as int);
                // Already-enrolled courses stay listed rather than vanishing,
                // so the register reads as the whole programme with ticks on
                // it — which is how a course-registration form works on paper.
                return ListTile(
                  dense: true,
                  enabled: !already,
                  leading: Icon(
                    already
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    size: 18,
                    color: already
                        ? GlassLiquidTheme.success
                        : GlassLiquidTheme.textTertiary,
                  ),
                  title: Text(
                    '${c['code']}  ${c['name']}',
                    style: TextStyle(
                      fontSize: 13,
                      color: already
                          ? GlassLiquidTheme.textTertiary
                          : GlassLiquidTheme.textPrimary,
                    ),
                  ),
                  trailing: Text(
                    '${c['credit_units']} CU',
                    style: const TextStyle(
                      fontSize: 12,
                      color: GlassLiquidTheme.textTertiary,
                    ),
                  ),
                  onTap: () => _enrol(c),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
