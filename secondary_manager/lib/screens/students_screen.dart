import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/secondary_manager_database.dart';
import '../services/result_slip_pdf.dart';
import 'widgets.dart';
import 'package:theye_ui/theme.dart';
import 'package:theye_pos/theye_pos.dart';

/// The student register: filter to a class, pick a learner, see their file.
///
/// A register of six hundred is not a list anybody scrolls, so the class
/// filter comes first and the search box is for the times somebody knows the
/// name. Selecting a student opens their whole record beside the list rather
/// than in a dialog — a dialog is a thing you close, and this is the screen a
/// class teacher works out of with a parent standing at the desk.
class StudentsScreen extends StatefulWidget {
  const StudentsScreen({super.key});

  @override
  State<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends State<StudentsScreen> {
  final _db = SecondaryDatabase.instance;
  final _money = NumberFormat('#,##0');

  List<Map<String, Object?>> _students = const [];
  List<Map<String, Object?>> _classes = const [];
  List<Map<String, Object?>> _terms = const [];
  List<Map<String, Object?>> _combinations = const [];
  StudentProfile? _profile;

  /// Null means every class. The register opens on all of them; a school with
  /// one class would find "pick a class first" absurd.
  int? _classFilter;
  int? _termId;
  int? _selectedId;
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final classes = await _db.classes();
    final terms = await _db.terms();
    _termId ??= (await _db.currentTerm())?['id'] as int?;

    final students = await _db.students(
      query: _query,
      classId: _classFilter,
    );

    // A student who has just been filtered out of the list must not stay open
    // in the panel beside it.
    if (_selectedId != null && !students.any((s) => s['id'] == _selectedId)) {
      _selectedId = null;
    }
    final profile = _selectedId == null
        ? null
        : await _db.studentProfile(_selectedId!, termId: _termId);

    if (!mounted) return;
    setState(() {
      _students = students;
      _classes = classes;
      _terms = terms;
      _profile = profile;
      _loading = false;
    });
  }

  Future<void> _loadCombinations() async {
    if (_combinations.isNotEmpty) return;
    final combinations = await _db.combinations();
    if (!mounted) return;
    setState(() => _combinations = combinations);
  }

  // ------------------------------------------------------------- admit, edit

  Future<void> _admit() async {
    if (_classes.isEmpty) {
      _say('Add a class first — on the Curriculum screen.');
      return;
    }
    final values = await _particulars(
      title: 'Admit a student',
      icon: Icons.person_add_alt,
      confirm: 'Admit',
      initialClassId: _classFilter ?? _classes.first['id'] as int,
    );
    if (values == null) return;

    try {
      final id = await _db.addStudent(
        admissionNo: values.admissionNo,
        name: values.name,
        classId: values.classId,
        lin: values.lin,
        dateOfBirth: values.dateOfBirth,
        gender: values.gender,
        country: values.country,
        guardianName: values.guardianName,
        guardianPhone: values.guardianPhone,
      );
      // The class decides the compulsory subjects. Doing it here rather than
      // leaving it to a second screen is what stops a Result 2 for a missing
      // compulsory nobody knew they had to add.
      final level =
          (_classes.firstWhere((c) => c['id'] == values.classId)['level'] ?? 'o')
              as String;
      for (final subject in await _db.subjects(level: level)) {
        if (subject['compulsory'] == 1) {
          await _db.takeSubject(studentId: id, subjectId: subject['id'] as int);
        }
      }
      _selectedId = id;
      await _load();
    } on ArgumentError catch (e) {
      _say(e.message.toString());
    }
  }

  Future<void> _editProfile() async {
    final profile = _profile;
    if (profile == null) return;

    final values = await _particulars(
      title: 'Edit ${profile.name}',
      icon: Icons.edit_outlined,
      confirm: 'Save',
      initialClassId: profile.classId ?? _classes.first['id'] as int,
      initial: profile,
    );
    if (values == null) return;

    try {
      await _db.updateStudent(
        profile.id,
        admissionNo: values.admissionNo,
        name: values.name,
        classId: values.classId,
        lin: values.lin,
        dateOfBirth: values.dateOfBirth,
        gender: values.gender,
        country: values.country,
        guardianName: values.guardianName,
        guardianPhone: values.guardianPhone,
      );
      await _load();
    } on ArgumentError catch (e) {
      _say(e.message.toString());
    }
  }

