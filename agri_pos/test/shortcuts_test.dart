import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// The shared keyboard layer. `show`, because this till keeps its own
// Session and PosConfig and a bare import would make those ambiguous.
import 'package:theye_pos/theye_pos.dart'
    show PosAction, PosSection, ScreenShortcuts, ShortcutBus, describeActivator, kAcceptKey, kBackKey, kCreateKey, kGoToKey;


void main() {
  group('describeActivator', () {
    test('prints the key the way the button bar shows it', () {
      expect(
        describeActivator(const SingleActivator(LogicalKeyboardKey.f8)),
        'F8',
      );
      expect(
        describeActivator(
          const SingleActivator(LogicalKeyboardKey.f8, alt: true),
        ),
        'Alt+F8',
      );
      expect(describeActivator(kAcceptKey), 'Ctrl+A');
      expect(describeActivator(kBackKey), 'Esc');
      expect(describeActivator(kGoToKey), 'Alt+G');
    });
  });

  group('PosSection.matches', () {
    const terminal = PosSection(
      title: 'POS Terminal',
      icon: Icons.point_of_sale,
      screen: SizedBox.shrink(),
      activator: SingleActivator(LogicalKeyboardKey.f8),
      aliases: ['sale', 'till'],
    );

    test('finds a section by title, alias or key', () {
      expect(terminal.matches('term'), isTrue);
      expect(terminal.matches('till'), isTrue);
      expect(terminal.matches('f8'), isTrue);
      expect(terminal.matches(''), isTrue);
      expect(terminal.matches('expenses'), isFalse);
    });
  });

  group('ShortcutBus', () {
    testWidgets(
      'a visible screen publishes its keys and takes them away again',
      (tester) async {
        final bus = ShortcutBus.instance;
        var notifications = 0;
        bus.addListener(() => notifications++);

        await tester.pumpWidget(
          MaterialApp(
            home: ScreenShortcuts(
              actions: [
                PosAction(
                  activator: kCreateKey,
                  label: 'Add product',
                  onInvoke: () {},
                ),
              ],
              child: const SizedBox.shrink(),
            ),
          ),
        );
        await tester.pump();

        expect(bus.actions.single.label, 'Add product');
        expect(bus.actions.single.keyLabel, 'Alt+C');
        expect(notifications, 1);

        // Rebuilding with the same keys must not churn the button bar, or it
        // would redraw on every keystroke in a search box.
        await tester.pumpWidget(
          MaterialApp(
            home: ScreenShortcuts(
              actions: [
                PosAction(
                  activator: kCreateKey,
                  label: 'Add product',
                  onInvoke: () {},
                ),
              ],
              child: const SizedBox.shrink(),
            ),
          ),
        );
        await tester.pump();
        expect(notifications, 1);

        // Leaving the screen clears the bar rather than leaving dead keys bound.
        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        await tester.pump();
        expect(bus.actions, isEmpty);
      },
    );

    testWidgets('an unavailable action is published dimmed, not dropped', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ScreenShortcuts(
            actions: [PosAction(activator: kAcceptKey, label: 'Complete sale')],
            child: SizedBox.shrink(),
          ),
        ),
      );
      await tester.pump();

      expect(ShortcutBus.instance.actions.single.enabled, isFalse);
    });
  });
}
