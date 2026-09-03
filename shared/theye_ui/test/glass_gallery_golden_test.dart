import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:theye_ui/theye_ui.dart';

/// One picture of every glass widget, in each brightness.
///
/// The estate has no other visual net. Thirteen products draw their shells
/// from this file and the per-product suites are assertion tests — they prove
/// a callback fired, never that anything was legible. The specific failure
/// this is here to catch is a widget that was written as white-on-dark and
/// renders white-on-white the moment light mode is selected, which no
/// `expect` in the repo would notice.
///
/// Two brightnesses × {gallery, dialog, hovered} = six images. They are meant
/// to be *looked at* as much as compared: regenerate with
/// `flutter test --update-goldens` and read the diff before accepting it.
void main() {
  setUpAll(() {
    // Mandatory: without it the tests reach for the network and hang.
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  tearDown(GlassLiquidTheme.resetToDefault);

  for (final brightness in Brightness.values) {
    final name = brightness.name;

    testWidgets('gallery renders in $name', (tester) async {
      await _pump(tester, brightness, const Size(1180, 1500), const _Gallery());
      await expectLater(
        find.byType(_Gallery),
        matchesGoldenFile('goldens/gallery_$name.png'),
      );
    });

    testWidgets('dialog renders in $name', (tester) async {
      await _pump(
        tester,
        brightness,
        const Size(620, 460),
        const _DialogCase(),
      );
      await expectLater(
        find.byType(_DialogCase),
        matchesGoldenFile('goldens/dialog_$name.png'),
      );
    });

    testWidgets('hover states render in $name', (tester) async {
      await _pump(tester, brightness, const Size(900, 460), const _HoverCase());

      // Every hovering widget in the set at once, so one image covers them.
      //
      // One mouse each, and the part that matters is the distinct *device*
      // id: the mouse tracker keys on device rather than pointer, so three
      // pointers sharing device 0 are one mouse that can only be in one place
      // - and it asserts on the second add. Three mice is a still life, not a
      // real desk, but it is the cheapest way to photograph three hovers.
      const targets = [GlassActionButton, GlassListCard, GlassStatCard];
      for (var i = 0; i < targets.length; i++) {
        final mouse = TestPointer(10 + i, PointerDeviceKind.mouse, 10 + i);
        await tester.sendEventToBinding(
          mouse.addPointer(location: Offset.zero),
        );
        addTearDown(() => tester.sendEventToBinding(mouse.removePointer()));
        await tester.sendEventToBinding(
          mouse.hover(tester.getCenter(find.byType(targets[i]))),
        );
      }
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(_HoverCase),
        matchesGoldenFile('goldens/hover_$name.png'),
      );
    });
  }
}

Future<void> _pump(
  WidgetTester tester,
  Brightness brightness,
  Size size,
  Widget child,
) async {
  GlassLiquidTheme.applyBrightness(brightness);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: GlassLiquidTheme.materialTheme(brightness),
      home: child,
    ),
  );
  // google_fonts resolves the bundled faces from the asset bundle with real
  // async I/O, and a widget test's clock never advances that on its own. Without
  // this the first golden in the run painted every Poppins string as tofu boxes
  // while the later ones, hitting the warm cache, looked correct.
  await tester.runAsync(GoogleFonts.pendingFonts);
  await tester.pumpAndSettle();
}

/// Everything the shell is built from, on one page.
class _Gallery extends StatelessWidget {
  const _Gallery();