  /// The admission form, used for both admitting and editing.
  ///
  /// One form rather than two, because a school that can enter a nationality
  /// on admission and not correct it afterwards has a register that goes wrong
  /// permanently the first time somebody mistypes.
  Future<_Particulars?> _particulars({
    required String title,
    required IconData icon,
    required String confirm,
    required int initialClassId,
    StudentProfile? initial,
  }) async {
    final admission = TextEditingController(text: initial?.admissionNo ?? '');
    final name = TextEditingController(text: initial?.name ?? '');
    final lin = TextEditingController(text: initial?.lin ?? '');
    final birth = TextEditingController(text: initial?.dateOfBirth ?? '');
    final country = TextEditingController(text: initial?.country ?? '');
    final guardian = TextEditingController(text: initial?.guardianName ?? '');
    final phone = TextEditingController(text: initial?.guardianPhone ?? '');

    var classId = initial?.classId ?? initialClassId;
    var gender = initial?.gender ?? '';

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: title,
          icon: icon,
          width: 620,
          content: SizedBox(
            width: 580,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _pair(
                    GlassInputField(
                      controller: admission,
                      labelText: 'Admission number',
                    ),
                    GlassInputField(
                      controller: lin,
                      labelText: 'Learner ID number (LIN)',
                    ),
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingSmall),
                  GlassInputField(controller: name, labelText: 'Full name'),
                  const SizedBox(height: GlassLiquidTheme.spacingSmall),
                  _pair(
                    GlassInputField(
                      controller: birth,
                      labelText: 'Date of birth (YYYY-MM-DD)',
                    ),
                    GlassInputField(
                      controller: country,
                      labelText: 'Country',
                    ),
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingSmall),
                  _pair(
                    GlassInputField(
                      controller: guardian,
                      labelText: 'Guardian name',
                    ),
                    GlassInputField(
                      controller: phone,
                      labelText: 'Guardian phone',
                    ),
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                  _label('Gender'),
                  const SizedBox(height: GlassLiquidTheme.spacingSmall),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final option in SecondaryDatabase.genders)
                        SelectablePill(
                          label: option,
                          selected: gender == option,
                          // Tapping the chosen one again clears it. Nothing
                          // here is required, and a field with no way back to
                          // blank is a field that records a guess.
                          onTap: () => setInner(
                            () => gender = gender == option ? '' : option,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                  _label('Class'),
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
            ),
          ),
          actions: [
            GlassDialogButton(
              label: 'Cancel',
              onPressed: () => Navigator.of(context).pop(false),
            ),
            GlassDialogButton(
              label: confirm,
              primary: true,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
    );

    final values = _Particulars(
      admissionNo: admission.text,
      name: name.text,
      classId: classId,
      lin: lin.text,
      dateOfBirth: birth.text,
      gender: gender,
      country: country.text,
      guardianName: guardian.text,
      guardianPhone: phone.text,
    );
    for (final c in [admission, name, lin, birth, country, guardian, phone]) {
      c.dispose();
    }
    return ok == true ? values : null;
  }

  // ------------------------------------------------------------ report card

  Future<void> _reportCard() async {
    final profile = _profile;
    final termId = _termId;
    if (profile == null) return;
    if (termId == null) {
      _say('Add a term first — on the Curriculum screen.');
      return;
    }

    final slip = await _db.resultSlipFor(
      studentId: profile.id,
      termId: termId,
    );
    if (slip == null) {
      // A partial term is not a result, and printing one would be inventing a
      // document.
      _say('No marks recorded for ${profile.name} this term.');
      return;
    }
    final path = await ResultSlipPdf.save(slip);
    _say('Saved to $path');
  }

  // ------------------------------------------------------- photos, subjects

  Future<void> _setPhoto(StudentProfile student) async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.image);
    final path = picked?.files.single.path;
    if (path == null) return;
    final stored = await PhotoStore.import(
      sourcePath: path,
      basename: 'student_${student.id}',
    );
    if (stored == null) {
      _say('Could not read that file.');
      return;
    }
    await _db.setStudentPhoto(student.id, stored);
    await _load();
  }

  Future<void> _clearPhoto(StudentProfile student) async {
    await _db.setStudentPhoto(student.id, null);
    await _load();
  }

