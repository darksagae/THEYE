import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theye_pos/theye_pos.dart';

/// The card the seller taps.
///
/// Its whole reason to exist is that the person taking the order can see what
/// they are selling, so the picture being there is the assertion that matters
/// -- and the initials being there when it is not, because a picture is
/// optional in every one of these products and most shops will start with
/// none at all.
void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('sale_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  Widget wrap(Widget child) =>
      MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 180, height: 200, child: child))));

  testWidgets('the picture is shown, with the name and the price', (tester) async {
    final file = File('${tmp.path}/pilau.png')..writeAsBytesSync(_png);
    await tester.pumpWidget(wrap(SaleTile(
      name: 'Chicken Pilau',
      imagePath: file.path,
      price: 'UGX 12,000',
      onTap: () {},
    )));

    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Chicken Pilau'), findsOneWidget);
    expect(find.text('UGX 12,000'), findsOneWidget);
  });

  testWidgets('no picture falls back to initials, not a blank square',
      (tester) async {
    await tester.pumpWidget(wrap(SaleTile(
      name: 'Chicken Pilau',
      price: 'UGX 12,000',
      onTap: () {},
    )));

    expect(find.byType(Image), findsNothing);
    expect(find.text('CP'), findsOneWidget,
        reason: 'a grid of identical blank squares is worse than no pictures');
  });

  testWidgets('the footnote is shown when there is one', (tester) async {
    await tester.pumpWidget(wrap(SaleTile(
      name: 'Cement 50kg',
      price: 'UGX 38,000',
      footnote: 'OUT OF STOCK',
      onTap: () {},
    )));
    expect(find.text('OUT OF STOCK'), findsOneWidget);
  });

  testWidgets('a disabled tile cannot be sold', (tester) async {
    // An expired drug and an out-of-stock bag of cement are both tiles the
    // till still draws, and neither may be added to a sale by tapping it.
    var taps = 0;
    await tester.pumpWidget(wrap(SaleTile(
      name: 'Paracetamol',
      price: 'UGX 2,000',
      enabled: false,
      onTap: () => taps++,
    )));

    await tester.tap(find.byType(SaleTile));
    await tester.pump();
    expect(taps, 0);
  });

  testWidgets('an enabled tile adds to the sale', (tester) async {
    var taps = 0;
    await tester.pumpWidget(wrap(SaleTile(
      name: 'Paracetamol',
      price: 'UGX 2,000',
      onTap: () => taps++,
    )));

    await tester.tap(find.byType(SaleTile));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('a long name is truncated rather than overflowing the card',
      (tester) async {
    // Real catalogues carry names like this, and an overflow is a yellow-and-
    // black stripe across the till in front of a customer.
    await tester.pumpWidget(wrap(SaleTile(
      name: 'Amoxicillin and Clavulanic Acid 625mg Film Coated Tablets',
      price: 'UGX 18,000',
      onTap: () {},
    )));

    expect(tester.takeException(), isNull);
    final text = tester.widget<Text>(find.text(
        'Amoxicillin and Clavulanic Acid 625mg Film Coated Tablets'));
    expect(text.overflow, TextOverflow.ellipsis);
  });
}

final _png = <int>[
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
