import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/membership_manager_database.dart';

/// Who is about to lapse. The chase list.
class RenewalsScreen extends StatefulWidget {
  const RenewalsScreen({super.key});

  @override
  State<RenewalsScreen> createState() => _RenewalsScreenState();
}

class _RenewalsScreenState extends State<RenewalsScreen> {
  final _db = MembershipDatabase.instance;

  List<Map<String, Object?>> _rows = const [];
  int _days = 7;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await _db.expiringSoon(days: _days);
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('d MMM yyyy');
    final today = DateTime.now();

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.notifications_active,
        title: 'Renewals',
        pill: _loading ? null : '${_rows.length}',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GlassSegmented<int>(
            selected: _days,
            options: const [
              (7, 'Next 7 days', null),
              (30, 'Next 30 days', null),
              (0, 'Already lapsed', null),
            ],
            onChanged: (v) {
              setState(() => _days = v);
              _load();
            },
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _rows.isEmpty
                ? const GlassEmptyState(
                    icon: Icons.check_circle_outline,
                    title: 'Nobody to chase',
                    subtitle: 'Everyone in this window is paid up.',
                  )
                : ListView.builder(
                    itemCount: _rows.length,
                    itemBuilder: (context, i) {
                      final r = _rows[i];
                      final expires = DateTime.parse(
                        r['expires_on'] as String,
                      );
                      final lapsed = expires.isBefore(today);
                      return GlassListCard(
                        title: (r['name'] ?? '') as String,
                        subtitle:
                            '${r['member_no']}'
                            '${(r['phone'] as String?)?.isNotEmpty == true ? ' · ${r['phone']}' : ''}'
                            ' · ${lapsed ? 'lapsed' : 'expires'} ${fmt.format(expires)}',
                        chips: [
                          GlassChip(
                            label: lapsed ? 'lapsed' : 'due',
                            color: lapsed
                                ? GlassLiquidTheme.warning
                                : GlassLiquidTheme.accentBlue,
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
