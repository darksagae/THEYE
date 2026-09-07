import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/campus_manager_database.dart';
import 'package:theye_ui/theme.dart';

/// The student register.
///
/// A student belongs to a **programme** and a year of study, not to a class.
/// What they are actually studying lives in `enrolments`, one row per course
/// per semester, which is the structural difference between this product and
/// `school_manager` and the reason the two are separate.
class StudentsScreen extends StatefulWidget {
  const StudentsScreen({super.key});

  @override
  State<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends State<StudentsScreen> {
  final _db = CampusDatabase.instance;

  List<Map<String, Object?>> _students = const [];
  List<Map<String, Object?>> _programmes = const [];
  List<Map<String, Object?>> _intakes = const [];
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  // --------------------------------------------------------------- photographs

  /// Puts a photograph on a student.
  ///
  /// The file is copied into the campus's own folder rather than referenced
  /// where it was picked from: a path into somebody's Downloads stops working
  /// the moment the file is tidied away, and a register full of broken images
  /// is worse than one with none.
  Future<void> _setPhoto(Map<String, Object?> student) async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.image);
    final path = picked?.files.single.path;
    if (path == null) return;

    final id = student['id'] as int;
    final stored = await PhotoStore.import(
      sourcePath: path,
      basename: 'student_$id',
    );
    if (stored == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not read that file.')),
        );
      }
      return;
    }
    await _db.setStudentPhoto(id, stored);
    await _load();
  }

  Future<void> _clearPhoto(Map<String, Object?> student) async {
    final id = student['id'] as int;
    await _db.setStudentPhoto(id, null);
    await PhotoStore.removeFor('student_$id');
    await _load();
  }

  Future<void> _load() async {
    final students = await _db.students(query: _query);
    final programmes = await _db.programmes();
    final intakes = await _db.intakes();
    if (!mounted) return;
    setState(() {
      _students = students;
      _programmes = programmes;
      _intakes = intakes;
      _loading = false;
    });
  }

  Future<void> _add() async {
    if (_programmes.isEmpty) {
      _say('Add a programme first — a student has to be reading something.');
      return;
    }

    final regNo = TextEditingController();
    final name = TextEditingController();
    final phone = TextEditingController();
    var programmeId = _programmes.first['id'] as int;
    var year = 1;
    // Defaulted from the intakes already loaded rather than re-read here, so
    // the dialog opens without an await between it and the context.
    var intakeId =
        (_intakes.where((i) => i['current'] == 1).firstOrNull ??
                _intakes.lastOrNull)?['id']
            as int?;
    var mode = CampusDatabase.modeDay;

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
                controller: regNo,
                labelText: 'Registration number',
                hintText: '26/U/1234',
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              GlassInputField(controller: name, labelText: 'Full name'),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              GlassInputField(controller: phone, labelText: 'Phone'),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              Text(
                'Programme',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in _programmes)
                    _Pill(
                      label: (p['code'] ?? '') as String,
                      selected: p['id'] == programmeId,
                      onTap: () => setInner(() => programmeId = p['id'] as int),
                    ),
                ],
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              Text(
                'Year of study',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Wrap(
                spacing: 8,
                children: [
                  for (var y = 1; y <= 5; y++)
                    _Pill(
                      label: 'Year $y',
                      selected: y == year,
                      onTap: () => setInner(() => year = y),
                    ),
                ],
              ),
              if (_intakes.isNotEmpty) ...[
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                Text(
                  'Intake',
                  style: GlassLiquidTheme.caption.copyWith(
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final intake in _intakes)
                      _Pill(
                        label: (intake['name'] ?? '') as String,
                        selected: intake['id'] == intakeId,
                        onTap: () =>
                            setInner(() => intakeId = intake['id'] as int),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              Text(
                // A property of the student, not the programme: the same
                // programme runs day, evening and weekend at once, and an
                // evening student is on the same course as a day one.
                'Study mode',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in CampusDatabase.studyModes)
                    _Pill(
                      label: option[0].toUpperCase() + option.substring(1),
                      selected: option == mode,
                      onTap: () => setInner(() => mode = option),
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

    final values = (regNo: regNo.text, name: name.text, phone: phone.text);
    regNo.dispose();
    name.dispose();
    phone.dispose();
    if (ok != true) return;

    try {
      await _db.addStudent(
        registrationNo: values.regNo,
        name: values.name,
        programmeId: programmeId,
        yearOfStudy: year,
        phone: values.phone,
        intakeId: intakeId,
        studyMode: mode,
      );
      final d = await _db.db;
      await PosCoreSchema.audit(
        d,
        operator: Session.instance.username,
        action: 'student-admitted',
        details: values.name.trim(),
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
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.school,
        title: 'Students',
        pill: _loading ? null : '${_students.length}',
        actions: [
          GlassActionButton(icon: Icons.add, label: 'Admit', onPressed: _add),
        ],
      ),
      search: GlassSearchBar(
        hintText: 'Search by name or registration number',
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
              title: 'Nobody admitted yet',
              subtitle: 'Add a programme, then admit your first student.',
            )
          : GlassDataTable(
              columnSpacing: 28,
              columns: const [
                'Reg. no',
                'Name',
                'Programme',
                'Award',
                'Year',
                'Intake',
                'Mode',
                'Phone',
                '',
              ],
              rows: [
                for (final s in _students)
                  [
                    Text((s['registration_no'] ?? '') as String),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // The photograph if there is one, the student's
                        // initials if not. Optional throughout: a campus that
                        // photographs nobody sees the same list it has now.
                        PictureTile(
                          name: (s['name'] ?? '') as String,
                          path: s['photo_path'] as String?,
                          size: 34,
                        ),
                        const SizedBox(width: GlassLiquidTheme.spacingSmall),
                        Text((s['name'] ?? '') as String),
                      ],
                    ),
                    Text(
                      (s['programme_code'] ?? '—') as String,
                      style: TextStyle(color: GlassLiquidTheme.textSecondary),
                    ),
                    Text(
                      CampusDatabase.awardLabel(
                        (s['award_level'] ?? 'bachelors') as String,
                      ),
                      style: TextStyle(color: GlassLiquidTheme.textSecondary),
                    ),
                    Text('Year ${s['year_of_study']}'),
                    Text(
                      (s['intake'] ?? '—') as String,
                      style: TextStyle(color: GlassLiquidTheme.textSecondary),
                    ),
                    Text(
                      (s['study_mode'] ?? '') as String,
                      style: TextStyle(
                        color: s['study_mode'] == CampusDatabase.modeDay
                            ? GlassLiquidTheme.textSecondary
                            : GlassLiquidTheme.accentPurple,
                      ),
                    ),
                    Text((s['phone'] ?? '') as String),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: s['photo_path'] == null
                              ? 'Add photograph'
                              : 'Change photograph',
                          icon: Icon(
                            s['photo_path'] == null
                                ? Icons.add_a_photo_outlined
                                : Icons.photo_camera_outlined,
                            size: 17,
                            color: GlassLiquidTheme.textSecondary,
                          ),
                          onPressed: () => _setPhoto(s),
                        ),
                        if (s['photo_path'] != null)
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Remove photograph',
                            icon: Icon(
                              Icons.hide_image_outlined,
                              size: 17,
                              color: GlassLiquidTheme.textSecondary,
                            ),
                            onPressed: () => _clearPhoto(s),
                          ),
                      ],
                    ),
                  ],
              ],
            ),
    );
  }
}

/// A selectable pill. Private here; `programmes_screen` has its own because
/// the two have not needed to diverge and a shared one would be a widget
/// nobody owns.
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
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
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
