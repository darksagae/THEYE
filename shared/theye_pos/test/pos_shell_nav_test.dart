import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theye_pos/theye_pos.dart';

/// `PosShellNav`, the door a screen embedded in [PosShell] uses to switch to
/// one of the shell's own other tabs.
///
/// This is the fix for a bug found by hand in eight products: a dashboard's
/// stat cards drew a badge and an icon and did nothing when tapped, because
/// nothing inside a [PosTab.screen] could reach the shell's own tab index —
/// it is private to `_PosShellState`. One product had even wired up a
/// `VoidCallback`-shaped parameter for exactly this and never connected it to
/// anything, so it had been clickable and dead for as long as it had shipped.
///
/// What matters here is what would rot silently: that a card really changes
/// the visible screen (not just some unrelated state), that an unknown label
/// is a no-op rather than a crash, and that the role gate a staff member
/// already gets from the sidebar and the function keys applies here too — a
/// card that could reach a manager-only screen the sidebar hides would make
/// that restriction decorative.
void main() {
  final tabs = <PosTab>[
    (label: 'Dashboard', icon: Icons.dashboard, screen: const _Dashboard(), managerOnly: false),
    (label: 'Pupils', icon: Icons.people, screen: const Text('PUPILS'), managerOnly: false),
    (label: 'Books', icon: Icons.book, screen: const Text('BOOKS'), managerOnly: true),
  ];

  setUp(() => Session.instance.clear());

  testWidgets('a card opens the tab named on it', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: PosShell(subtitle: 'Test Product', tabs: tabs),
    ));
    expect(find.byType(_Dashboard), findsOneWidget);

    await tester.tap(find.text('Open Pupils'));
    await tester.pumpAndSettle();

    expect(find.text('PUPILS'), findsOneWidget);
    expect(find.byType(_Dashboard), findsNothing);
  });

  testWidgets('a label the shell has no tab for does nothing', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: PosShell(subtitle: 'Test Product', tabs: tabs),
    ));

    await tester.tap(find.text('Open Nowhere'));
    await tester.pumpAndSettle();

    // Still the dashboard -- a typo in a card's label must not crash the
    // screen it was meant to make more useful.
    expect(find.byType(_Dashboard), findsOneWidget);
  });

  testWidgets('a card cannot reach a manager-only tab hidden from staff',
      (tester) async {
    // setUp's clear() already leaves `role` blank, which is not 'manager' --
    // the same staff view the sidebar and the function keys see.
    await tester.pumpWidget(MaterialApp(
      home: PosShell(subtitle: 'Test Product', tabs: tabs),
    ));

    await tester.tap(find.text('Open Books'));
    await tester.pumpAndSettle();

    expect(find.text('BOOKS'), findsNothing,
        reason: 'a manager-only screen the sidebar hides opened by card tap');
    expect(find.byType(_Dashboard), findsOneWidget);
  });

  testWidgets('outside a PosShell, of(context) is null rather than a crash',
      (tester) async {
    // What lets a screen's own widget test mount it standalone, with no
    // shell around it to answer.
    await tester.pumpWidget(const MaterialApp(home: _Dashboard()));
    expect(PosShellNav.of(tester.element(find.byType(_Dashboard))), isNull);
  });
}

class _Dashboard extends StatelessWidget {
  const _Dashboard();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        TextButton(
          onPressed: () => PosShellNav.of(context)?.open('Pupils'),
          child: const Text('Open Pupils'),
        ),
        TextButton(
          onPressed: () => PosShellNav.of(context)?.open('Nowhere'),
          child: const Text('Open Nowhere'),
        ),
        TextButton(
          onPressed: () => PosShellNav.of(context)?.open('Books'),
          child: const Text('Open Books'),
        ),
      ],
    );
  }
}
