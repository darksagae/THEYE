import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/membership_manager_database.dart';

class MembersScreen extends StatefulWidget {
  const MembersScreen({super.key});

  @override
  State<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<MembersScreen> {
  final _db = MembershipDatabase.instance;

  List<Map<String, Object?>> _members = const [];

  /// member id -> their live hold, so the table can say who is paused without
  /// a query per row.
  Map<int, Map<String, Object?>> _holds = {};

  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  // --------------------------------------------------------------- photographs

  /// Puts a photograph on a member.
  ///
  /// The file is copied into the club's own folder rather than referenced
  /// where it was picked from: a path into somebody's Downloads stops working
  /// the moment the file is tidied away, and a desk full of broken images is
  /// worse than one with none.
  Future<void> _setPhoto(Map<String, Object?> member) async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.image);
    final path = picked?.files.single.path;
    if (path == null) return;

    final id = member['id'] as int;
    final stored = await PhotoStore.import(
      sourcePath: path,
      basename: 'member_$id',
    );
    if (stored == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not read that file.')),
        );
      }
      return;
    }
    await _db.setMemberPhoto(id, stored);
    await _load();
  }

  Future<void> _clearPhoto(Map<String, Object?> member) async {
    final id = member['id'] as int;
    await _db.setMemberPhoto(id, null);
    await PhotoStore.removeFor('member_$id');
    await _load();
  }

  Future<void> _load() async {
    final members = await _db.members(query: _query);
    final holds = await _db.holds();
    if (!mounted) return;
    setState(() {
      _members = members;
      _holds = {for (final h in holds) h['member_id'] as int: h};
      _loading = false;
    });
  }

  /// Freeze. The most-requested membership operation, and the one this desk
  /// could not do at all — the only move was to cancel and re-sell, which
  /// loses the member's history and usually the member.
  Future<void> _hold(Map<String, Object?> member) async {
    final today = DateTime.now();
    var weeks = 4;
    final reason = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: 'Pause ${member['name']}',
          icon: Icons.pause_circle_outline,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'For how long?',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              GlassSegmented<int>(
                selected: weeks,
                options: const [
                  (2, '2 weeks', null),
                  (4, '1 month', null),
                  (8, '2 months', null),
                  (12, '3 months', null),
                ],
                onChanged: (v) => setInner(() => weeks = v),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              GlassInputField(
                controller: reason,
                labelText: 'Reason',
                hintText: 'Travelling, injured, ...',
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Text(
                'Back on '
                '${DateFormat('d MMM yyyy').format(today.add(Duration(days: weeks * 7)))}. '
                'Their expiry moves out by the days actually paused, so coming '
                'back early costs them nothing and gives them nothing.',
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
              label: 'Pause',
              primary: true,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
    );
    final why = reason.text;
    reason.dispose();
    if (ok != true) return;

    try {
      await _db.holdMembership(
        memberId: member['id'] as int,
        startedOn: today,
        endsOn: today.add(Duration(days: weeks * 7)),
        reason: why,
      );
      final d = await _db.db;
      await PosCoreSchema.audit(
        d,
        operator: Session.instance.username,
        action: 'membership-held',
        details: '${member['name']}, $weeks weeks',
      );
      await _load();
    } on ArgumentError catch (e) {
      _say(e.message.toString());
    }
  }

  Future<void> _lift(Map<String, Object?> hold, String name) async {
    try {
      final days = await _db.liftHold(
        holdId: hold['id'] as int,
        operator: Session.instance.username,
      );
      await _load();
      _say('$name is back. Expiry moved out by $days days.');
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

  Future<void> _add() async {
    final no = TextEditingController();
    final name = TextEditingController();
    final phone = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: 'Add member',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlassInputField(controller: no, labelText: 'Member number'),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            GlassInputField(controller: name, labelText: 'Full name'),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            GlassInputField(controller: phone, labelText: 'Phone'),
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
    if (ok != true) return;

    try {
      await _db.addMember(
        memberNo: no.text,
        name: name.text,
        phone: phone.text,
      );
      final d = await _db.db;
      await PosCoreSchema.audit(
        d,
        operator: Session.instance.username,
        action: 'add-member',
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
    final fmt = DateFormat('d MMM yyyy');

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.badge,
        title: 'Members',
        pill: _loading
            ? null
            : _holds.isEmpty
            ? '${_members.length}'
            : '${_members.length}  \u00b7  ${_holds.length} paused',
        actions: [
          GlassActionButton(icon: Icons.add, label: 'Add', onPressed: _add),
        ],
      ),
      search: GlassSearchBar(
        hintText: 'Search members',
        onChanged: (q) {
          _query = q;
          _load();
        },
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _members.isEmpty
          ? const GlassEmptyState(
              icon: Icons.badge_outlined,
              title: 'No members yet',
            )
          : GlassDataTable(
              columns: const ['No.', 'Name', 'Phone', 'Expires', 'Status', ''],
              rows: [for (final m in _members) _row(m, fmt)],
            ),
    );
  }

  List<Widget> _row(Map<String, Object?> m, DateFormat fmt) {
    final hold = _holds[m['id'] as int];
    final name = (m['name'] ?? '') as String;
    return [
      Text((m['member_no'] ?? '') as String),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // The photograph if there is one, the member's initials if not.
          // Optional throughout: a club that photographs nobody sees the same
          // list it has now.
          PictureTile(name: name, path: m['photo_path'] as String?, size: 34),
          const SizedBox(width: GlassLiquidTheme.spacingSmall),
          Text(name),
        ],
      ),
      Text((m['phone'] ?? '') as String),
      Text(
        m['expires_on'] == null
            ? 'never subscribed'
            : fmt.format(DateTime.parse(m['expires_on'] as String)),
      ),
      hold == null
          ? const Text('active')
          : GlassChip(
              label:
                  'paused to '
                  '${fmt.format(DateTime.parse(hold['ends_on'] as String))}',
              color: GlassLiquidTheme.accentOrange,
            ),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: m['photo_path'] == null
                ? 'Add photograph'
                : 'Change photograph',
            icon: Icon(
              m['photo_path'] == null
                  ? Icons.add_a_photo_outlined
                  : Icons.photo_camera_outlined,
              size: 17,
              color: GlassLiquidTheme.textSecondary,
            ),
            onPressed: () => _setPhoto(m),
          ),
          if (m['photo_path'] != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Remove photograph',
              icon: Icon(
                Icons.hide_image_outlined,
                size: 17,
                color: GlassLiquidTheme.textSecondary,
              ),
              onPressed: () => _clearPhoto(m),
            ),
          hold == null
              ? GlassActionButton(
                  icon: Icons.pause_circle_outline,
                  label: 'Pause',
                  onPressed: () => _hold(m),
                )
              : GlassActionButton(
                  icon: Icons.play_circle_outline,
                  label: 'Resume',
                  onPressed: () => _lift(hold, name),
                ),
        ],
      ),
    ];
  }
}
