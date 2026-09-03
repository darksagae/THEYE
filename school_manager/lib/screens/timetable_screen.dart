import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/school_manager_database.dart';
import 'package:theye_ui/theme.dart';

/// The class timetable: days across, periods down.
///
/// The only genuinely hard part is the one thing a paper timetable cannot do
/// for itself. Each class's page looks correct in isolation, so a teacher
/// booked into two rooms at the same time is invisible until the morning it
/// happens. Every assignment here is checked against every other class first,
/// and a clash is shown before it is saved rather than reported afterwards.
class TimetableScreen extends StatefulWidget {
  const TimetableScreen({super.key});

  @override
  State<TimetableScreen> createState() => _TimetableScreenState();
}

class _TimetableScreenState extends State<TimetableScreen> {
  final _db = SchoolDatabase.instance;

  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  Institution? _school;
  List<Map<String, Object?>> _classes = const [];
  List<Map<String, Object?>> _subjects = const [];

  /// (day, period) -> the row for that slot.
  Map<(int, int), Map<String, Object?>> _slots = {};

  int? _classId;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final school = await _db.institution();
    final classes = await _db.classes();
    final subjects = await _db.subjects();
    _classId ??= classes.isEmpty ? null : classes.first['id'] as int;

    final slots = <(int, int), Map<String, Object?>>{};
    if (_classId != null) {
      for (final row in await _db.timetableFor(_classId!)) {
        slots[(row['day'] as int, row['period'] as int)] = row;
      }
    }

    if (!mounted) return;
    setState(() {
      _school = school;
      _classes = classes;
      _subjects = subjects;
      _slots = slots;
      _loading = false;
    });
  }

  Future<void> _editSlot(int day, int period) async {
    final classId = _classId;
    if (classId == null) return;

    final existing = _slots[(day, period)];
    var subjectId = existing?['subject_id'] as int?;
    final teacherController = TextEditingController(
      text: (existing?['teacher'] ?? '') as String,
    );
    String? clash;
    // A clash warns once and then gets out of the way. A school with one
    // teacher covering two classes in one room does exist, and the software
    // should not claim to know better than the head teacher — it should only
    // make sure it never happens by accident.
    var clashAcknowledged = false;

    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => GlassDialog(
          title: '${_days[day - 1]}, period $period',
          icon: Icons.schedule,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Subject',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final subject in _subjects)
                    _Selectable(
                      label: subject['name'] as String,
                      selected: subject['id'] == subjectId,
                      onTap: () => setDialogState(
                        () => subjectId = subject['id'] as int,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              GlassInputField(
                controller: teacherController,
                labelText: 'Teacher',
                hintText: 'Optional, but needed for clash checking',
              ),
              if (clash != null) ...[
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                Text(
                  clash!,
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
                label: 'Clear slot',
                onPressed: () => Navigator.of(context).pop('clear'),
              ),
            GlassDialogButton(
              label: 'Cancel',
              onPressed: () => Navigator.of(context).pop(null),
            ),
            GlassDialogButton(
              label: 'Save',
              primary: true,
              onPressed: () async {
                if (subjectId == null) {
                  setDialogState(() => clash = 'Pick a subject first.');
                  return;
                }
                final busy = await _db.teacherClash(
                  teacher: teacherController.text,
                  day: day,
                  period: period,
                  exceptClassId: classId,
                );
                if (busy != null && !clashAcknowledged) {
                  clashAcknowledged = true;
                  setDialogState(
                    () => clash =
                        '${teacherController.text.trim()} is already teaching '
                        '$busy at this time. Save again to allow it.',
                  );
                  return;
                }
                if (context.mounted) Navigator.of(context).pop('save');
              },
            ),
          ],
        ),
      ),
    );

    final teacher = teacherController.text;
    teacherController.dispose();

    if (result == 'clear') {
      await _db.clearTimetableSlot(
        classId: classId,
        day: day,
        period: period,
      );
    } else if (result == 'save' && subjectId != null) {
      await _db.setTimetableSlot(
        classId: classId,
        day: day,
        period: period,
        subjectId: subjectId!,
        teacher: teacher,
      );
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const GlassScreen(
        header: GlassHeader(icon: Icons.schedule, title: 'Timetable'),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.schedule,
        title: 'Timetable',
        pill: '${_slots.length} periods set',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final c in _classes)
                  Padding(
                    padding: const EdgeInsets.only(
                      right: GlassLiquidTheme.spacingSmall,
                    ),
                    child: _Selectable(
                      label: c['name'] as String,
                      selected: c['id'] == _classId,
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
    if (_classId == null) {
      return GlassEmptyState(
        icon: Icons.class_outlined,
        title: 'No ${_school?.classNounPlural.toLowerCase() ?? 'classes'} yet',
        subtitle:
            'Add a ${_school?.classNoun.toLowerCase() ?? 'class'} before a '
            'timetable can be drawn.',
      );
    }
    if (_subjects.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.menu_book_outlined,
        title: 'No subjects yet',
        subtitle: 'Subjects are added on the Gradebook screen.',
      );
    }

    return SingleChildScrollView(
      child: GlassDataTable(
        columns: ['Period', ..._days],
        rows: [
          for (var period = 1;
              period <= SchoolDatabase.periodsPerDay;
              period++)
            [
              Text(
                '$period',
                style: TextStyle(
                  color: GlassLiquidTheme.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              for (var day = 1; day <= _days.length; day++)
                _slotCell(day, period),
            ],
        ],
      ),
    );
  }

  Widget _slotCell(int day, int period) {
    final slot = _slots[(day, period)];
    return InkWell(
      onTap: () => _editSlot(day, period),
      borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusSmall),
      child: Container(
        constraints: const BoxConstraints(minWidth: 110),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: slot == null
            ? Text('—', style: TextStyle(color: GlassLiquidTheme.borderSubtle))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    slot['subject_name'] as String,
                    style: TextStyle(color: GlassLiquidTheme.textPrimary),
                  ),
                  if ((slot['teacher'] as String).isNotEmpty)
                    Text(
                      slot['teacher'] as String,
                      style: TextStyle(
                        color: GlassLiquidTheme.textTertiary,
                        fontSize: 11,
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

/// A selectable pill, used for both the class tabs and the subject picker.
class _Selectable extends StatelessWidget {
  const _Selectable({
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
