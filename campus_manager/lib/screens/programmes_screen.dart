import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/campus_manager_database.dart';
import 'widgets.dart';
import 'package:theye_ui/theme.dart';

/// The academic structure: faculty → department → programme → course.
///
/// Three levels above the course because that is what a university has, and
/// because the credit units on a course are the number every GPA on every
/// transcript is weighted by. A course entered with the wrong credits is wrong
/// on every student who ever sits it, so this screen refuses zero outright.
class ProgrammesScreen extends StatefulWidget {
  const ProgrammesScreen({super.key});

  @override
  State<ProgrammesScreen> createState() => _ProgrammesScreenState();
}

class _ProgrammesScreenState extends State<ProgrammesScreen> {
  final _db = CampusDatabase.instance;

  List<Map<String, Object?>> _programmes = const [];
  List<Map<String, Object?>> _courses = const [];
  List<Map<String, Object?>> _semesters = const [];
  int? _programmeId;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final programmes = await _db.programmes();
    _programmeId ??= programmes.isEmpty ? null : programmes.first['id'] as int;
    final courses = _programmeId == null
        ? <Map<String, Object?>>[]
        : await _db.courses(programmeId: _programmeId);
    final semesters = await _db.semesters();
    if (!mounted) return;
    setState(() {
      _programmes = programmes;
      _courses = courses;
      _semesters = semesters;
      _loading = false;
    });
  }

  Future<void> _addProgramme() async {
    final faculties = await _db.faculties();
    if (!mounted) return;

    final faculty = TextEditingController();
    final department = TextEditingController();
    final code = TextEditingController();
    final name = TextEditingController();
    final fee = TextEditingController(text: '0');
    var years = 3;
    var awardLevel = CampusDatabase.awardBachelors;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: 'Add a programme',
          icon: Icons.account_tree_outlined,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GlassInputField(
                controller: faculty,
                labelText: 'Faculty',
                hintText: faculties.isEmpty
                    ? 'Science and Technology'
                    : 'Existing faculties are reused by name',
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              GlassInputField(
                controller: department,
                labelText: 'Department',
                hintText: 'Computer Science',
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              GlassInputField(
                controller: code,
                labelText: 'Programme code',
                hintText: 'BSC-CS',
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              GlassInputField(
                controller: name,
                labelText: 'Programme name',
                hintText: 'Bachelor of Science in Computer Science',
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              GlassInputField(
                controller: fee,
                labelText: 'Fee per semester',
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              Text(
                'Length',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Wrap(
                spacing: 8,
                children: [
                  for (var y = 1; y <= 6; y++)
                    SelectablePill(
                      label: '$y yr',
                      selected: y == years,
                      onTap: () => setInner(() => years = y),
                    ),
                ],
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              Text(
                'Award',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final level in CampusDatabase.awardLevels)
                    SelectablePill(
                      label: CampusDatabase.awardLabel(level),
                      selected: level == awardLevel,
                      onTap: () => setInner(() => awardLevel = level),
                    ),
                ],
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Text(
                // Said at the point of choosing, because it is the rule most
                // likely to be assumed the other way.
                CampusDatabase.isClassified(awardLevel)
                    ? 'Classified into First, Second Upper, Second Lower and '
                          'Pass from the CGPA.'
                    : 'Higher degrees are not classified. No class appears on '
                          'the transcript.',
                style: GlassLiquidTheme.caption.copyWith(
                  color: CampusDatabase.isClassified(awardLevel)
                      ? GlassLiquidTheme.textTertiary
                      : GlassLiquidTheme.accentPurple,
                  height: 1.4,
                ),
              ),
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

    final values = (
      faculty: faculty.text.trim(),
      department: department.text.trim(),
      code: code.text,
      name: name.text,
      fee: double.tryParse(fee.text.trim()) ?? -1,
    );
    for (final c in [faculty, department, code, name, fee]) {
      c.dispose();
    }
    if (ok != true) return;

    try {
      // Faculty and department are typed rather than picked, and reused by
      // name. An institution sets these up once, and a picker with nothing in
      // it on day one is a dead end.
      final existing = faculties.where((f) => f['name'] == values.faculty);
      final facultyId = existing.isNotEmpty
          ? existing.first['id'] as int
          : await _db.addFaculty(values.faculty);
      final departmentId = await _db.addDepartment(
        facultyId,
        values.department,
      );
      await _db.addProgramme(
        departmentId: departmentId,
        code: values.code,
        name: values.name,
        years: years,
        feePerSemester: values.fee,
        awardLevel: awardLevel,
      );
      await _load();
    } on ArgumentError catch (e) {
      _say(e.message.toString());
    }
  }

  Future<void> _addCourse() async {
    final programmeId = _programmeId;
    if (programmeId == null) {
      _say('Add a programme first.');
      return;
    }

    final code = TextEditingController();
    final name = TextEditingController();
    var credits = 3;
    var year = 1;
    var category = 'core';

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: 'Add a course',
          icon: Icons.menu_book_outlined,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GlassInputField(
                controller: code,
                labelText: 'Course code',
                hintText: 'CSC1101',
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              GlassInputField(
                controller: name,
                labelText: 'Course name',
                hintText: 'Structured Programming',
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              Text(
                'Credit units',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Every GPA on every transcript is weighted by this. A '
                'three-credit course counts three times a one-credit course.',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Wrap(
                spacing: 8,
                children: [
                  for (var c = 1; c <= 6; c++)
                    SelectablePill(
                      label: '$c CU',
                      selected: c == credits,
                      onTap: () => setInner(() => credits = c),
                    ),
                ],
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              Text(
                'Year',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Wrap(
                spacing: 8,
                children: [
                  for (var y = 1; y <= 5; y++)
                    SelectablePill(
                      label: 'Year $y',
                      selected: y == year,
                      onTap: () => setInner(() => year = y),
                    ),
                ],
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              Text(
                'Category',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in const [
                    'core',
                    'elective',
                    'prerequisite',
                    'audited',
                  ])
                    SelectablePill(
                      label: option,
                      selected: option == category,
                      onTap: () => setInner(() => category = option),
                    ),
                ],
              ),
              if (category == 'audited') ...[
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                Text(
                  'An audited course earns no credit unit. It appears on the '
                  'transcript and counts toward neither the semester load nor '
                  'the GPA.',
                  style: GlassLiquidTheme.caption.copyWith(
                    color: GlassLiquidTheme.accentOrange,
                    height: 1.4,
                  ),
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

    final values = (code: code.text, name: name.text);
    code.dispose();
    name.dispose();
    if (ok != true) return;

    try {
      await _db.addCourse(
        programmeId: programmeId,
        code: values.code,
        name: values.name,
        creditUnits: credits,
        yearOfStudy: year,
        category: category,
      );
      await _load();
    } on ArgumentError catch (e) {
      _say(e.message.toString());
    }
  }

  Future<void> _addSemester() async {
    final name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: 'Add a semester',
        icon: Icons.event_note,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GlassInputField(
              controller: name,
              labelText: 'Semester',
              hintText: '2026/1',
            ),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            Text(
              'Name it so it sorts: 2026/1 before 2026/2 before 2027/1. A '
              'transcript prints in the order things were sat.',
              style: GlassLiquidTheme.caption.copyWith(
                color: GlassLiquidTheme.textTertiary,
              ),
            ),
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
    );
    final value = name.text;
    name.dispose();
    if (ok != true) return;

    try {
      await _db.addSemester(value, current: true);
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
    final currency = PosConfig.instance.profile.currency;
    final money = NumberFormat.currency(symbol: '$currency ', decimalDigits: 0);

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.account_tree,
        title: 'Programmes and courses',
        pill: _loading ? null : '${_programmes.length} programmes',
        actions: [
          GlassActionButton(
            icon: Icons.event_note,
            label: 'Add semester',
            onPressed: _addSemester,
          ),
          GlassActionButton(
            icon: Icons.menu_book_outlined,
            label: 'Add course',
            onPressed: _addCourse,
          ),
          GlassActionButton(
            icon: Icons.add,
            label: 'Add programme',
            onPressed: _addProgramme,
          ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                if (_semesters.isNotEmpty) ...[
                  Text('Semesters', style: GlassLiquidTheme.heading3),
                  const SizedBox(height: GlassLiquidTheme.spacingSmall),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final s in _semesters)
                        GlassChip(
                          label: '${s['name']}'
                              '${s['current'] == 1 ? '  ·  current' : ''}',
                          color: s['current'] == 1
                              ? GlassLiquidTheme.success
                              : GlassLiquidTheme.textTertiary,
                        ),
                    ],
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingLarge),
                ],
                Text('Programmes', style: GlassLiquidTheme.heading3),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                if (_programmes.isEmpty)
                  const GlassEmptyState(
                    icon: Icons.account_tree_outlined,
                    title: 'No programmes yet',
                    subtitle:
                        'A student has to be reading something before they '
                        'can be admitted.',
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final p in _programmes)
                        SelectablePill(
                          label: '${p['code']}  ·  ${p['faculty']}',
                          selected: p['id'] == _programmeId,
                          onTap: () {
                            setState(() => _programmeId = p['id'] as int);
                            _load();
                          },
                        ),
                    ],
                  ),
                if (_programmeId != null) ...[
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                  _programmeSummary(money),
                  const SizedBox(height: GlassLiquidTheme.spacingLarge),
                  Text('Courses', style: GlassLiquidTheme.heading3),
                  const SizedBox(height: GlassLiquidTheme.spacingSmall),
                  if (_courses.isEmpty)
                    const GlassEmptyState(
                      icon: Icons.menu_book_outlined,
                      title: 'No courses on this programme yet',
                    )
                  else
                    GlassDataTable(
                      columns: const [
                        'Code',
                        'Course',
                        'Credits',
                        'Year',
                        'Category',
                      ],
                      rows: [
                        for (final c in _courses)
                          [
                            Text((c['code'] ?? '') as String),
                            Text((c['name'] ?? '') as String),
                            Text(
                              '${c['credit_units']} CU',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text('Year ${c['year_of_study']}'),
                            Text(
                              (c['category'] ?? 'core') as String,
                              style: TextStyle(
                                color: c['category'] == 'audited'
                                    ? GlassLiquidTheme.accentOrange
                                    : GlassLiquidTheme.textSecondary,
                              ),
                            ),
                          ],
                      ],
                    ),
                ],
              ],
            ),
    );
  }

  Widget _programmeSummary(NumberFormat money) {
    final programme = _programmes.firstWhere((p) => p['id'] == _programmeId);
    final credits = _courses.fold<int>(
      0,
      (sum, c) => sum + (c['credit_units'] as int),
    );
    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            (programme['name'] ?? '') as String,
            style: GlassLiquidTheme.heading3,
          ),
          const SizedBox(height: 4),
          Text(
            '${programme['faculty']}  ·  ${programme['department']}  ·  '
            '${programme['years']} years  ·  '
            '${money.format(((programme['fee_per_semester'] ?? 0) as num).toDouble())} '
            'per semester  ·  $credits CU on offer',
            style: GlassLiquidTheme.caption.copyWith(
              color: GlassLiquidTheme.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}
