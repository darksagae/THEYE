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
}
