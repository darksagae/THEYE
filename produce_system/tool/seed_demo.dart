// Demo data for Produce System. Run with: flutter test tool/seed_demo.dart
//
// A developer seed script, not shipped code: printing is how it reports.
//
// Why this exists: a screenshot of an empty screen teaches nobody anything,
// and walking the setup wizard by hand to take one is worse. A seeder fills
// the company profile and sets setupComplete, so the app opens at the login
// screen with a yard's worth of work behind it.
// The path_provider mixin is marked visible-for-testing and this file lives
// under tool/ rather than test/ — but it is only ever run through
// `flutter test`, which is the case the annotation exists to allow.
// ignore_for_file: avoid_print, invalid_use_of_visible_for_testing_member


import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:produce_system/config/produce_config.dart';
import 'package:produce_system/db/produce_database.dart';

/// This product resolves its paths through path_provider, which has no
/// implementation in a test binding — so the seeder supplies one. Pointed at
/// the real location on purpose: the whole point is to leave a database the
/// app will open afterwards.
///
/// That means reproducing what path_provider_linux answers, not choosing
/// somewhere tidy. It joins the XDG data directory with the GTK application id
/// from `linux/CMakeLists.txt`, so the seed has to land in exactly the same
/// place — anywhere else and the app opens a fresh empty database beside it and
/// nothing appears to have been seeded at all.
const _applicationId = 'uk.sevenvoid.produce_system';

class _RealPathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  @override
  Future<String?> getApplicationSupportPath() async {
    final env = Platform.environment;
    final data = env['XDG_DATA_HOME']?.trim();
    final base = (data == null || data.isEmpty)
        ? '${env['HOME'] ?? Directory.current.path}/.local/share'
        : data;
    final dir = Directory('$base/$_applicationId');
    await dir.create(recursive: true);
    return dir.path;
  }

  @override
  Future<String?> getApplicationDocumentsPath() => getApplicationSupportPath();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  PathProviderPlatform.instance = _RealPathProvider();

  test('seed a working produce yard', () async {
    final p = ProduceConfig.instance.profile;
    p.companyName = 'Kasese Produce Buyers';
    p.addressLine = 'Plot 12, Nyamwamba Road, Kasese';
    p.phone1 = '+256 782 604 117';
    p.email = 'yard@kaseseproduce.ug';
    p.currency = 'UGX';
    p.bagThresholdKg = 150;
    p.payBelowThreshold = 1000;
    p.payAtOrAboveThreshold = 1500;
    p.setupComplete = true;
    // Mirrors what the setup wizard's own upload button does: the config
    // method only copies the file, the caller is the one that records where
    // it landed.
    p.loginImagePath = await ProduceConfig.instance.importLoginImage(
      '../docs/demo_photos/produce_system/login.jpg',
    );
    await ProduceConfig.instance.save();

    final d = await ProduceDatabase.instance.db;
    final rng = Random(19);
    final now = DateTime.now();

    // Real-ish plates, sellers and commodities. Both directions, because the
    // Offloading and Onloading tabs are separate screens reading the same
    // table through `kind` — seeding only one leaves half the app empty.
    final work = <(String, String, String, String, String, double, int)>[
      ('offloading', 'UAX 442K', 'Bwera Farmers Group', 'Kasese Produce Buyers',
          'Maize', 1150, 42),
      ('offloading', 'UBB 019L', 'Mpondwe Cooperative', 'Kasese Produce Buyers',
          'Beans', 2600, 36),
      ('offloading', 'UAP 771C', 'Rukoki Growers', 'Kasese Produce Buyers',
          'Maize', 1180, 55),
      ('offloading', 'UAZ 308M', 'Kisinga Traders', 'Kasese Produce Buyers',
          'Soya', 2200, 28),
      ('onloading', 'UBD 556F', 'Kasese Produce Buyers', 'Mukwano Industries',
          'Maize', 1400, 60),
      ('onloading', 'UAT 123B', 'Kasese Produce Buyers', 'Aponye Uganda',
          'Beans', 3100, 44),
      // Left open on purpose, so the Trucks tab has something in progress
      // rather than a screen of finished work.
      ('offloading', 'UAY 905N', 'Kyarumba Farmers', 'Kasese Produce Buyers',
          'Maize', 1120, 31),
    ];

    var bags = 0;
    var kilos = 0.0;

    for (var i = 0; i < work.length; i++) {
      final (kind, plate, seller, buyer, commodity, price, bagCount) = work[i];
      final open = i == work.length - 1;
      final started = now.subtract(Duration(days: work.length - i, hours: 3));

      final truckId = await d.insert('trucks', {
        'kind': kind,
        'truck_plate': plate,
        'seller': seller,
        'buyer': buyer,
        'commodity': commodity,
        'buying_price_per_kg': price,
        'operator': 'manager',
        'started_at': started.toIso8601String(),
        'registered_at':
            open ? null : started.add(const Duration(hours: 2)).toIso8601String(),
        'status': open ? 'open' : 'registered',
      });

      // Bag weights, in reading order. Spread around the threshold rather than
      // all above or all below it, because the pay rule turns on exactly that
      // and a yard where every bag is on one side of it proves nothing.
      for (var pos = 1; pos <= bagCount; pos++) {
        final kg = 120 + rng.nextDouble() * 60;
        await d.insert('bag_weights', {
          'truck_id': truckId,
          'position': pos,
          'kg': double.parse(kg.toStringAsFixed(1)),
        });
        bags++;
        kilos += kg;
      }

      await ProduceDatabase.instance.audit(
        'manager',
        'truck_open',
        '$kind $plate',
      );
      if (!open) {
        await ProduceDatabase.instance.audit(
          'manager',
          'truck_register',
          '$kind $plate, $bagCount bags',
        );
      }
    }

    print('seeded ${p.companyName}: ${work.length} trucks, $bags bags, '
        '${kilos.toStringAsFixed(0)} kg');
  });
}