  Future<void> _editSubjects(StudentProfile student) async {
    await _loadCombinations();
    final all = await _db.subjects(level: student.level);
    final taken = await _db.subjectsOf(student.id);
    if (!mounted) return;

    final roles = {for (final s in taken) s['id'] as int: s['role'] as String};
    final isA = student.isALevel;

    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: '${student.name} — subjects',
          icon: Icons.checklist,
          width: 560,
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isA && _combinations.isNotEmpty) ...[
                  _label('Take a whole combination'),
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
                              studentId: student.id,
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
                                studentId: student.id,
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

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.badge,
        title: 'Students',
        pill: _loading ? null : '${_students.length}',
        actions: [
          GlassActionButton(icon: Icons.add, label: 'Admit', onPressed: _admit),
        ],
      ),
      search: GlassSearchBar(
        hintText: 'Search by name, admission number or learner ID',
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
                FilterBar(
                  children: [
                    GlassSelect<int>(
                      label: 'Class',
                      value: _classFilter ?? -1,
                      options: [
                        (-1, 'All classes'),
                        for (final c in _classes)
                          (c['id'] as int, (c['name'] ?? '') as String),
                      ],
                      onChanged: (id) {
                        setState(() => _classFilter = id == -1 ? null : id);
                        _load();
                      },
                    ),
                    if (_terms.isNotEmpty)
                      GlassSelect<int>(
                        label: 'Term (fees and report card)',
                        value: _termId ?? -1,
                        width: 246,
                        options: [
                          for (final t in _terms)
                            (t['id'] as int, (t['name'] ?? '') as String),
                        ],
                        onChanged: (id) {
                          setState(() => _termId = id);
                          _load();
                        },
                      ),
                  ],
                ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                Expanded(
                  child: _students.isEmpty
                      ? const GlassEmptyState(
                          icon: Icons.badge_outlined,
                          title: 'Nobody here',
                          subtitle: 'Try another class, or admit a student.',
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 2, child: _list()),
                            const SizedBox(
                              width: GlassLiquidTheme.spacingMedium,
                            ),
                            Expanded(flex: 3, child: _panel()),
                          ],
                        ),
                ),
              ],
            ),
    );
  }

  Widget _list() {
    return ListView.builder(
      itemCount: _students.length,
      itemBuilder: (context, i) {
        final s = _students[i];
        final id = s['id'] as int;
        return GlassListCard(
          title: (s['name'] ?? '') as String,
          subtitle:
              '${s['admission_no']}  ·  ${s['class_name'] ?? 'no class'}',
          leading: PersonPhoto(
            name: (s['name'] ?? '') as String,
            photoPath: s['photo_path'] as String?,
            size: 36,
          ),
          trailing: id == _selectedId
              ? Icon(
                  Icons.chevron_right,
                  size: 18,
                  color: GlassLiquidTheme.textSecondary,
                )
              : null,
          onTap: () {
            setState(() => _selectedId = id);
            _load();
          },
        );
      },
    );
  }

  Widget _panel() {
    final profile = _profile;
    if (profile == null) {
      return const GlassEmptyState(
        icon: Icons.touch_app_outlined,
        title: 'Pick a student',
        subtitle: 'Their record opens here.',
      );
    }
    final hasPhoto = profile.photoPath != null;

    return ListView(
      children: [
        GlassPanel(
          child: Row(
            children: [
              PersonPhoto(
                name: profile.name,
                photoPath: profile.photoPath,
                size: 58,
              ),
              const SizedBox(width: GlassLiquidTheme.spacingMedium),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(profile.name, style: GlassLiquidTheme.heading3),
                    const SizedBox(height: 4),
                    Text(
                      profile.className.isEmpty
                          ? 'No class'
                          : profile.className,
                      style: GlassLiquidTheme.caption.copyWith(
                        color: GlassLiquidTheme.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              GlassChip(
                label: profile.isALevel ? 'A-level' : 'O-level',
                color: profile.isALevel
                    ? GlassLiquidTheme.accentPurple
                    : GlassLiquidTheme.accentBlue,
              ),
            ],
          ),
        ),
        const SizedBox(height: GlassLiquidTheme.spacingMedium),
        GlassPanel(
          child: Column(
            children: [
              _field('Admission number', profile.admissionNo),
              _field('Learner ID number', profile.lin),
              _field(
                'Date of birth',
                profile.dateOfBirth.isEmpty
                    ? ''
                    : profile.age == null
                    ? profile.dateOfBirth
                    : '${profile.dateOfBirth}   (${profile.age})',
              ),
              _field('Gender', profile.gender),
              _field('Country', profile.country),
              _field('Guardian', profile.guardianName),
              _field('Guardian phone', profile.guardianPhone),
              _field('Subjects taken', '${profile.subjectsTaken}'),
            ],
          ),
        ),
        const SizedBox(height: GlassLiquidTheme.spacingMedium),
        _fees(profile),
        const SizedBox(height: GlassLiquidTheme.spacingMedium),
        Wrap(
          spacing: GlassLiquidTheme.spacingSmall,
          runSpacing: GlassLiquidTheme.spacingSmall,
          children: [
            GlassActionButton(
              icon: Icons.picture_as_pdf,
              label: 'View report card',
              onPressed: _reportCard,
            ),
            GlassActionButton(
              icon: Icons.edit_outlined,
              label: 'Edit profile',
              onPressed: _editProfile,
            ),
            GlassActionButton(
              icon: Icons.checklist,
              label: 'Subjects',
              onPressed: () => _editSubjects(profile),
            ),
            GlassActionButton(
              icon: hasPhoto
                  ? Icons.person_remove_outlined
                  : Icons.add_a_photo_outlined,
              label: hasPhoto ? 'Remove photo' : 'Add photo',
              onPressed: () =>
                  hasPhoto ? _clearPhoto(profile) : _setPhoto(profile),
            ),
          ],
        ),
      ],
    );
  }

  Widget _fees(StudentProfile profile) {
    final colour = switch (profile.feeStatus) {
      'Paid' => GlassLiquidTheme.accentGreen,
      'Overpaid' => GlassLiquidTheme.accentBlue,
      'Nothing billed' => GlassLiquidTheme.textTertiary,
      _ => GlassLiquidTheme.accentOrange,
    };
    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Fees${_termName.isEmpty ? '' : ' · $_termName'}',
                  style: GlassLiquidTheme.bodyLarge.copyWith(
                    color: GlassLiquidTheme.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              GlassChip(label: profile.feeStatus, color: colour),
            ],
          ),
          const SizedBox(height: GlassLiquidTheme.spacingSmall),
          _field('Billed', _money.format(profile.feesBilled)),
          _field('Paid', _money.format(profile.feesPaid)),
          _field(
            'Balance',
            _money.format(profile.feesBalance),
            warn: profile.owes,
          ),
        ],
      ),
    );
  }

  String get _termName {
    final match = _terms.where((t) => t['id'] == _termId);
    return match.isEmpty ? '' : (match.first['name'] ?? '') as String;
  }

  /// A field with nothing in it shows a dash, not a blank.
  ///
  /// "Not recorded" and "recorded as empty" look the same on screen otherwise,
  /// and a row of invisible values reads as a rendering fault.
  Widget _field(String label, String value, {bool warn = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 150,
            child: Text(
              label,
              style: GlassLiquidTheme.caption.copyWith(
                color: GlassLiquidTheme.textTertiary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value.trim().isEmpty ? '—' : value,
              style: GlassLiquidTheme.bodyMedium.copyWith(
                color: value.trim().isEmpty
                    ? GlassLiquidTheme.textTertiary
                    : warn
                    ? GlassLiquidTheme.accentOrange
                    : GlassLiquidTheme.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _label(String text) => Text(
    text,
    style: GlassLiquidTheme.caption.copyWith(
      color: GlassLiquidTheme.textTertiary,
    ),
  );

  static Widget _pair(Widget left, Widget right) => Row(
    children: [
      Expanded(child: left),
      const SizedBox(width: GlassLiquidTheme.spacingSmall),
      Expanded(child: right),
    ],
  );
}

class _Particulars {
  const _Particulars({
    required this.admissionNo,
    required this.name,
    required this.classId,
    required this.lin,
    required this.dateOfBirth,
    required this.gender,
    required this.country,
    required this.guardianName,
    required this.guardianPhone,
  });

  final String admissionNo;
  final String name;
  final int classId;
  final String lin;
  final String dateOfBirth;
  final String gender;
  final String country;
  final String guardianName;
  final String guardianPhone;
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
                color: role == null
                    ? GlassLiquidTheme.textTertiary
                    : GlassLiquidTheme.textPrimary,
              ),
            ),
          ),
          for (final option in showRoles
              ? const [
                  SecondaryDatabase.rolePrincipal,
                  SecondaryDatabase.roleSubsidiary,
                ]
              : const [
                  SecondaryDatabase.roleCore,
                  SecondaryDatabase.roleElective,
                ])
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
