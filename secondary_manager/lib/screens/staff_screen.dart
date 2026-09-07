import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';
import 'package:theye_pos/theye_pos.dart';

import '../db/secondary_manager_database.dart';
import 'widgets.dart';

/// The teaching staff.
///
/// Teachers are records rather than typed names, and that is the whole point:
/// the timetable's clash check is by identity, a teacher's own timetable falls
/// out of the same rows, and a teacher who changes their name does not
/// suddenly appear twice on the wall chart.
///
/// **Photographs are optional.** A school that photographs nobody sees a tidy
/// list of initials; one that photographs half its staff sees a mix that still
/// reads as a list. The fallback is never a bundled silhouette.
///
/// This is not the same screen as Staff — that one is `PosStaffScreen`, which
/// is about who can sign in. A teacher is not necessarily a user of the
/// software, and a bursar who signs in is not a teacher.
class TeachersScreen extends StatefulWidget {
  const TeachersScreen({super.key});

  @override
  State<TeachersScreen> createState() => _TeachersScreenState();
}

class _TeachersScreenState extends State<TeachersScreen> {
  final _db = SecondaryDatabase.instance;

  List<Map<String, Object?>> _teachers = const [];
  Map<int, int> _load = const {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final teachers = await _db.teachers();

    // How many periods a week each one is carrying. A head teacher drafting a
    // timetable is really asking this question, so the answer sits on the
    // card rather than being counted off the grid by hand.
    final load = <int, int>{};
    for (final teacher in teachers) {
      final id = teacher['id'] as int;
      load[id] = (await _db.timetableForTeacher(id)).length;
    }

    if (!mounted) return;
    setState(() {
      _teachers = teachers;
      _load = load;
      _loading = false;
    });
  }

  Future<void> _add() async {
    final name = TextEditingController();
    final phone = TextEditingController();
    String? error;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: 'Add a teacher',
          icon: Icons.person_add_alt,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GlassInputField(controller: name, labelText: 'Name'),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              GlassInputField(
                controller: phone,
                labelText: 'Phone',
                hintText: 'Optional',
                keyboardType: TextInputType.phone,
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Text(
                'A photograph can be added afterwards, and never has to be.',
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
              label: 'Add',
              primary: true,
              onPressed: () async {
                try {
                  await _db.addTeacher(name.text, phone: phone.text);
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

    name.dispose();
    phone.dispose();
    if (ok == true) await _refresh();
  }

  Future<void> _setPhoto(Map<String, Object?> teacher) async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.image);
    final path = picked?.files.single.path;
    if (path == null) return;
    final stored = await PhotoStore.import(
      sourcePath: path,
      basename: 'teacher_${teacher['id']}',
    );
    if (stored == null) {
      _say('Could not read that file.');
      return;
    }
    await _db.setTeacherPhoto(teacher['id'] as int, stored);
    await _refresh();
  }

  Future<void> _clearPhoto(Map<String, Object?> teacher) async {
    await PhotoStore.removeFor('teacher_${teacher['id']}');
    await _db.setTeacherPhoto(teacher['id'] as int, null);
    await _refresh();
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final withPhotos = _teachers
        .where((t) => ((t['photo_path'] ?? '') as String).isNotEmpty)
        .length;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.co_present_outlined,
        title: 'Teachers',
        pill: _loading
            ? null
            : '${_teachers.length} on the staff'
                  '${withPhotos == 0 ? '' : ', $withPhotos with a photo'}',
        actions: [
          GlassActionButton(
            icon: Icons.person_add_alt,
            label: 'Add teacher',
            onPressed: _add,
          ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _teachers.isEmpty
          ? const GlassEmptyState(
              icon: Icons.co_present_outlined,
              title: 'No teachers yet',
              subtitle:
                  'Add them here first — the timetable assigns lessons to '
                  'teachers by name, and checks for clashes by identity.',
            )
          : ListView.builder(
              itemCount: _teachers.length,
              itemBuilder: (context, i) {
                final teacher = _teachers[i];
                final id = teacher['id'] as int;
                final name = (teacher['name'] ?? '') as String;
                final photo = (teacher['photo_path'] ?? '') as String;
                final phone = (teacher['phone'] ?? '') as String;
                final periods = _load[id] ?? 0;

                return GlassListCard(
                  leading: PersonPhoto(
                    name: name,
                    photoPath: photo.isEmpty ? null : photo,
                    size: 50,
                  ),
                  title: name,
                  subtitle: [
                    if (phone.isNotEmpty) phone,
                    periods == 0
                        ? 'no lessons timetabled'
                        : '$periods period${periods == 1 ? '' : 's'} a week',
                  ].join('  ·  '),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: photo.isEmpty
                            ? 'Add a photo'
                            : 'Replace the photo',
                        icon: const Icon(Icons.photo_camera_outlined),
                        onPressed: () => _setPhoto(teacher),
                      ),
                      if (photo.isNotEmpty)
                        IconButton(
                          tooltip: 'Remove the photo',
                          icon: const Icon(Icons.hide_image_outlined),
                          onPressed: () => _clearPhoto(teacher),
                        ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
