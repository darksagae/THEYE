import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agri_pos/widgets/glass_ui.dart';

void main() {
  testWidgets('inventory-style header does not overflow at 740 pixels', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(740, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassHeader(
            icon: Icons.inventory_2,
            title: 'Inventory',
            pill: '24 stocked · 80 catalog items',
            actions: [
              for (final label in const [
                'Add product',
                'Import items',
                'Product list · 1200',
                'Load Uganda list',
                'Empty list',
              ])
                GlassActionButton(
                  icon: Icons.add,
                  label: label,
                  onPressed: () {},
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Inventory'), findsOneWidget);
  });

  testWidgets('dialog action buttons wrap on narrow screens', (tester) async {
    tester.view.physicalSize = const Size(430, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (ctx) => GlassDialog(
                  title: 'Import items from a spreadsheet',
                  content: const Text('Choose an action'),
                  actions: [
                    GlassDialogButton(
                      label: 'Cancel',
                      onPressed: () => Navigator.pop(ctx),
                    ),
                    GlassDialogButton(
                      label: 'Save & open template',
                      onPressed: () {},
                    ),
                    GlassDialogButton(
                      label: 'Choose CSV file',
                      onPressed: () {},
                    ),
                  ],
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Choose CSV file'), findsOneWidget);
  });

  testWidgets('GlassDialog stays on neutral glass, not Material primary blue', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: const ColorScheme.dark(
            primary: Colors.white,
            onPrimary: Colors.black,
            secondary: Color(0xFFE2E8F0),
            onSecondary: Colors.black,
            surface: Color(0xFF12141C),
            onSurface: Colors.white,
            surfaceTint: Colors.transparent,
          ),
          dialogTheme: const DialogThemeData(
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
          ),
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (ctx) => GlassDialog(
                  title: 'Log out',
                  content: const Text('Leave the till?'),
                  actions: [
                    GlassDialogButton(
                      label: 'Stay',
                      onPressed: () => Navigator.pop(ctx),
                    ),
                    GlassDialogButton(
                      label: 'Log out',
                      primary: true,
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final theme = Theme.of(tester.element(find.byType(GlassDialog)));
    expect(theme.colorScheme.surfaceTint, Colors.transparent);
    expect(theme.dialogTheme.surfaceTintColor, Colors.transparent);
    // Primary is neutral white glass — not seed blue (0xFF3B82F6 / Material blue).
    expect(theme.colorScheme.primary, Colors.white);
    expect(theme.colorScheme.primary.value, isNot(0xFF3B82F6));
    expect(theme.colorScheme.primary.value, isNot(0xFF2196F3));

    final dialog = tester.widget<Dialog>(find.byType(Dialog));
    expect(dialog.backgroundColor, Colors.transparent);
    expect(dialog.surfaceTintColor, Colors.transparent);
  });
}
