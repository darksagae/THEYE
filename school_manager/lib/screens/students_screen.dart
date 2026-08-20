import 'package:flutter/material.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/school_manager_database.dart';

class StudentsScreen extends StatefulWidget {
  const StudentsScreen({super.key});

  @override
  State<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends State<StudentsScreen> {
  final _db = SchoolDatabase.instance;

  List<Map<String, Object?>> _students = const [];

  /// "Class" or "Stream", from the institution setting. Loaded once rather
  /// than looked up per row.
  String _noun = 'Class';
  List<Map<String, Object?>> _classes = const [];
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final school = await _db.institution();
    final students = await _db.students(query: _query);
    final classes = await _db.classes();
    if (!mounted) return;
    setState(() {
      _noun = school.classNoun;
      _students = students;
      _classes = classes;
      _loading = false;
    });
  }

  Future<void> _add() async {
    final admission = TextEditingController();
    final name = TextEditingController();
    final guardian = TextEditingController();
    final phone = TextEditingController();
    int? classId = _classes.isEmpty ? null : _classes.first['id'] as int;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: 'Add student',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassInputField(
                controller: admission,
                labelText: 'Admission number',
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              GlassInputField(controller: name, labelText: 'Full name'),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              GlassInputField(controller: guardian, labelText: 'Guardian'),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              GlassInputField(controller: phone, labelText: 'Guardian phone'),
              if (_classes.isNotEmpty) ...[
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                GlassSegmented<int>(
                  selected: classId ?? _classes.first['id'] as int,
                  options: [
                    for (final c in _classes)
                      (c['id'] as int, (c['name'] ?? '') as String, null),
                  ],
                  onChanged: (v) => setInner(() => classId = v),
                ),
              ],
            ],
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
      ),
    );

    if (ok != true) return;
    try {
      await _db.addStudent(
        admissionNo: admission.text,
        name: name.text,
        classId: classId,
        guardianName: guardian.text,
        guardianPhone: phone.text,
      );
      final d = await _db.db;
      await PosCoreSchema.audit(
        d,
        operator: Session.instance.username,
        action: 'add-student',
        details: name.text.trim(),
      );
      await _load();
    } on ArgumentError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.school,
        title: 'Students',
        pill: _loading ? null : '${_students.length}',
        actions: [
          GlassActionButton(icon: Icons.add, label: 'Add', onPressed: _add),
        ],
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
          : _students.isEmpty
          ? const GlassEmptyState(
              icon: Icons.school_outlined,
              title: 'No students yet',
              subtitle: 'Add the first one to get started.',
            )
          : ListView.builder(
              itemCount: _students.length,
              itemBuilder: (context, i) {
                final s = _students[i];
                return GlassListCard(
                  title: (s['name'] ?? '') as String,
                  subtitle:
                      '${s['admission_no']}  \u00b7  '
                      '${s['class_name'] ?? 'no ${_noun.toLowerCase()}'}'
                      '${(s['guardian_phone'] as String?)?.isNotEmpty == true ? '  ·  ${s['guardian_phone']}' : ''}',
                );
              },
            ),
    );
  }
}
