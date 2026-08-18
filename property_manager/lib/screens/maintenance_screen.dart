import 'package:flutter/material.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/property_manager_database.dart';

class MaintenanceScreen extends StatefulWidget {
  const MaintenanceScreen({super.key});

  @override
  State<MaintenanceScreen> createState() => _MaintenanceScreenState();
}

class _MaintenanceScreenState extends State<MaintenanceScreen> {
  final _db = PropertyDatabase.instance;

  List<Map<String, Object?>> _tickets = const [];
  bool _openOnly = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final tickets = await _db.tickets(openOnly: _openOnly);
    if (!mounted) return;
    setState(() {
      _tickets = tickets;
      _loading = false;
    });
  }

  Future<void> _advance(Map<String, Object?> t) async {
    // open -> in_progress -> done. One tap moves it along, which is what a
    // caretaker with a phone in one hand actually needs.
    final next = switch (t['status'] as String) {
      'open' => 'in_progress',
      'in_progress' => 'done',
      _ => 'done',
    };
    await _db.setTicketStatus(t['id'] as int, next);
    final d = await _db.db;
    await PosCoreSchema.audit(
      d,
      operator: Session.instance.username,
      action: 'maintenance-$next',
      details: (t['summary'] ?? '') as String,
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.build,
        title: 'Maintenance',
        pill: _loading ? null : '${_tickets.length}',
        actions: [
          GlassActionButton(
            icon: _openOnly ? Icons.filter_alt : Icons.filter_alt_off,
            label: _openOnly ? 'Showing open' : 'Showing all',
            onPressed: () {
              setState(() => _openOnly = !_openOnly);
              _load();
            },
          ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _tickets.isEmpty
          ? const GlassEmptyState(
              icon: Icons.build_outlined,
              title: 'Nothing outstanding',
              subtitle: 'Tickets raised against a unit show up here.',
            )
          : ListView.builder(
              itemCount: _tickets.length,
              itemBuilder: (context, i) {
                final t = _tickets[i];
                return GlassListCard(
                  title: (t['summary'] ?? '') as String,
                  subtitle: '${t['property']} · ${t['unit']}',
                  chips: [
                    GlassChip(
                      label: (t['priority'] ?? '') as String,
                      // Urgent has to be findable at a glance in a long list.
                      color: switch (t['priority'] as String) {
                        'urgent' => GlassLiquidTheme.error,
                        'normal' => GlassLiquidTheme.accentBlue,
                        _ => GlassLiquidTheme.textTertiary,
                      },
                    ),
                  ],
                  onTap: () => _advance(t),
                  trailing: Text((t['status'] ?? '') as String),
                );
              },
            ),
    );
  }
}
