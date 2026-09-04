import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/school_manager_database.dart';
import '../services/report_card_pdf.dart';
import 'widgets.dart';
import 'package:theye_ui/theme.dart';

/// The register, as a register: one line per pupil, everything a school office
/// is asked for on that line.
///
/// It was a list of cards showing a name and a phone number. What an office
/// actually gets asked is "what does this child owe", "what is their learner
/// number", "who is the guardian" — so those are columns, and the fee balance
/// is the one that is coloured, because it is the one somebody is standing at
/// the desk about.
///
/// Withdrawing a pupil does **not** delete them. A child who leaves in P4 has
/// three years of marks and receipts against their name and a school asked for
/// them two years later has to be able to produce them.
class StudentsScreen extends StatefulWidget {
  const StudentsScreen({super.key});

  @override
  State<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends State<StudentsScreen> {
  final _db = SchoolDatabase.instance;
  final _money = NumberFormat('#,##0');

  Institution? _school;
  List<Map<String, Object?>> _students = const [];
  List<Map<String, Object?>> _classes = const [];
  Map<int, SchoolStudentProfile> _profiles = const {};
  String _currency = '';

  /// Null means every class. The register opens on all of them; a school with
  /// one class would find "pick a class first" absurd.
  int? _classFilter;
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final school = await _db.institution();
    final classes = await _db.classes();
    final students = await _db.students(query: _query, classId: _classFilter);

    // The balance is a column, so it is fetched for the whole page rather than
    // per row as it draws — a table that queried per cell would flicker its
    // way down the screen.
    final profiles = <int, SchoolStudentProfile>{};
    for (final student in students) {
      final id = student['id'] as int;
      final profile = await _db.studentProfile(id);
      if (profile != null) profiles[id] = profile;
    }

    if (!mounted) return;
    setState(() {
      _school = school;
      _classes = classes;
      _students = students;
      _profiles = profiles;
      _currency = PosConfig.instance.profile.currency;
      _loading = false;
    });
  }

  // ------------------------------------------------------------ admit, edit

