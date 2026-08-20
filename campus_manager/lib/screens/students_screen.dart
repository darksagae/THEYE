import 'package:flutter/material.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/campus_manager_database.dart';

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
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final students = await _db.students(query: _query);
    final programmes = await _db.programmes();
    if (!mounted) return;
    setState(() {
      _students = students;
      _programmes = programmes;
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
      regNo: regNo.text,
      name: name.text,
      phone: phone.text,
    );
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
              columns: const ['Reg. no', 'Name', 'Programme', 'Year', 'Phone'],
              rows: [
                for (final s in _students)
                  [
                    Text((s['registration_no'] ?? '') as String),
                    Text((s['name'] ?? '') as String),
                    Text(
                      (s['programme_code'] ?? '—') as String,
                      style: const TextStyle(color: Colors.white70),
                    ),
                    Text('Year ${s['year_of_study']}'),
                    Text((s['phone'] ?? '') as String),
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
            color: Colors.white,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}
