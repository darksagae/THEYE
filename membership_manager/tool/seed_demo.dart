// Demo data for Membership Management. Run with: flutter test tool/seed_demo.dart
// A developer seed script, not shipped code: printing is how it reports.
// ignore_for_file: avoid_print

import 'dart:math';

import 'package:membership_manager/db/membership_manager_database.dart';
import 'package:theye_pos/theye_pos.dart';

Future<void> main() async {
  TheyeStorage.configure('MembershipManager');
  MembershipDatabase.initialiseFactory();
  final db = MembershipDatabase.instance;
  Ledger.configure(database: () => db.db, vatRate: () => PosConfig.instance.profile.vatRate);

  final config = PosConfig.instance;
  await config.load();
  config.profile
    ..companyName = 'Kololo Fitness Club'
    ..phonePrimary = '0771889900'
    ..address = 'Kololo, Kampala'
    ..currency = 'UGX'
    ..vatRate = 0
    ..setupComplete = true;
  await config.save();

  final rng = Random(23);
  final monthly = await db.addPlan('Monthly', 120000, 30);
  final quarterly = await db.addPlan('Quarterly', 320000, 90);
  final annual = await db.addPlan('Annual', 1100000, 365);
  final plans = [monthly, monthly, quarterly, annual];

  const names = ['Ada Byron','Grace Hopper','Moses Kato','Sarah Nakato','Peter Odongo',
    'Miriam Achan','Joel Sserunjogi','Ruth Nabwire','Ken Obonyo','Diana Amuge','Paul Wafula',
    'Esther Nalubega','Ivan Mukasa','Brenda Atim','Tom Lubega','Faith Nansubuga',
    'Ronald Ojok','Sylvia Nakimuli','Gerald Tumusiime','Betty Akello'];

  for (var i = 0; i < names.length; i++) {
    final id = await db.addMember(
      memberNo: 'KFC-${200 + i}',
      name: names[i],
      phone: '07${rng.nextInt(90000000) + 10000000}',
    );
    // A spread of current, lapsing and long-lapsed, so the renewals list has
    // something in it and the front desk shows both allowed and refused.
    final when = switch (i % 4) {
      0 => DateTime.now().subtract(Duration(days: 20 + rng.nextInt(20))),
      1 => DateTime.now().subtract(Duration(days: 200 + rng.nextInt(60))),
      _ => DateTime.now().subtract(Duration(days: rng.nextInt(15))),
    };
    await db.sellPlan(
      memberId: id,
      planId: plans[rng.nextInt(plans.length)],
      method: ['cash','mobile','bank'][rng.nextInt(3)],
      operator: 'reception',
      on: when,
    );
    if (rng.nextInt(3) != 0) await db.checkIn(id);
  }

  print('Membership seeded: ${names.length} members.');
  await db.close();
}