  Future<void> _admit() async {
    if (_classes.isEmpty) {
      _say('Add a class first — on the Fee Desk or Settings.');
      return;
    }
    final values = await _particulars(
      title: 'Admit a pupil',
      icon: Icons.person_add_alt,
      confirm: 'Admit',
      initialClassId: _classFilter ?? _classes.first['id'] as int,
    );
    if (values == null) return;

    try {
      await _db.addStudent(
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

  // --------------------------------------------------------------- photographs

  /// Puts a photograph on a pupil.
  ///
  /// The file is copied into the school's own folder rather than referenced
  /// where it was picked from: a path into somebody's Downloads stops working
  /// the moment the file is tidied away, and a register full of broken images
  /// is worse than one with none.
  Future<void> _setPhoto(SchoolStudentProfile profile) async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.image);
    final path = picked?.files.single.path;
    if (path == null) return;

    final stored = await PhotoStore.import(
      sourcePath: path,
      basename: 'student_${profile.id}',
    );
    if (stored == null) {
      if (mounted) _say('Could not read that file.');
      return;
    }
    await _db.setStudentPhoto(profile.id, stored);
    await _load();
  }

  Future<void> _clearPhoto(SchoolStudentProfile profile) async {
    await _db.setStudentPhoto(profile.id, null);
    await PhotoStore.removeFor('student_${profile.id}');
    await _load();
  }

  Future<void> _edit(SchoolStudentProfile profile) async {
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
  /// One form rather than two, because a school that can enter a nationality on
  /// admission and not correct it afterwards has a register that goes wrong
  /// permanently the first time somebody mistypes.
  Future<_Particulars?> _particulars({
    required String title,
    required IconData icon,
    required String confirm,
    required int initialClassId,
    SchoolStudentProfile? initial,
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
                    GlassInputField(controller: country, labelText: 'Country'),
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
                      for (final option in SchoolDatabase.genders)
                        _Pill(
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
                  _label(_school?.classNoun ?? 'Class'),
                  const SizedBox(height: GlassLiquidTheme.spacingSmall),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final c in _classes)
                        _Pill(
                          label: (c['name'] ?? '') as String,
                          selected: c['id'] == classId,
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

  // ----------------------------------------------------------------- view

  Future<void> _view(SchoolStudentProfile profile) async {
    await showDialog<void>(
      context: context,
      builder: (context) => GlassDialog(
        title: profile.name,
        icon: Icons.badge_outlined,
        width: 560,
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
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
              _field(_school?.classNoun ?? 'Class', profile.className),
              _field('Guardian', profile.guardianName),
              _field('Guardian phone', profile.guardianPhone),
              Divider(height: 24, color: GlassLiquidTheme.borderSubtle),
              _field('Fees billed', _money.format(profile.feesBilled)),
              _field('Fees paid', _money.format(profile.feesPaid)),
              _field(
                'Balance',
                '${profile.feeStatus}  ·  '
                    '${_money.format(profile.feesBalance)}',
                warn: profile.owes,
              ),
            ],
          ),
        ),
        actions: [
          GlassDialogButton(
            label: 'Report card',
            onPressed: () {
              Navigator.of(context).pop();
              _reportCard(profile);
            },
          ),
          GlassDialogButton(
            label: 'Close',
            primary: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Future<void> _reportCard(SchoolStudentProfile profile) async {
    final terms = await _db.markTerms();
    if (terms.isEmpty) {
      _say('No marks have been entered yet.');
      return;
    }
    final card = await _db.reportCardFor(profile.id, terms.first);
    if (card == null) {
      // A term with nothing in it is not a result, and printing one would be
      // inventing a document.
      _say('No marks recorded for ${profile.name} in ${terms.first}.');
      return;
    }
    final path = await ReportCardPdf.save(card);
    _say('Saved to $path');
  }

  Future<void> _withdraw(SchoolStudentProfile profile) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: 'Withdraw ${profile.name}?',
        icon: Icons.person_off_outlined,
        content: Text(
          'They come off the register and out of every class list. Their '
          'marks, fees and receipts are kept — a school asked for them two '
          'years from now has to be able to produce them.',
          style: GlassLiquidTheme.bodyMedium.copyWith(
            height: 1.5,
            color: GlassLiquidTheme.textPrimary,
          ),
        ),
        actions: [
          GlassDialogButton(
            label: 'Cancel',
            onPressed: () => Navigator.of(context).pop(false),
          ),
          GlassDialogButton(
            label: 'Withdraw',
            primary: true,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _db.withdrawStudent(profile.id);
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
    final noun = _school?.classNoun ?? 'Class';

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.badge,
        title: 'Pupils',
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
                      label: noun,
                      value: _classFilter ?? -1,
                      options: [
                        (-1, 'All ${noun.toLowerCase()}es'),
                        for (final c in _classes)
                          (c['id'] as int, (c['name'] ?? '') as String),
                      ],
                      onChanged: (id) {
                        setState(() => _classFilter = id == -1 ? null : id);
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
                          subtitle: 'Try another class, or admit a pupil.',
                        )
                      : SingleChildScrollView(child: _table(noun)),
                ),
              ],
            ),
    );
  }

  Widget _table(String noun) {
    return GlassDataTable(
      columnSpacing: 26,
      columns: [
        'Pupil',
        'Adm. no',
        'Learner ID',
        noun,
        'Gender',
        'Guardian',
        'Balance',
        '',
      ],
      rows: [
        for (final student in _students)
          if (_profiles[student['id'] as int] case final profile?)
            _row(profile),
      ],
    );
  }

  List<Widget> _row(SchoolStudentProfile profile) {
    return [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // The photograph if there is one, the same initials if not --
          // PictureTile falls back to exactly what InitialsAvatar drew,
          // so a school that photographs nobody sees no change at all.
          PictureTile(name: profile.name, path: profile.photoPath, size: 34),
          const SizedBox(width: GlassLiquidTheme.spacingSmall),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                profile.name,
                style: TextStyle(
                  color: GlassLiquidTheme.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (profile.age != null)
                Text(
                  '${profile.age} years',
                  style: GlassLiquidTheme.caption.copyWith(
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
            ],
          ),
        ],
      ),
      Text(profile.admissionNo),
      // Blank shows a dash. "No number yet" is the normal state of a new
      // admission, and an empty cell reads as a rendering fault.
      Text(
        profile.lin.isEmpty ? '—' : profile.lin,
        style: TextStyle(
          color: profile.lin.isEmpty
              ? GlassLiquidTheme.textTertiary
              : GlassLiquidTheme.textSecondary,
        ),
      ),
      Text(profile.className.isEmpty ? '—' : profile.className),
      Text(profile.gender.isEmpty ? '—' : profile.gender),
      Text(profile.guardianName.isEmpty ? '—' : profile.guardianName),
      _balance(profile),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _iconAction(Icons.visibility_outlined, 'View', () => _view(profile)),
          _iconAction(Icons.edit_outlined, 'Edit', () => _edit(profile)),
          _iconAction(
            profile.photoPath == null
                ? Icons.add_a_photo_outlined
                : Icons.photo_camera_outlined,
            profile.photoPath == null ? 'Add photograph' : 'Change photograph',
            () => _setPhoto(profile),
          ),
          if (profile.photoPath != null)
            _iconAction(
              Icons.hide_image_outlined,
              'Remove photograph',
              () => _clearPhoto(profile),
            ),
          _iconAction(
            Icons.person_off_outlined,
            'Withdraw',
            () => _withdraw(profile),
            danger: true,
          ),
        ],
      ),
    ];
  }

  Widget _balance(SchoolStudentProfile profile) {
    if (!profile.owes) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            profile.feesBilled <= 0
                ? Icons.remove_circle_outline
                : Icons.check_circle_outline,
            size: 15,
            color: profile.feesBilled <= 0
                ? GlassLiquidTheme.textTertiary
                : GlassLiquidTheme.accentGreen,
          ),
          const SizedBox(width: 6),
          Text(
            profile.feeStatus,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: profile.feesBilled <= 0
                  ? GlassLiquidTheme.textTertiary
                  : GlassLiquidTheme.accentGreen,
            ),
          ),
        ],
      );
    }
    return Text(
      '$_currency ${_money.format(profile.feesBalance)}'.trim(),
      style: TextStyle(
        fontWeight: FontWeight.w700,
        color: GlassLiquidTheme.accentRed,
      ),
    );
  }

  Widget _iconAction(
    IconData icon,
    String tooltip,
    VoidCallback onTap, {
    bool danger = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: IconButton(
        icon: Icon(icon, size: 17),
        color: danger
            ? GlassLiquidTheme.accentRed
            : GlassLiquidTheme.textSecondary,
        visualDensity: VisualDensity.compact,
        onPressed: onTap,
      ),
    );
  }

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

class _Pill extends StatelessWidget {
  const _Pill({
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
            color: GlassLiquidTheme.textPrimary,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}
