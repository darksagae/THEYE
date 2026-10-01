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
  await config.importLoginImage(
    '../docs/demo_photos/membership_manager/login.jpg',
  );

  final rng = Random(23);
  final monthly = await db.addPlan('Monthly', 120000, 30);
  final quarterly = await db.addPlan('Quarterly', 320000, 90);
  final annual = await db.addPlan('Annual', 1100000, 365);
  final plans = [monthly, monthly, quarterly, annual];

  const names = ['Ada Byron','Grace Hopper','Moses Kato','Sarah Nakato','Peter Odongo',
    'Miriam Achan','Joel Sserunjogi','Ruth Nabwire','Ken Obonyo','Diana Amuge','Paul Wafula',
    'Esther Nalubega','Ivan Mukasa','Brenda Atim','Tom Lubega','Faith Nansubuga',
    'Ronald Ojok','Sylvia Nakimuli','Gerald Tumusiime','Betty Akello'];

  final members = <int>[];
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
    members.add(id);
  }

  // A visit history, so the Retention screen has something to read. check_ins
  // is the only input it has, and a demo with one check-in per member shows
  // nothing at all.
  //
  // Three shapes on purpose: regulars who are still coming, regulars who have
  // stopped (the ones the report exists to find), and people who were never
  // regular (the ones it must leave alone).
  //
  // Keyed on the same i % 4 the plan dates use, so the members who have gone
  // quiet are the ones still paid up. At-risk deliberately excludes anyone
  // lapsed — they are a renewal problem and already on that list.
  final now = DateTime.now();
  for (final (i, id) in members.indexed) {
    final (count, every, endingDaysAgo) = switch (i % 4) {
      0 => (8, 5, 4),     // ordinary, lapsing soon
      1 => (3, 30, 26),   // never a regular, and long lapsed anyway
      2 => (14, 3, 32),   // paid up, was a regular, has gone quiet
      _ => (14, 3, 1),    // paid up and still coming
    };
    for (var v = 0; v < count; v++) {
      await (await db.db).insert('check_ins', {
        'member_id': id,
        'at': now
            .subtract(Duration(days: endingDaysAgo + v * every))
            .toIso8601String(),
        'allowed': 1,
      });
    }
  }

  // A couple of live holds, so the pause column and the hold list are not
  // both empty on a first look.
  // Taken from the still-coming group, so a hold does not silently empty the
  // at-risk list the screen above is meant to show.
  for (final id in [members[3], members[7]]) {
    await db.holdMembership(
      memberId: id,
      startedOn: now.subtract(const Duration(days: 5)),
      endsOn: now.add(const Duration(days: 23)),
      reason: 'Travelling',
    );
  }

  final atRisk = await db.atRiskMembers();
  print(
    'Membership seeded: ${names.length} members, '
    '${atRisk.length} at risk, 2 on hold.',
  );
  await db.close();
}
