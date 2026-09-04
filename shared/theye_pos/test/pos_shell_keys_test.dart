import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theye_pos/theye_pos.dart';

/// The keyboard layer on the shared shell.
///
/// Two products had this and eleven did not, which is the whole complaint:
/// somebody who learns F-keys on the till gets none of them in the restaurant
/// or the school. `PosShell` is what seven of those eleven already share, so
/// binding the keys here is what makes the shortcut a property of THEYE rather
/// than of two products.
///
/// What is asserted is the part that would silently rot: that the key really
/// changes the screen, that the bar really names it, and that a product can
/// override a key without every other product having to say anything.
void main() {
  Widget shellWith(List<PosTab> tabs, {Map<String, SingleActivator>? keys}) =>
      MaterialApp(
        home: PosShell(
          subtitle: 'Test Product',
          tabs: tabs,
          sectionKeys: keys,
        ),
      );

  final tabs = <PosTab>[
    (label: 'Front Desk', icon: Icons.door_front_door, screen: const Text('FRONT'), managerOnly: false),
    (label: 'Members', icon: Icons.people, screen: const Text('MEMBERS'), managerOnly: false),
    (label: 'Books', icon: Icons.book, screen: const Text('BOOKS'), managerOnly: false),
  ];

  setUp(() => Session.instance.clear());

  testWidgets('a function key moves to its section', (tester) async {
    await tester.pumpWidget(shellWith(tabs));
    expect(find.text('FRONT'), findsOneWidget);

    // F2 is the first section: F1 is Help everywhere, and taking it for a
    // section would cost the one key an operator must always be able to trust.
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pumpAndSettle();
    expect(find.text('MEMBERS'), findsOneWidget);
    expect(find.text('FRONT'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    await tester.pumpAndSettle();
    expect(find.text('BOOKS'), findsOneWidget);
  });

  testWidgets('Ctrl+digit picks the nth section', (tester) async {
    // For anyone who counts down the sidebar rather than remembering which
    // report is F4.
    await tester.pumpWidget(shellWith(tabs));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('BOOKS'), findsOneWidget);
  });

  testWidgets('the bar names every section key', (tester) async {
    // Rule five of the Tally model, and the reason the shortcuts get learnt:
    // nothing is hidden in a menu. A key that works but is never printed is a
    // key nobody discovers.
    await tester.pumpWidget(shellWith(tabs));
    await tester.pumpAndSettle();
    for (final k in ['F2', 'F3', 'F4']) {
      expect(find.text(k), findsWidgets, reason: '$k is not named anywhere');
    }
  });

  testWidgets('Esc steps back to where the operator came from', (tester) async {
    await tester.pumpWidget(shellWith(tabs));
    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    await tester.pumpAndSettle();
    expect(find.text('BOOKS'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('FRONT'), findsOneWidget,
        reason: 'Esc must step back one level and never destroy anything');
  });

  testWidgets('a product can name its own key without disturbing the rest',
      (tester) async {
    // The tills follow Tally's meanings -- F8 is Sales, F9 is Purchase -- and
    // a positional default would fight muscle memory that already exists.
    await tester.pumpWidget(shellWith(
      tabs,
      keys: {'Books': const SingleActivator(LogicalKeyboardKey.f9)},
    ));

    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pumpAndSettle();
    expect(find.text('BOOKS'), findsOneWidget);

    // And the ones it did not name keep their positional key.
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pumpAndSettle();
    expect(find.text('MEMBERS'), findsOneWidget);
  });

  testWidgets('a section staff cannot see has no key they can press',
      (tester) async {
    // Otherwise the restriction is decorative: the row is hidden from the
    // sidebar and the key still opens the screen behind it.
    final guarded = <PosTab>[
      tabs[0],
      (label: 'Books', icon: Icons.book, screen: const Text('BOOKS'), managerOnly: true),
    ];
    await tester.pumpWidget(shellWith(guarded));

    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pumpAndSettle();
    expect(find.text('BOOKS'), findsNothing,
        reason: 'a manager-only screen opened by key for a staff member');
    expect(find.text('FRONT'), findsOneWidget);
  });
}
