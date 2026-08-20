import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/secondary_manager_database.dart';
import '../services/photo_store.dart';
import 'widgets.dart';

/// The student register, with optional photographs.
class StudentsScreen extends StatefulWidget {
  const StudentsScreen({super.key});

  @override
  State<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends State<StudentsScreen> {
  final _db = SecondaryDatabase.instance;

  List<Map<String, Object?>> _students = const [];
  List<Map<String, Object?>> _classes = const [];
  List<Map<String, Object?>> _combinations = const [];
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final students = await _db.students(query: _query);
    final classes = await _db.classes();
    final combinations = await _db.combinations();
    if (!mounted) return;
    setState(() {
      _students = students;
      _classes = classes;
      _combinations = combinations;
      _loading = false;
    });
  }

  Future<void> _add() async {
    if (_classes.isEmpty) {
      _say('Add a class first — on the Curriculum screen.');
      return;
    }
    final admission = TextEditingController();
    final name = TextEditingController();
    final guardian = TextEditingController();
    final phone = TextEditingController();
    var classId = _classes.first['id'] as int;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: 'Admit a student',
          icon: Icons.person_add_alt,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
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
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              Text(
                'Class',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in _classes)
                    SelectablePill(
                      label: (c['name'] ?? '') as String,
                      selected: c['id'] == classId,
                      accent: c['level'] == SecondaryDatabase.levelA
                          ? GlassLiquidTheme.accentPurple
                          : null,
                      onTap: () => setInner(() => classId = c['id'] as int),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            GlassDialogButton(
              label: 'Cancel',
              onPressed: () => Navigator.of(context).pop(false),
            ),
            GlassDialogButton(
              label: 'Admit',
              primary: true,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
    );

    final values = (
      admission: admission.text,
      name: name.text,
      guardian: guardian.text,
      phone: phone.text,
    );
    for (final c in [admission, name, guardian, phone]) {
      c.dispose();
    }
    if (ok != true) return;

    try {
      final id = await _db.addStudent(
        admissionNo: values.admission,
        name: values.name,
        classId: classId,
        guardianName: values.guardian,
        guardianPhone: values.phone,
      );
      // The class decides the compulsory subjects. Doing it here rather than
      // leaving it to a second screen is what stops a Result 2 for a missing
      // compulsory nobody knew they had to add.
      final level =
          (_classes.firstWhere((c) => c['id'] == classId)['level'] ?? 'o')
              as String;
      for (final subject in await _db.subjects(level: level)) {
        if (subject['compulsory'] == 1) {
          await _db.takeSubject(studentId: id, subjectId: subject['id'] as int);
        }
      }
      await _load();
    } on ArgumentError catch (e) {
      _say(e.message.toString());
    }
  }

  /// Photographs are optional. Nothing in this product requires one, and a
  /// student without one shows their initials.
  Future<void> _setPhoto(Map<String, Object?> student) async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.image);
    final path = picked?.files.single.path;
    if (path == null) return;
    final stored = await PhotoStore.import(
      sourcePath: path,
      basename: 'student_${student['id']}',
    );
    if (stored == null) {
      _say('Could not read that file.');
      return;
    }
    await _db.setStudentPhoto(student['id'] as int, stored);
    await _load();
  }

  Future<void> _clearPhoto(Map<String, Object?> student) async {
    await _db.setStudentPhoto(student['id'] as int, null);
    await _load();
  }

  Future<void> _editSubjects(Map<String, Object?> student) async {
    final level = (student['level'] ?? SecondaryDatabase.levelO) as String;
    final all = await _db.subjects(level: level);
    final taken = await _db.subjectsOf(student['id'] as int);
    if (!mounted) return;

    final roles = {
      for (final s in taken) s['id'] as int: s['role'] as String,
    };
    final isA = level == SecondaryDatabase.levelA;

    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: '${student['name']} — subjects',
          icon: Icons.checklist,
          width: 560,
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isA && _combinations.isNotEmpty) ...[
                  Text(
                    'Take a whole combination',
                    style: GlassLiquidTheme.caption.copyWith(
                      color: GlassLiquidTheme.textTertiary,
                    ),
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingSmall),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final combination in _combinations)
                        SelectablePill(
                          label: (combination['code'] ?? '') as String,
                          selected: false,
                          accent: GlassLiquidTheme.accentPurple,
                          onTap: () async {
                            await _db.takeCombination(
                              studentId: student['id'] as int,
                              combinationId: combination['id'] as int,
                            );
                            if (context.mounted) Navigator.of(context).pop();
                            await _load();
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                ],
                Text(
                  isA
                      ? 'Or set each subject’s role. Principal and subsidiary '
                            'are roles a subject plays for this student, not '
                            'kinds of subject.'
                      : 'Compulsory subjects are added on admission. Electives '
                            'are up to two at S3–S4.',
                  style: GlassLiquidTheme.caption.copyWith(
                    height: 1.4,
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        for (final subject in all)
                          _SubjectRow(
                            name: (subject['name'] ?? '') as String,
                            compulsory: subject['compulsory'] == 1,
                            role: roles[subject['id'] as int],
                            showRoles: isA,
                            onRole: (role) async {
                              await _db.takeSubject(
                                studentId: student['id'] as int,
                                subjectId: subject['id'] as int,
                                role: role,
                              );
                              setInner(
                                () => roles[subject['id'] as int] = role,
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            GlassDialogButton(
              label: 'Done',
              primary: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
    await _load();
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final withPhotos = _students.where((s) => s['photo_path'] != null).length;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.badge,
        title: 'Students',
        pill: _loading
            ? null
            : withPhotos == 0
            ? '${_students.length}'
            : '${_students.length}  ·  $withPhotos with photos',
        actions: [
          GlassActionButton(icon: Icons.add, label: 'Admit', onPressed: _add),
        ],
      ),
      search: GlassSearchBar(
        hintText: 'Search by name or admission number',
        onChanged: (q) {
          _query = q;
          _load();
        },
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _students.isEmpty
          ? const GlassEmptyState(
              icon: Icons.badge_outlined,
              title: 'Nobody admitted yet',
            )
          : ListView.builder(
              itemCount: _students.length,
              itemBuilder: (context, i) {
                final s = _students[i];
                final hasPhoto = s['photo_path'] != null;
                return Padding(
                  padding: const EdgeInsets.only(
                    bottom: GlassLiquidTheme.spacingSmall,
                  ),
                  child: GlassPanel(
                    child: Row(
                      children: [
                        PersonPhoto(
                          name: (s['name'] ?? '') as String,
                          photoPath: s['photo_path'] as String?,
                          size: 46,
                        ),
                        const SizedBox(width: GlassLiquidTheme.spacingMedium),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (s['name'] ?? '') as String,
                                style: GlassLiquidTheme.bodyLarge.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${s['admission_no']}  ·  '
                                '${s['class_name'] ?? 'no class'}'
                                '${s['guardian_phone'] == '' ? '' : '  ·  ${s['guardian_phone']}'}',
                                style: GlassLiquidTheme.caption.copyWith(
                                  color: GlassLiquidTheme.textTertiary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (s['level'] != null)
                          GlassChip(
                            label: s['level'] == SecondaryDatabase.levelA
                                ? 'A-level'
                                : 'O-level',
                            color: s['level'] == SecondaryDatabase.levelA
                                ? GlassLiquidTheme.accentPurple
                                : GlassLiquidTheme.accentBlue,
                          ),
                        const SizedBox(width: GlassLiquidTheme.spacingSmall),
                        GlassActionButton(
                          icon: Icons.checklist,
                          label: 'Subjects',
                          onPressed: () => _editSubjects(s),
                        ),
                        const SizedBox(width: GlassLiquidTheme.spacingSmall),
                        GlassActionButton(
                          icon: hasPhoto
                              ? Icons.person_remove_outlined
                              : Icons.add_a_photo_outlined,
                          label: hasPhoto ? 'Remove photo' : 'Photo',
                          onPressed: () =>
                              hasPhoto ? _clearPhoto(s) : _setPhoto(s),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class _SubjectRow extends StatelessWidget {
  const _SubjectRow({
    required this.name,
    required this.compulsory,
    required this.role,
    required this.showRoles,
    required this.onRole,
  });

  final String name;
  final bool compulsory;
  final String? role;
  final bool showRoles;
  final Future<void> Function(String role) onRole;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              compulsory ? '$name  (compulsory)' : name,
              style: GlassLiquidTheme.bodyMedium.copyWith(
                color: role == null ? GlassLiquidTheme.textTertiary : Colors.white,
              ),
            ),
          ),
          for (final option in showRoles
              ? const [
                  SecondaryDatabase.rolePrincipal,
                  SecondaryDatabase.roleSubsidiary,
                ]
              : const [SecondaryDatabase.roleCore, SecondaryDatabase.roleElective])
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: SelectablePill(
                label: option,
                selected: role == option,
                accent: option == SecondaryDatabase.roleSubsidiary
                    ? GlassLiquidTheme.accentOrange
                    : null,
                onTap: () => onRole(option),
              ),
            ),
        ],
      ),
    );
  }
}
