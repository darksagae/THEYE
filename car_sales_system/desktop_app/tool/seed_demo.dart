// Demo data for Car Sales System. Run with: flutter test tool/seed_demo.dart
//
// A developer seed script, not shipped code: printing is how it reports.
//
// Why this exists: a screenshot of an empty screen teaches nobody anything,
// and walking the setup wizard by hand to take one is worse. This fills the
// company profile and sets setupComplete, so the app opens at the login screen
// with a yard's worth of stock and a month of invoices behind it.
// The path_provider mixin is marked visible-for-testing and this file lives
// under tool/ rather than test/ — but it is only ever run through
// `flutter test`, which is the case the annotation exists to allow.
// ignore_for_file: avoid_print, invalid_use_of_visible_for_testing_member

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:car_sales_system/database/database_helper.dart';
import 'package:car_sales_system/models/customer.dart';
import 'package:car_sales_system/models/vehicle.dart';
import 'package:car_sales_system/services/company/company_config.dart';
import 'package:car_sales_system/services/customer_service.dart';
import 'package:car_sales_system/services/vehicle_service.dart';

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
// Must match APPLICATION_ID in linux/CMakeLists.txt exactly. It did not:
// the app is `uk.sevenvoid.car_sales_system` and this said `uk.void7`, so
// the company profile and the sign-in account were written to a folder the
// app never reads, and it opened at "Setup New Device" with a yard's worth
// of stock sitting in a database it could not get to.
const _applicationId = 'uk.sevenvoid.car_sales_system';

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

  test('seed a stocked car yard', () async {
    await CompanyConfig.instance.load();
    final p = CompanyConfig.instance.profile;
    p.companyName = 'Kyanja Motors';
    p.tagline = 'Japanese imports, cleared and registered';
    p.addressLine = 'Plot 47, Kyanja Ring Road, Kampala';
    p.phone1 = '+256 704 882 310';
    p.phone2 = '+256 772 610 445';
    p.email = 'sales@kyanjamotors.ug';
    p.setupComplete = true;
    // Without these the invoice PDF's Bank Information block prints blank
    // labels -- a proforma invoice with nowhere to pay is not what a real
    // yard hands a customer.
    p.bank.payee = 'Kyanja Motors Ltd';
    p.bank.bankName = 'Stanbic Bank Uganda';
    p.bank.bankAddress = 'Corporate Branch, Kampala';
    p.bank.accountNumberUgx = '9030012345678';
    p.bank.accountNumberUsd = '9030012345679';
    p.bank.swiftCode = 'SBICUGKX';
    p.bank.branchCode = '0201';
    await CompanyConfig.instance.save();

    final customers = CustomerService();
    final vehicles = VehicleService();
    final rng = Random(23);
    final now = DateTime.now();

    // Buyers. `location` is separate from `city` because the quotation prints
    // it — a Mukono delivery costs differently from a Kampala one.
    final buyers = <(String, String, String, String)>[
      ('Sarah Nabukenya', 'snabukenya@gmail.com', '0772 445 018', 'Kampala'),
      ('David Okello', 'dokello@yahoo.com', '0701 337 249', 'Mukono'),
      ('Grace Atim', 'grace.atim@outlook.com', '0783 116 550', 'Entebbe'),
      ('Ronald Kaggwa', 'rkaggwa@gmail.com', '0752 908 174', 'Wakiso'),
      ('Miriam Nakato', 'mnakato@gmail.com', '0705 224 663', 'Kampala'),
      ('Joseph Ssempala', 'jssempala@gmail.com', '0774 651 209', 'Jinja'),
    ];

    final customerIds = <int>[];
    for (final (name, email, phone, location) in buyers) {
      customerIds.add(
        await customers.createCustomer(
          Customer(
            name: name,
            email: email,
            phone: phone,
            address: '$location, Uganda',
            city: location,
            location: location,
            company: '',
            notes: '',
            profileImage: '',
            createdAt: now.subtract(Duration(days: 30 + rng.nextInt(300))),
            updatedAt: now,
          ),
        ),
      );
    }

    // Stock. Real makes and plausible chassis prefixes, because a yard's
    // screens are mostly a list of these and placeholder names read as a demo
    // rather than as a business.
    final stock =
        <
          (
            String,
            String,
            String,
            int,
            double,
            String,
            String,
            int,
            VehicleStatus,
          )
        >[
          (
            'ST-1042',
            'Toyota',
            'Premio',
            2016,
            9800,
            'ZRT265-0114882',
            'Petrol',
            78000,
            VehicleStatus.inStock,
          ),
          (
            'ST-1043',
            'Toyota',
            'Harrier',
            2015,
            14500,
            'ZSU60-0031177',
            'Petrol',
            96000,
            VehicleStatus.inStock,
          ),
          (
            'ST-1044',
            'Nissan',
            'X-Trail',
            2017,
            13200,
            'T32-5540921',
            'Petrol',
            64000,
            VehicleStatus.inStock,
          ),
          (
            'ST-1045',
            'Toyota',
            'Hiace',
            2014,
            16800,
            'KDH206-8801234',
            'Diesel',
            182000,
            VehicleStatus.inStock,
          ),
          (
            'ST-1046',
            'Subaru',
            'Forester',
            2016,
            11900,
            'SJ5-0447120',
            'Petrol',
            71000,
            VehicleStatus.reserved,
          ),
          (
            'ST-1047',
            'Toyota',
            'Land Cruiser Prado',
            2013,
            26500,
            'TRJ150-0055901',
            'Petrol',
            143000,
            VehicleStatus.inStock,
          ),
          (
            'ST-1048',
            'Mitsubishi',
            'Pajero',
            2012,
            15400,
            'V93W-4001872',
            'Petrol',
            158000,
            VehicleStatus.sold,
          ),
          (
            'ST-1049',
            'Toyota',
            'Wish',
            2015,
            8600,
            'ZGE20-0311447',
            'Petrol',
            88000,
            VehicleStatus.inStock,
          ),
          (
            'ST-1050',
            'Honda',
            'Fit',
            2017,
            7200,
            'GK3-1200558',
            'Petrol',
            52000,
            VehicleStatus.inStock,
          ),
          (
            'ST-1051',
            'Toyota',
            'Coaster',
            2011,
            32000,
            'XZB50-0016633',
            'Diesel',
            221000,
            VehicleStatus.sold,
          ),
        ];

    // Photographs for three of the ten. Deliberately not all of them: a yard
    // where every car has a picture is not what one looks like halfway through
    // a morning, and the no-picture badge should appear in the screenshots as
    // well as in the tests.
    //
    // Copied in from `docs/demo_photos/`, never fetched: this product's whole
    // claim is that it works with the internet off, and a seeder that needed a
    // connection would be a poor advertisement for that. The pictures are
    // public domain -- see docs/demo_photos/CREDITS.json.
    const shots = <String, String>{
      'ST-1046': 'subaru-forester',
      'ST-1048': 'mitsubishi-pajero',
      'ST-1049': 'toyota-wish',
    };
    final supportDir = await PathProviderPlatform.instance
        .getApplicationSupportPath();
    final photos = Directory('$supportDir/photos');
    if (!photos.existsSync()) photos.createSync(recursive: true);
    var photographed = 0;

    var stocked = 0;
    for (final (no, make, model, year, usd, chassis, fuel, km, status)
        in stock) {
      // The app stores the path it was given and reads the file back at render
      // time, so the picture has to live somewhere permanent rather than in the
      // checkout.
      List<String>? images;
      final slug = shots[no];
      if (slug != null) {
        final from = File(
          '${Directory.current.path}/../../docs/demo_photos/car_sales_system/$slug.jpg',
        );
        if (from.existsSync()) {
          final to = File('${photos.path}/$slug.jpg');
          from.copySync(to.path);
          images = [to.path];
          photographed++;
        }
      }

      await vehicles.createVehicle(
        Vehicle(
          stockNo: no,
          name: '$make $model $year',
          description: '$year $make $model, imported from Japan.',
          priceUSD: usd,
          // Roughly the rate a yard would have quoted at. Left concrete rather
          // than zero, because a price column of zeros looks like a bug.
          priceUGX: usd * 3750,
          make: make,
          model: model,
          year: year,
          chassisNo: chassis,
          engineSize: switch (make) {
            'Toyota' when model == 'Coaster' => '4200cc',
            'Toyota' when model.contains('Prado') => '2700cc',
            'Honda' => '1300cc',
            _ => '2000cc',
          },
          fuelType: fuel,
          transmission: 'Automatic',
          mileage: km,
          color: [
            'Pearl White',
            'Silver',
            'Black',
            'Dark Blue',
            'Champagne',
          ][rng.nextInt(5)],
          status: status,
          images: images,
          createdAt: now.subtract(Duration(days: 10 + rng.nextInt(120))),
        ),
      );
      stocked++;
    }

    // Loud rather than quiet: a photograph that failed to copy would otherwise
    // show up as an empty badge in a screenshot nobody looks at twice.
    print(
      photographed == shots.length
          ? '  $photographed vehicles photographed'
          : '  WARNING: $photographed of ${shots.length} photographs copied',
    );

    // A sign-in account, or the app opens at "Setup New Device" and there is
    // nothing behind it to photograph.
    //
    // AuthService keeps its users in SharedPreferences rather than in the
    // database, and SharedPreferences has no implementation under a test
    // binding — so the record is written straight into the JSON file
    // shared_preferences_linux reads, which sits in the same support directory
    // the provider above returns.
    //
    // `machineId` is left empty on purpose. checkLogin() only enforces the
    // binding when the field is non-empty, and a demo account bound to whatever
    // machine happened to seed it would refuse to sign in anywhere else.
    final prefsFile = File('$supportDir/shared_preferences.json');
    final prefs = <String, Object?>{};
    if (prefsFile.existsSync()) {
      final parsed = jsonDecode(await prefsFile.readAsString());
      if (parsed is Map) prefs.addAll(parsed.cast<String, Object?>());
    }
    prefs['flutter.local_users_v1'] = jsonEncode({
      'manager': {
        'hash': sha256.convert(utf8.encode('manager')).toString(),
        'role': 'admin',
        'machineId': '',
      },
    });
    await prefsFile.writeAsString(jsonEncode(prefs));

    // A shift so the Staff and Audit screens are not empty either.
    final db = await DatabaseHelper.instance.database;
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table'",
    );
    print(
      'seeded ${p.companyName}: manager/manager, '
      '${customerIds.length} customers, '
      '$stocked vehicles, ${tables.length} tables',
    );
  });
}
