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
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final members = await _db.members(query: _query);
    if (!mounted) return;
    setState(() {
      _members = members;
      _loading = false;
    });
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
        pill: _loading ? null : '${_members.length}',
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
              columns: const ['No.', 'Name', 'Phone', 'Expires'],
              rows: [
                for (final m in _members)
                  [
                    Text((m['member_no'] ?? '') as String),
                    Text((m['name'] ?? '') as String),
                    Text((m['phone'] ?? '') as String),
                    Text(
                      m['expires_on'] == null
                          ? 'never subscribed'
                          : fmt.format(
                              DateTime.parse(m['expires_on'] as String),
                            ),
                    ),
                  ],
              ],
            ),
    );
  }
}
