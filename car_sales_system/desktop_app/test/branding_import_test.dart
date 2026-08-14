// Regression tests for "Replace logo does nothing".
//
// The original bug: every upload was copied to the same path (branding/logo.png)
// and `Image.file`/`FileImage` key Flutter's image cache on the path, so a
// replacement kept painting the previous picture. Imports must therefore land
// on a fresh path, and the superseded file must not be left behind.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:car_sales_system/services/company/company_config.dart';

/// Two visibly different 1x1 PNGs, so "did the bytes actually change?" is real.
final _redPixel = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53, 0xDE, 0x00, 0x00, 0x00,
  0x0C, 0x49, 0x44, 0x41, 0x54, 0x08, 0xD7, 0x63, 0xF8, 0xCF, 0xC0, 0x00,
  0x00, 0x03, 0x01, 0x01, 0x00, 0x18, 0xDD, 0x8D, 0xB0, 0x00, 0x00, 0x00,
  0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);
final _bluePixel = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53, 0xDE, 0x00, 0x00, 0x00,
  0x0C, 0x49, 0x44, 0x41, 0x54, 0x08, 0xD7, 0x63, 0x60, 0xF8, 0xCF, 0x00,
  0x00, 0x03, 0x01, 0x01, 0x00, 0x18, 0xDD, 0x8D, 0xB0, 0x00, 0x00, 0x00,
  0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

void main() {
  late Directory scratch;
  late CompanyConfig config;

  setUp(() async {
    scratch = await Directory.systemTemp.createTemp('branding_test');
    config = CompanyConfig.instance..useProfileDirectory(scratch);
  });

  tearDown(() async {
    if (await scratch.exists()) await scratch.delete(recursive: true);
  });

  Future<String> writeSource(String name, Uint8List bytes) async {
    final f = File(p.join(scratch.path, name));
    await f.writeAsBytes(bytes);
    return f.path;
  }

  test('replacing the logo lands on a new path', () async {
    await config.setLogoImage(await writeSource('first.png', _redPixel));
    final firstPath = config.profile.logoPath;

    await config.setLogoImage(await writeSource('second.png', _bluePixel));
    final secondPath = config.profile.logoPath;

    expect(firstPath, isNotEmpty);
    expect(secondPath, isNot(firstPath),
        reason: 'a reused path keeps Flutter serving the cached old image');
  });

  test('replacing the logo serves the new bytes', () async {
    await config.setLogoImage(await writeSource('first.png', _redPixel));
    expect(await config.logoBytes(), _redPixel);

    await config.setLogoImage(await writeSource('second.png', _bluePixel));
    expect(await config.logoBytes(), _bluePixel);
  });

  test('the superseded logo file is deleted', () async {
    await config.setLogoImage(await writeSource('first.png', _redPixel));
    final firstPath = config.profile.logoPath;

    await config.setLogoImage(await writeSource('second.png', _bluePixel));

    expect(File(firstPath).existsSync(), isFalse);
    expect(File(config.profile.logoPath).existsSync(), isTrue);
  });

  test('replacing bumps brandingRevision so widgets repaint', () async {
    await config.setLogoImage(await writeSource('first.png', _redPixel));
    final before = config.brandingRevision.value;

    await config.setLogoImage(await writeSource('second.png', _bluePixel));

    expect(config.brandingRevision.value, greaterThan(before));
  });

  test('logo and signature do not evict each other', () async {
    await config.setLogoImage(await writeSource('logo_src.png', _redPixel));
    await config.setSignatureImage(await writeSource('sig_src.png', _bluePixel));

    expect(File(config.profile.logoPath).existsSync(), isTrue);
    expect(File(config.profile.signatureImagePath).existsSync(), isTrue);
    expect(await config.logoBytes(), _redPixel);
  });

  test('clearing the logo removes the file and falls back to initials',
      () async {
    await config.setLogoImage(await writeSource('first.png', _redPixel));
    final path = config.profile.logoPath;

    await config.clearLogoImage();

    expect(File(path).existsSync(), isFalse);
    expect(config.profile.logoPath, isEmpty);
    expect(await config.logoBytes(), isEmpty);
  });
}
