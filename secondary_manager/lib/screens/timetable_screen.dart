import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/secondary_manager_database.dart';
import '../services/timetable_pdf.dart';
import 'widgets.dart';
import 'package:theye_ui/theme.dart';

/// The timetable: drafted, customisable, and printed as a table.
///
/// Three things it does that the primary product's fixed grid could not:
///
///  * **Periods carry real times and a kind.** Break and lunch draw as bands
///    across the whole width rather than as lessons nobody teaches, which is
///    how a timetable is actually read — a teacher looks for where their
///    lesson sits relative to break, not for period 7.
///  * **Teachers are records.** So the clash check is by identity rather than
///    by a typed string, and **a teacher's own timetable falls out of the same
///    rows** — which is the sheet a teacher is actually handed.
///  * **It prints.** A timetable that lives only on a screen is not a
///    timetable; it goes on a staffroom wall.
///
/// Clash detection warns once and then allows. One teacher covering two
/// classes does happen, and the software should stop it happening by accident
/// rather than claim to know better than the head teacher.
class TimetableScreen extends StatefulWidget {
  const TimetableScreen({super.key});

  @override
  State<TimetableScreen> createState() => _TimetableScreenState();
}

class _TimetableScreenState extends State<TimetableScreen> {
  final _db = SecondaryDatabase.instance;

  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  List<Map<String, Object?>> _classes = const [];
  List<Map<String, Object?>> _subjects = const [];
  List<Map<String, Object?>> _teachers = const [];
  List<Map<String, Object?>> _periods = const [];

  /// (day, period id) -> the row in that slot.
  Map<(int, int), Map<String, Object?>> _slots = {};

  int? _classId;
  int? _teacherId;
  bool _byTeacher = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final classes = await _db.classes();
    final teachers = await _db.teachers();
    final periods = await _db.periods();
    _classId ??= classes.isEmpty ? null : classes.first['id'] as int;
    _teacherId ??= teachers.isEmpty ? null : teachers.first['id'] as int;

    final level = _classId == null
        ? SecondaryDatabase.levelO
        : (classes.firstWhere((c) => c['id'] == _classId)['level'] ?? 'o')
              as String;
    final subjects = await _db.subjects(level: level);

    final rows = _byTeacher
        ? (_teacherId == null
              ? <Map<String, Object?>>[]
              : await _db.timetableForTeacher(_teacherId!))
        : (_classId == null
              ? <Map<String, Object?>>[]
              : await _db.timetableFor(_classId!));

    final slots = <(int, int), Map<String, Object?>>{};
    for (final row in rows) {
      slots[(row['day'] as int, row['period_id'] as int)] = row;
    }

