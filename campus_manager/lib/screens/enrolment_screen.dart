import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/campus_manager_database.dart';
import 'widgets.dart';
import 'package:theye_ui/theme.dart';

/// Registering a student for the semester's courses.
///
/// This screen is the reason Campus is not School with a setting. A school
/// pupil's subjects follow from the class they are in; a university student
/// picks a course list every semester, and the same student may sit the same
/// course twice. The attempt number is worked out by the database rather than
/// entered, so a retake is always the row after the one before it.
///
/// It also shows the two things a registrar is really deciding on: **the
/// credit load** against the normal range and the ceiling, and **where the
/// student stands** — normal progress, carrying retakes, on probation, or
/// discontinued, with the reason spelled out. Both are refusals the database
/// enforces, so the screen shows them before the click rather than only
/// explaining them after.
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

  CampusPolicy? _policy;
  Progression? _progression;
  RetakeStanding? _standing;
  int _load_ = 0;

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

    final policy = await _db.policy();
    var courses = <Map<String, Object?>>[];
    var enrolled = <Map<String, Object?>>[];
    Progression? progression;
    RetakeStanding? standing;
    var load = 0;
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
        progression = await _db.progressionFor(
          studentId: _studentId!,
          semesterId: _semesterId!,
        );
        load = await _db.loadFor(_studentId!, _semesterId!);
      }
      standing = await _db.retakeStandingFor(_studentId!);
    }

    if (!mounted) return;
    setState(() {
      _policy = policy;
      _students = students;
      _semesters = semesters;
      _courses = courses;
      _enrolled = enrolled;
      _progression = progression;
      _standing = standing;
      _load_ = load;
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
    final policy = _policy;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.checklist,
        title: 'Enrolment',
        pill: _studentId == null || policy == null
            ? null
            : '$_load_ CU  ·  normal ${policy.normalLoadMin}-'
                  '${policy.normalLoadMax}, ceiling ${policy.maxLoad}',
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
                if (_progression != null) ...[
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                  _standingBanner(_progression!, _standing!),
                ],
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

  /// Where the student stands, and why.
  ///
  /// The reason matters more than the status. "Probationary progress" on its
  /// own sends a registrar to look up a CGPA by hand; "CGPA 1.85 is below
  /// 2.0" does not.
  Widget _standingBanner(Progression progression, RetakeStanding standing) {
    final colour = switch (progression.status) {
      CampusDatabase.statusNormal => GlassLiquidTheme.success,
      CampusDatabase.statusRetake => GlassLiquidTheme.accentBlue,
      CampusDatabase.statusProbation => GlassLiquidTheme.accentOrange,
      _ => GlassLiquidTheme.accentRed,
    };

    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                progression.isDiscontinued
                    ? Icons.block
                    : progression.isNormal
                    ? Icons.check_circle_outline
                    : Icons.error_outline,
                color: colour,
                size: 20,
              ),
              const SizedBox(width: GlassLiquidTheme.spacingSmall),
              Text(
                progression.label,
                style: GlassLiquidTheme.bodyMedium.copyWith(
                  color: GlassLiquidTheme.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: GlassLiquidTheme.spacingMedium),
              Text(
                'CGPA ${progression.cgpa.toStringAsFixed(2)}',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            progression.reason,
            style: GlassLiquidTheme.caption.copyWith(color: colour),
          ),
          if (standing.warnings.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Warning: ${standing.warnings.join(', ')} failed twice. A third '
              'failure discontinues.',
              style: GlassLiquidTheme.caption.copyWith(
                color: GlassLiquidTheme.accentOrange,
                height: 1.4,
              ),
            ),
          ],
          if (standing.outstanding.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Carrying: ${standing.outstanding.join(', ')}',
              style: GlassLiquidTheme.caption.copyWith(
                color: GlassLiquidTheme.textTertiary,
                height: 1.4,
              ),
            ),
          ],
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
              'Year ${s['year_of_study']}  ·  ${s['study_mode']}',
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
                  subtitle: c['category'] == 'core'
                      ? null
                      : Text(
                          // An audited course is worth saying out loud: it
                          // earns no credit unit and counts toward neither
                          // the load nor the GPA.
                          (c['category'] ?? '') as String,
                          style: TextStyle(
                            fontSize: 11,
                            color: GlassLiquidTheme.textTertiary,
                          ),
                        ),
                  trailing: Text(
                    c['category'] == 'audited'
                        ? 'audited'
                        : '${c['credit_units']} CU',
                    style: TextStyle(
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
