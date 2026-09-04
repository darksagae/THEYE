import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theye_pos/theye_pos.dart';

/// The fallback, which is the part that runs on every row of every list.
///
/// A picture is optional everywhere, so the *absence* of one is the normal
/// case, not the edge case -- and a shelf of identical grey placeholders is
/// what this exists to avoid.
void main() {
  group('initials', () {
    test('two words give two letters', () {
      expect(PictureTile.initialsOf('Nile Special'), 'NS');
      expect(PictureTile.initialsOf('bag of maize'), 'BO');
    });

    test('one word gives its first two letters, not one', () {
      // A column of single letters is nearly as useless as a column of
      // identical icons.
      expect(PictureTile.initialsOf('Paracetamol'), 'PA');
    });

    test('a one-letter name does not crash', () {
      expect(PictureTile.initialsOf('X'), 'X');
    });

    test('untidy spacing is handled, because typed data is untidy', () {
      expect(PictureTile.initialsOf('  Nile   Special  '), 'NS');
    });

    test('an empty name gives a question mark rather than throwing', () {
      expect(PictureTile.initialsOf(''), '?');
      expect(PictureTile.initialsOf('   '), '?');
    });
  });

  group('the picture itself', () {
    late Directory tmp;

    setUp(() => tmp = Directory.systemTemp.createTempSync('pic_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    testWidgets('a real picture is shown', (tester) async {
      // A 1x1 png, so the widget has something it can actually decode.
      final file = File('${tmp.path}/x.png')
        ..writeAsBytesSync(_onePixelPng);
      await tester.pumpWidget(
        MaterialApp(home: PictureTile(name: 'Nile Special', path: file.path)),
      );
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('NS'), findsNothing);
    });

    testWidgets('a path that no longer resolves falls back to initials',
        (tester) async {
      // Not hypothetical: a file deleted outside the app, a machine
      // re-imaged, a database restored somewhere new. A broken-image glyph
      // down a whole list looks like the product is broken.
      await tester.pumpWidget(
        MaterialApp(
          home: PictureTile(
            name: 'Nile Special',
            path: '${tmp.path}/gone.png',
          ),
        ),
      );
      expect(find.text('NS'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('no path at all shows initials', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: PictureTile(name: 'Paracetamol')),
      );
      expect(find.text('PA'), findsOneWidget);
    });
  });
}

/// The smallest valid PNG: one transparent pixel.
final _onePixelPng = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
];
