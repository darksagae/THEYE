import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:theye_ui/theye_ui.dart';

/// Narrow-window behaviour of the shared widgets.
///
/// Both of these started life in `agri_pos/test/glass_ui_responsive_test.dart`,
/// against that product's own copy of the widgets. The responsive header made
/// it into this package; the wrapping dialog did not, so every product except
/// agri still overflowed. They belong here, where the widgets actually live.
void main() {
  setUpAll(() {
    // Mandatory: without it the tests reach for the network and hang.
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('a crowded header does not overflow at 740 pixels', (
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
    // Three buttons at 430px used to overflow and paint the yellow-and-black
    // stripes across the dialog.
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
                      label: 'Import now',
                      primary: true,
                      onPressed: () {},
                    ),
                  ],
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Import now'), findsOneWidget);
  });
}
