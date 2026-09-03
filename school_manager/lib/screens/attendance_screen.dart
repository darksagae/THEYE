import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/school_manager_database.dart';

/// Today's register. One tap per student.
class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  final _db = SchoolDatabase.instance;

  DateTime _date = DateTime.now();
  List<Map<String, Object?>> _rows = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await _db.attendanceOn(_date);
    if (!mounted) return;
    setState(() {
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

  @override
  Widget build(BuildContext context) {
    final present = _rows.where((r) => r['status'] == 'present').length;
    final marked = _rows.where((r) => r['status'] != null).length;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.fact_check,
        title: 'Attendance — ${DateFormat('EEE d MMM').format(_date)}',
        pill: '$present present / $marked marked',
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
              // Never past today — marking a register for the future is
              // always a mistake, not a workflow.
              final next = _date.add(const Duration(days: 1));
              if (next.isAfter(DateTime.now())) return;
              _date = next;
              _load();
            },
          ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _rows.isEmpty
          ? const GlassEmptyState(
              icon: Icons.people_outline,
              title: 'No students to mark',
            )
          : ListView.builder(
              itemCount: _rows.length,
              itemBuilder: (context, i) {
                final r = _rows[i];
                final id = r['id'] as int;
                final status = r['status'] as String?;
                return GlassListCard(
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
    );
  }
}
