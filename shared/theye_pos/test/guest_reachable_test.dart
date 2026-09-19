import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// That guest mode can be reached, and only where it is safe to reach it.
///
/// Guest mode was written, tested and callable by nothing for its whole life.
/// These read the source, because that is the only thing that can see a
/// feature nobody calls.
void main() {
  /// Products with their own login screen, `Session` and `PosConfig` — the
  /// ones that cannot take `PosLoginScreen` and so had to be wired by hand.
  const wired = ['pharma_pos', 'agri_pos', 'supermarket_pos'];

  /// The two that keep their own database helper rather than taking
  /// `TheyeStorage`, and so redirect a guest by calling
  /// `GuestSession.scratchDatabaseFile` themselves. Same safety, reached a
  /// different way -- which is why the check below looks for either.
  const ownRedirect = ['produce_system', 'car_sales_system'];

  String read(String path) => File('../../$path').readAsStringSync();

  group('the door is offered where it works', () {
    for (final product in wired) {
      test('$product offers it, gated on being linked', () {
        final src = read('$product/lib/screens/login_screen.dart');
        expect(src, contains('_signInAsVisitor'));
        expect(src, contains('showGuestSignIn'));
        expect(src, contains("I'm a visitor"));
        // A machine that has never been linked has nowhere to check a
        // visitor's password.
        expect(src, contains('PosConfig.instance.profile.usesCloud'));
      });

      test('$product passes its own portal, not this package\'s', () {
        // The whole reason `portalUrl` is a parameter: these products keep
        // their own PosConfig and leave theye_pos's unset, so reading the
        // shared global would answer "not linked" on a linked machine.
        final src = read('$product/lib/screens/login_screen.dart');
        expect(
          src,
          contains('portalUrl: PosConfig.instance.profile.portalUrl'),
        );
      });

      test('$product ends the guest session when it signs out', () {
        // Without this the scratch path stays active and the next person to
        // sign in opens the visitor's database.
        final src = read('$product/lib/screens/home_screen.dart');
        expect(src, contains('GuestSession.end()'));
      });

      test('$product opens its database through TheyeStorage', () {
        // The redirection guest mode depends on. If this ever stops being
        // true, the button above becomes actively dangerous.
        final db = read('$product/lib/db/pos_database.dart');
        expect(db, contains('TheyeStorage.databaseFile'));
      });
    }
  });

  /// A product's Dart sources. Car sales keeps its app a level down, under
  /// desktop_app, where the others put lib at the top.
  List<File> sources(String product) {
    final root = [
      Directory('../../$product/lib'),
      Directory('../../$product/desktop_app/lib'),
    ].firstWhere((d) => d.existsSync());
    return root
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
  }

  group('and never opens the owner\'s books to reach it', () {
    // This used to be a list of products forbidden from offering guest mode,
    // on the grounds that their database path was built directly and so
    // never redirected. Both have since grown that redirect, and car sales
    // has been wired to offer the door -- but the list was not updated, so
    // the suite failed on a product that had done nothing wrong.
    //
    // The list has been replaced by the rule it was standing in for, applied
    // to every product rather than a chosen few: whoever offers the door
    // must send a guest's writes somewhere other than the owner's file, and
    // must let go of the guest afterwards. A product that does not offer it
    // has nothing to prove, so nothing goes stale when the next one is
    // wired.
    for (final product in [...wired, ...ownRedirect]) {
      test('$product, if it offers the door, is safe to walk through', () {
        final lib = sources(product);
        final offersDoor = lib.any(
          (f) => f.readAsStringSync().contains('showGuestSignIn'),
        );
        if (!offersDoor) return;

        // Either route is fine -- TheyeStorage for the products that take
        // it, a direct scratch path for the two that keep their own
        // database helper. What is not fine is offering the door with
        // neither.
        expect(
          lib.any((f) {
            final src = f.readAsStringSync();
            return src.contains('TheyeStorage.databaseFile') ||
                src.contains('GuestSession.scratchDatabaseFile');
          }),
          isTrue,
          reason:
              "$product offers guest mode but sends a guest's writes nowhere "
              "other than the owner's file -- a visitor would open the "
              "owner's records",
        );

        // Without this the scratch path stays active and the next person to
        // sign in opens the visitor's database.
        expect(
          lib.any((f) => f.readAsStringSync().contains('GuestSession.end()')),
          isTrue,
          reason: '$product opens a guest session it never ends',
        );
      });
    }
  });
}
