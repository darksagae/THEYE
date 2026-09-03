import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:control_core/control_core.dart';

/// The yard's control centre.
///
/// Offloading and Onloading are not tables: they are `trucks` split by its
/// `kind` column, which is why the portal serves them under their own names.
///
/// There is no Books tab and no takings tile. This product keeps no journal
/// and no chart of accounts — the yard weighs and records, and the money is
/// settled elsewhere.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  static final _kg = NumberFormat('#,##0.#');
  static final _count = NumberFormat('#,##0');

  @override
  Widget build(BuildContext context) {
    return ControlHome(
      rebuild: (_) => const HomeScreen(),
      tabs: const [
        ('Dashboard', Icons.dashboard, ''),
        ('Offloading', Icons.download, '/api/control/offloading'),
        ('Onloading', Icons.upload, '/api/control/onloading'),
        ('Trucks', Icons.local_shipping, '/api/control/trucks'),
        ('Audit Ledger', Icons.fact_check, '/api/control/audit'),
      ],
      tiles: (s) => [
        if (s.containsKey('trucksToday'))
          ControlTile('Trucks today', _count.format(s['trucksToday'] ?? 0),
            Icons.today),
        if (s.containsKey('openTrucks'))
          ControlTile('Still open', _count.format(s['openTrucks'] ?? 0),
            Icons.pending_actions),
        if (s.containsKey('kgOffloadedToday'))
          ControlTile('Offloaded today',
            '${_kg.format(s['kgOffloadedToday'] ?? 0)} kg', Icons.download),
        if (s.containsKey('kgOnloadedToday'))
          ControlTile('Onloaded today',
            '${_kg.format(s['kgOnloadedToday'] ?? 0)} kg', Icons.upload),
      ],
    );
  }
}