    if (!mounted) return;
    setState(() {
      _classes = classes;
      _subjects = subjects;
      _teachers = teachers;
      _periods = periods;
      _slots = slots;
      _loading = false;
    });
  }

  Future<void> _editSlot(int day, Map<String, Object?> period) async {
    final classId = _classId;
    if (classId == null || _byTeacher) return;
    if (period['kind'] != 'lesson') {
      _say('That is ${period['kind']} time.');
      return;
    }

    final periodId = period['id'] as int;
    final existing = _slots[(day, periodId)];
    var subjectId = existing?['subject_id'] as int?;
    var teacherId = existing?['teacher_id'] as int?;
    final room = TextEditingController(
      text: (existing?['room'] ?? '') as String,
    );
    String? warning;
    var clashAcknowledged = false;

    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title:
              '${_days[day - 1]}  ·  ${period['starts_at']}–${period['ends_at']}',
          icon: Icons.schedule,
          width: 520,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label('Subject'),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final subject in _subjects)
                    SelectablePill(
                      label: (subject['name'] ?? '') as String,
                      selected: subject['id'] == subjectId,
                      onTap: () =>
                          setInner(() => subjectId = subject['id'] as int),
                    ),
                ],
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              _label('Teacher'),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final teacher in _teachers)
                    SelectablePill(
                      label: (teacher['name'] ?? '') as String,
                      selected: teacher['id'] == teacherId,
                      onTap: () =>
                          setInner(() => teacherId = teacher['id'] as int),
                    ),
                ],
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              GlassInputField(
                controller: room,
                labelText: 'Room',
                hintText: 'Optional',
              ),
              if (warning != null) ...[
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                Text(
                  warning!,
                  style: GlassLiquidTheme.caption.copyWith(
                    color: GlassLiquidTheme.accentOrange,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            if (existing != null)
              GlassDialogButton(
                label: 'Clear',
                onPressed: () => Navigator.of(context).pop('clear'),
              ),
            GlassDialogButton(
              label: 'Cancel',
              onPressed: () => Navigator.of(context).pop(),
            ),
            GlassDialogButton(
              label: 'Save',
              primary: true,
              onPressed: () async {
                if (subjectId == null) {
                  setInner(() => warning = 'Pick a subject first.');
                  return;
                }
                if (teacherId != null && !clashAcknowledged) {
                  final busy = await _db.teacherClash(
                    teacherId: teacherId!,
                    day: day,
                    periodId: periodId,
                    exceptClassId: classId,
                  );
                  if (busy != null) {
                    clashAcknowledged = true;
                    final name = _teachers.firstWhere(
                      (t) => t['id'] == teacherId,
                    )['name'];
                    setInner(
                      () => warning =
                          '$name is already teaching $busy at this time. '
                          'Save again to allow it.',
                    );
                    return;
                  }
                }
                if (context.mounted) Navigator.of(context).pop('save');
              },
            ),
          ],
        ),
      ),
    );

    final roomText = room.text;
    room.dispose();

    if (result == 'clear') {
      await _db.clearTimetableSlot(
        classId: classId,
        day: day,
        periodId: periodId,
      );
    } else if (result == 'save' && subjectId != null) {
      await _db.setTimetableSlot(
        classId: classId,
        day: day,
        periodId: periodId,
        subjectId: subjectId!,
        teacherId: teacherId,
        room: roomText,
      );
    }
    await _load();
  }

  Future<void> _editPeriod(Map<String, Object?> period) async {
    final from = TextEditingController(text: period['starts_at'] as String);
    final to = TextEditingController(text: period['ends_at'] as String);
    var kind = period['kind'] as String;
    String? error;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: 'Period ${period['number']}',
          icon: Icons.access_time,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: GlassInputField(
                      controller: from,
                      labelText: 'From',
                      hintText: '08:00',
                    ),
                  ),
                  const SizedBox(width: GlassLiquidTheme.spacingSmall),
                  Expanded(
                    child: GlassInputField(
                      controller: to,
                      labelText: 'To',
                      hintText: '08:40',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              _label('Kind'),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Wrap(
                spacing: 8,
                children: [
                  for (final option in const ['lesson', 'break', 'lunch'])
                    SelectablePill(
                      label: option,
                      selected: option == kind,
                      accent: option == 'lesson'
                          ? null
                          : GlassLiquidTheme.accentOrange,
                      onTap: () => setInner(() => kind = option),
                    ),
                ],
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Text(
                'Break and lunch draw across the whole timetable and cannot '
                'be timetabled into.',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                Text(
                  error!,
                  style: GlassLiquidTheme.caption.copyWith(
                    color: GlassLiquidTheme.accentOrange,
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
              label: 'Save',
              primary: true,
              onPressed: () async {
                try {
                  await _db.setPeriodTimes(
                    period['id'] as int,
                    startsAt: from.text.trim(),
                    endsAt: to.text.trim(),
                    kind: kind,
                  );
                  if (context.mounted) Navigator.of(context).pop(true);
                } on ArgumentError catch (e) {
                  setInner(() => error = e.message.toString());
                }
              },
            ),
          ],
        ),
      ),
    );
    from.dispose();
    to.dispose();
    if (ok == true) await _load();
  }

  Future<void> _print() async {
    if (_byTeacher) {
      final teacherId = _teacherId;
      if (teacherId == null) return;
      final teacher = _teachers.firstWhere((t) => t['id'] == teacherId);
      final path = await TimetablePdf.saveTeacher(
        teacherName: (teacher['name'] ?? '') as String,
        periods: _periods,
        slots: _slots,
        days: _days,
      );
      _say('Saved to $path');
    } else {
      final classId = _classId;
      if (classId == null) return;
      final klass = _classes.firstWhere((c) => c['id'] == classId);
      final path = await TimetablePdf.saveClass(
        className: (klass['name'] ?? '') as String,
        periods: _periods,
        slots: _slots,
        days: _days,
      );
      _say('Saved to $path');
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
    final lessons = _slots.length;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.schedule,
        title: 'Timetable',
        pill: _loading ? null : '$lessons periods set',
        actions: [
          GlassActionButton(
            icon: _byTeacher ? Icons.class_outlined : Icons.person_outline,
            label: _byTeacher ? 'By class' : 'By teacher',
            onPressed: () {
              setState(() => _byTeacher = !_byTeacher);
              _load();
            },
          ),
          GlassActionButton(
            icon: Icons.picture_as_pdf,
            label: 'Print',
            onPressed: _print,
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
                      if (_byTeacher)
                        for (final teacher in _teachers)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: SelectablePill(
                              label: (teacher['name'] ?? '') as String,
                              selected: teacher['id'] == _teacherId,
                              onTap: () {
                                setState(
                                  () => _teacherId = teacher['id'] as int,
                                );
                                _load();
                              },
                            ),
                          )
                      else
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
                Expanded(child: _grid()),
              ],
            ),
    );
  }

  Widget _grid() {
    if (_periods.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.access_time,
        title: 'No periods yet',
      );
    }
    if (!_byTeacher && _classes.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.class_outlined,
        title: 'No classes yet',
        subtitle: 'Add one on the Curriculum screen.',
      );
    }

    return SingleChildScrollView(
      child: GlassPanel(
        padding: EdgeInsets.zero,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _headerRow(),
              for (final period in _periods) _periodRow(period),
            ],
          ),
        ),
      ),
    );
  }

  Widget _headerRow() => Container(
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.06),
      border: Border(
        bottom: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
      ),
    ),
    child: Row(
      children: [
        _cell(
          'Time',
          width: 120,
          bold: true,
        ),
        for (final day in _days) _cell(day, bold: true),
      ],
    ),
  );

  Widget _periodRow(Map<String, Object?> period) {
    final kind = period['kind'] as String;
    final isLesson = kind == 'lesson';
    final time = '${period['starts_at']}\n${period['ends_at']}';

    // A break spans the whole width. That is what it looks like on a printed
    // timetable and it is how anyone reading one finds their place.
    if (!isLesson) {
      return InkWell(
        onTap: () => _editPeriod(period),
        child: Container(
          decoration: BoxDecoration(
            color: GlassLiquidTheme.accentOrange.withValues(alpha: 0.14),
            border: Border(
              bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
            ),
          ),
          child: Row(
            children: [
              _cell(time, width: 120),
              Container(
                width: _days.length * 150,
                padding: const EdgeInsets.symmetric(vertical: 10),
                alignment: Alignment.center,
                child: Text(
                  kind.toUpperCase(),
                  style: GlassLiquidTheme.bodyMedium.copyWith(
                    color: GlassLiquidTheme.accentOrange,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: () => _editPeriod(period),
            child: _cell(time, width: 120),
          ),
          for (var day = 1; day <= _days.length; day++)
            _slotCell(day, period),
        ],
      ),
    );
  }

  Widget _slotCell(int day, Map<String, Object?> period) {
    final slot = _slots[(day, period['id'] as int)];
    return InkWell(
      onTap: () => _editSlot(day, period),
      child: Container(
        width: 150,
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
          ),
        ),
        child: slot == null
            ? Text('—', style: TextStyle(color: GlassLiquidTheme.borderSubtle))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    (slot['subject_name'] ?? '') as String,
                    style: GlassLiquidTheme.bodyMedium.copyWith(
                      color: GlassLiquidTheme.textPrimary,
                    ),
                  ),
                  Text(
                    // A teacher's own sheet wants the class; a class's sheet
                    // wants the teacher. Same rows, different question.
                    _byTeacher
                        ? (slot['class_name'] ?? '') as String
                        : (slot['teacher_name'] ?? 'unassigned') as String,
                    style: GlassLiquidTheme.caption.copyWith(
                      color: slot['teacher_name'] == null && !_byTeacher
                          ? GlassLiquidTheme.accentOrange
                          : GlassLiquidTheme.textTertiary,
                    ),
                  ),
                  if (((slot['room'] ?? '') as String).isNotEmpty)
                    Text(
                      slot['room'] as String,
                      style: GlassLiquidTheme.caption.copyWith(
                        color: GlassLiquidTheme.textTertiary,
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _cell(String text, {double width = 150, bool bold = false}) =>
      Container(
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Text(
          text,
          style: GlassLiquidTheme.caption.copyWith(
            color: bold ? GlassLiquidTheme.textPrimary : GlassLiquidTheme.textTertiary,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
            height: 1.3,
          ),
        ),
      );

  Widget _label(String text) => Text(
    text,
    style: GlassLiquidTheme.bodyMedium.copyWith(color: GlassLiquidTheme.textPrimary),
  );
}
