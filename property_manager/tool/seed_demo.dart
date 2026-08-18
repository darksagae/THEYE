// Demo data for Property Management. See school_manager/tool/seed_demo.dart.
// Run with: flutter test tool/seed_demo.dart
// A developer seed script, not shipped code: printing is how it reports.
// ignore_for_file: avoid_print

import 'dart:math';

import 'package:property_manager/db/property_manager_database.dart';
import 'package:theye_pos/theye_pos.dart';

Future<void> main() async {
  TheyeStorage.configure('PropertyManager');
  PropertyDatabase.initialiseFactory();
  final db = PropertyDatabase.instance;
  Ledger.configure(database: () => db.db, vatRate: () => PosConfig.instance.profile.vatRate);

  final config = PosConfig.instance;
  await config.load();
  config.profile
    ..companyName = 'Bugolobi Estates'
    ..phonePrimary = '0782445566'
    ..address = 'Plot 9, Bugolobi, Kampala'
    ..currency = 'UGX'
    ..vatRate = 0
    ..setupComplete = true;
  await config.save();

  final rng = Random(11);
  const tenantNames = ['Ada Byron','Grace Hopper','Moses Kato','Sarah Nakato','Peter Odongo',
    'Miriam Achan','Joel Sserunjogi','Ruth Nabwire','Ken Obonyo','Diana Amuge','Paul Wafula',
    'Esther Nalubega'];

  final blocks = {
    'Bugolobi Heights': ['A1','A2','A3','A4','B1','B2','B3'],
    'Kira Court': ['G1','G2','G3','G4','G5'],
  };

  var t = 0;
  for (final entry in blocks.entries) {
    final propertyId = await db.addProperty(entry.key, address: 'Kampala');
    for (final label in entry.value) {
      final rent = 700000.0 + rng.nextInt(6) * 100000;
      final unitId = await db.addUnit(propertyId, label, rent);

      // Leave a couple vacant, so the occupancy figure is not a flat 100%.
      if (rng.nextInt(6) == 0) continue;

      final tenantId = await db.addTenant(
        tenantNames[t++ % tenantNames.length],
        phone: '07${rng.nextInt(90000000) + 10000000}',
      );
      final leaseId = await db.startLease(
        unitId: unitId, tenantId: tenantId, rent: rent,
      );

      // Raise the last three months, and let tenants pay varying amounts, so
      // arrears look like a real ledger rather than all-paid or all-owing.
      final now = DateTime.now();
      for (var back = 2; back >= 0; back--) {
        final m = DateTime(now.year, now.month - back);
        await db.raiseRent(leaseId, '${m.year}-${m.month.toString().padLeft(2, '0')}');
      }
      final owed = await db.chargedOn(leaseId);
      final roll = rng.nextInt(10);
      if (roll > 1) {
        final pay = roll >= 7 ? owed : owed * (0.3 + rng.nextDouble() * 0.5);
        await db.takeRent(
          leaseId: leaseId,
          amount: (pay / 1000).roundToDouble() * 1000,
          method: ['cash','mobile','bank'][rng.nextInt(3)],
          operator: 'manager',
        );
      }

      if (rng.nextInt(5) == 0) {
        await db.raiseTicket(
          unitId: unitId,
          summary: ['Burst pipe under the sink','Repaint the hallway',
                    'Front door lock sticking','No hot water'][rng.nextInt(4)],
          priority: ['low','normal','urgent'][rng.nextInt(3)],
        );
      }
    }
  }
  final leases = await db.activeLeases();
  print('Property seeded: ${leases.length} active leases.');
  await db.close();
}