  @override
  Widget build(BuildContext context) {
    // GlassScreen is a Padding + Column; it expects a Scaffold above it, the
    // way every product uses it. Without one, every TextField and InkWell in
    // the page throws "No Material widget found" and paints an error box.
    return Scaffold(
      backgroundColor: GlassLiquidTheme.currentBackground,
      body: GlassScreen(
        header: GlassHeader(
          icon: Icons.inventory_2,
          title: 'Inventory',
          pill: '24 stocked · 80 catalogue items',
          actions: [
            GlassActionButton(
              icon: Icons.add,
              label: 'Add product',
              onPressed: () {},
            ),
            GlassActionButton(
              icon: Icons.upload_file,
              label: 'Import',
              onPressed: () {},
            ),
          ],
        ),
        search: GlassSearchBar(hintText: 'Search products', onChanged: (_) {}),
        child: ListView(
          children: [
            Row(
              children: [
                Expanded(
                  child: GlassStatCard(
                    title: 'Today',
                    value: 'UGX 1,240,000',
                    icon: Icons.payments,
                    color: GlassLiquidTheme.accentGreen,
                    badge: '+12%',
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: GlassStatCard(
                    title: 'Owing',
                    value: 'UGX 310,000',
                    icon: Icons.receipt_long,
                    color: GlassLiquidTheme.accentOrange,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            GlassListCard(
              icon: Icons.local_pharmacy,
              iconColor: GlassLiquidTheme.accentBlue,
              title: 'Paracetamol 500mg',
              subtitle: 'Box of 100 · expires 2027-04',
              chips: [
                GlassChip(label: 'In stock', color: GlassLiquidTheme.success),
                GlassChip(label: 'VAT', color: GlassLiquidTheme.accentPurple),
              ],
              trailing: const GlassPill(text: 'UGX 12,000'),
              onTap: () {},
            ),
            const SizedBox(height: 16),
            GlassPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GlassSegmented<int>(
                    options: const [
                      (0, 'Today', Icons.today),
                      (1, 'This week', Icons.date_range),
                      (2, 'All', Icons.all_inclusive),
                    ],
                    selected: 1,
                    onChanged: (_) {},
                  ),
                  const SizedBox(height: 16),
                  GlassField(
                    controller: TextEditingController(text: 'Nakawa branch'),
                    label: 'Branch',
                    helper: 'Shown on every receipt.',
                  ),
                  const SizedBox(height: 12),
                  GlassField(
                    controller: TextEditingController(),
                    label: 'Tax number',
                    hint: '1000000000',
                    errorText: 'That is not a valid TIN.',
                  ),
                  const SizedBox(height: 12),
                  GlassInputField(
                    controller: TextEditingController(text: 'admin'),
                    labelText: 'Username',
                    prefixIcon: const Icon(Icons.person_outline),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            GlassDataTable(
              columns: const ['Time', 'Item', 'Qty', 'Total'],
              rows: [
                for (final r in const [
                  ['09:14', 'Paracetamol 500mg', '2', 'UGX 24,000'],
                  ['10:02', 'Amoxicillin 250mg', '1', 'UGX 18,500'],
                ])
                  [for (final cell in r) Text(cell)],
              ],
            ),
            const SizedBox(height: 16),
            GlassCard(
              title: 'Legacy card',
              child: Column(
                children: [
                  GlassButton(onPressed: () {}, child: const Text('Save')),
                  const SizedBox(height: 12),
                  GlassContainer(
                    padding: const EdgeInsets.all(16),
                    child: const Text('A plain glass container.'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const SizedBox(
              height: 220,
              child: GlassEmptyState(
                icon: Icons.search_off,
                title: 'Nothing matched',
                subtitle: 'Try a shorter search, or clear the filters.',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DialogCase extends StatelessWidget {
  const _DialogCase();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: GlassLiquidTheme.currentBackground,
      body: Center(
        child: GlassDialog(
          icon: Icons.warning_amber_rounded,
          title: 'Close the shift?',
          content: const Text(
            'The drawer has not been counted yet. Closing now records the '
            'expected figure rather than the counted one.',
          ),
          actions: [
            GlassDialogButton(label: 'Cancel', onPressed: () {}),
            GlassDialogButton(
              label: 'Count first',
              icon: Icons.calculate,
              onPressed: () {},
            ),
            GlassDialogButton(
              label: 'Close anyway',
              primary: true,
              onPressed: () {},
            ),
          ],
        ),
      ),
    );
  }
}

class _HoverCase extends StatelessWidget {
  const _HoverCase();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: GlassLiquidTheme.currentBackground,
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: GlassActionButton(
                icon: Icons.add,
                label: 'Add product',
                onPressed: () {},
              ),
            ),
            const SizedBox(height: 24),
            GlassListCard(
              icon: Icons.local_pharmacy,
              title: 'Paracetamol 500mg',
              subtitle: 'Box of 100',
              onTap: () {},
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: 320,
              child: GlassStatCard(
                title: 'Today',
                value: 'UGX 1,240,000',
                icon: Icons.payments,
                color: GlassLiquidTheme.accentGreen,
                onTap: () {},
              ),
            ),
          ],
        ),
      ),
    );
  }
}
