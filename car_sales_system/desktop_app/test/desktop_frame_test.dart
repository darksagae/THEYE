// [DesktopFrame] is installed as MaterialApp's `builder`, which mounts it
// ABOVE the Navigator — so there is no Overlay in scope. Anything in the title
// bar that needs one (a Tooltip, most obviously) throws on every single frame.
//
// These tests mount the frame the same way the app does, with no Overlay
// ancestor, so that mistake fails here instead of in the running app.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:car_sales_system/services/company/company_config.dart';
import 'package:car_sales_system/widgets/desktop_frame.dart';

void main() {
  late Directory scratch;

  setUp(() async {
    scratch = await Directory.systemTemp.createTemp('desktop_frame');
    CompanyConfig.instance.useProfileDirectory(scratch);
  });

  tearDown(() async {
    if (await scratch.exists()) await scratch.delete(recursive: true);
  });

  /// Mirrors `MaterialApp(builder: (_, child) => DesktopFrame(child: child))`:
  /// a Directionality/Theme context but deliberately no Navigator or Overlay.
  Widget hostWithoutOverlay(Widget child) {
    return MediaQuery(
      data: const MediaQueryData(size: Size(1280, 800)),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Theme(data: ThemeData.dark(), child: child),
      ),
    );
  }

  testWidgets('title bar builds with no Overlay ancestor', (tester) async {
    await tester.pumpWidget(hostWithoutOverlay(
      const DesktopFrame(title: 'Test Co', child: SizedBox.shrink()),
    ));

    // A Tooltip in the title bar would have thrown "No Overlay widget found".
    expect(tester.takeException(), isNull);
  });

  testWidgets('window buttons render', (tester) async {
    await tester.pumpWidget(hostWithoutOverlay(
      const DesktopFrame(title: 'Test Co', child: SizedBox.shrink()),
    ));

    expect(find.byIcon(Icons.remove), findsOneWidget);
    expect(find.byIcon(Icons.crop_square), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget);
  });

  testWidgets('window buttons carry semantic labels instead of tooltips',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(hostWithoutOverlay(
      const DesktopFrame(title: 'Test Co', child: SizedBox.shrink()),
    ));

    expect(find.bySemanticsLabel('Minimise'), findsOneWidget);
    expect(find.bySemanticsLabel('Maximise'), findsOneWidget);
    expect(find.bySemanticsLabel('Close'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('title bar does not overflow at the minimum window width',
      (tester) async {
    tester.view.physicalSize = const Size(1024, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(hostWithoutOverlay(
      const DesktopFrame(
        title: 'A Very Long Dealership Company Name Indeed Ltd',
        child: SizedBox.shrink(),
      ),
    ));

    expect(tester.takeException(), isNull);
  });

  testWidgets('frame renders its child', (tester) async {
    await tester.pumpWidget(hostWithoutOverlay(
      const DesktopFrame(
        title: 'Test Co',
        child: Center(child: Text('app content')),
      ),
    ));

    expect(find.text('app content'), findsOneWidget);
  });
}
