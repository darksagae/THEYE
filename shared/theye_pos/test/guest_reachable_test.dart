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

  /// The two that must **not** offer it yet. Their database path is built
  /// directly rather than through `TheyeStorage`, so the scratch redirection
  /// never happens: a visitor would open the owner's records and pull a
  /// stranger's rows into them. The button is the easy part; the safety is
  /// the reason it is absent.
  const unsafe = ['produce_system', 'car_sales_system'];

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
        expect(src, contains('portalUrl: PosConfig.instance.profile.portalUrl'));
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

  group('and withheld where it would open the owner\'s books', () {
    for (final product in unsafe) {
      test('$product does not offer it', () {
        final screens = Directory('../../$product')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'));
        for (final f in screens) {
          expect(f.readAsStringSync(), isNot(contains('showGuestSignIn')),
              reason: '${f.path} offers guest mode, but this product does not '
                  'route its database through TheyeStorage — a visitor would '
                  "open the owner's records");
        }
      });
    }
  });

  test('the portal is an argument, so neither family reads a global', () {
    final src = File('lib/src/guest_sign_in.dart').readAsStringSync();
    expect(src, contains('required String portalUrl'));

    // Comments are stripped first. The doc on `begin` explains this exact
    // trap by naming `PosConfig.instance.profile.portalUrl`, and a test that
    // matched raw text would fail on the explanation rather than the defect.
    final code = src
        .split('\n')
        .where((l) => !l.trimLeft().startsWith('//'))
        .join('\n');
    expect(code, isNot(contains('PosConfig.instance')),
        reason: 'reading this package\'s PosConfig breaks the five products '
            'that keep their own');
  });
}
