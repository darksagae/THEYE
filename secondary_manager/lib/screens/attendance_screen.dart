import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/secondary_manager_database.dart';
import 'widgets.dart';

/// Today's register, one class at a time.
///
/// Filtered by class rather than showing the whole school, because a register
/// is taken by the teacher standing in front of one room. A secondary school
/// with S1 to S6 is six year groups and a dozen streams; an ungrouped list of
/// every name in the school is not a register, it is a directory.
class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  final _db = SecondaryDatabase.instance;

  DateTime _date = DateTime.now();
  List<Map<String, Object?>> _classes = const [];
  List<Map<String, Object?>> _rows = const [];
  int? _classId;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final classes = await _db.classes();
    _classId ??= classes.isEmpty ? null : classes.first['id'] as int;
    final rows = await _db.attendanceOn(_date, classId: _classId);
    if (!mounted) return;
    setState(() {
      _classes = classes;
      _rows = rows;
      _loading = false;
    });
  }

  Future<void> _mark(int studentId, String status) async {
    await _db.markAttendance(
      studentId: studentId,
      date: _date,
      status: status,
      operator: Session.instance.username,
    );
    await _load();
  }

  /// Marks everyone who has not been touched yet as present.
  ///
  /// The common case by a wide margin is a full class with two absentees, so
  /// this fills the register and leaves the teacher to correct two rows —
  /// rather than making them tap thirty-eight times. It deliberately does not
  /// overwrite a mark already made.
  Future<void> _markRestPresent() async {
    final untouched = _rows.where((r) => r['status'] == null).toList();
    for (final row in untouched) {
      await _db.markAttendance(
        studentId: row['id'] as int,
        date: _date,
        status: 'present',
        operator: Session.instance.username,
      );
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final present = _rows.where((r) => r['status'] == 'present').length;
    final absent = _rows.where((r) => r['status'] == 'absent').length;
    final late = _rows.where((r) => r['status'] == 'late').length;
    final unmarked = _rows.where((r) => r['status'] == null).length;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.fact_check,
        title: 'Attendance - ${DateFormat('EEE d MMM').format(_date)}',
        pill: _loading
            ? null
            : '$present present, $absent absent, $late late'
                  '${unmarked == 0 ? '' : ', $unmarked not marked'}',
        actions: [
          GlassActionButton(
            icon: Icons.chevron_left,
            label: 'Previous day',
            onPressed: () {
              _date = _date.subtract(const Duration(days: 1));
              _load();
            },
          ),
          GlassActionButton(
            icon: Icons.chevron_right,
            label: 'Next day',
            onPressed: () {
              // Never past today. Marking a register for a day that has not
              // happened is always a mistake, never a workflow.
              final next = _date.add(const Duration(days: 1));
              if (next.isAfter(DateTime.now())) return;
              _date = next;
              _load();
            },
          ),
          GlassActionButton(
            icon: Icons.done_all,
            label: 'Mark rest present',
            onPressed: () {
              if (unmarked == 0) return;
              _markRestPresent();
            },
          ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final c in _classes)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: SelectablePill(
                            label: (c['name'] ?? '') as String,
                            selected: c['id'] == _classId,
                            accent: c['level'] == SecondaryDatabase.levelA
                                ? GlassLiquidTheme.accentPurple
                                : null,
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
                Expanded(
                  child: _rows.isEmpty
                      ? const GlassEmptyState(
                          icon: Icons.people_outline,
                          title: 'Nobody to mark',
                          subtitle: 'This class has no students admitted yet.',
                        )
                      : ListView.builder(
                          itemCount: _rows.length,
                          itemBuilder: (context, i) {
                            final r = _rows[i];
                            final id = r['id'] as int;
                            final status = r['status'] as String?;
                            final photo = (r['photo_path'] ?? '') as String;
                            return GlassListCard(
                              leading: PersonPhoto(
                                name: (r['name'] ?? '') as String,
                                photoPath: photo.isEmpty ? null : photo,
                                size: 50,
                              ),
                              title: (r['name'] ?? '') as String,
                              subtitle: (r['admission_no'] ?? '') as String,
                              trailing: GlassSegmented<String>(
                                selected: status ?? '',
                                options: const [
                                  ('present', 'P', null),
                                  ('absent', 'A', null),
                                  ('late', 'L', null),
                                ],
                                onChanged: (v) => _mark(id, v),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}
