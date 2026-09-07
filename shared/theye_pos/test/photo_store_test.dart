import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:theye_pos/theye_pos.dart';

/// Copying a picture in, which is the half that has to survive the original
/// being tidied away.
void main() {
  late Directory home;

  setUp(() {
    home = Directory.systemTemp.createTempSync('photo_');
    // TheyeStorage builds its folder under HOME, so a temp HOME keeps the
    // test off the real machine.
    TheyeStorage.configure('PhotoStoreTest');
  });

  tearDown(() {
    if (home.existsSync()) home.deleteSync(recursive: true);
  });

  test('a picture is copied in, and the stored path resolves', () async {
    final source = File('${home.path}/pilau.png')..writeAsBytesSync(_png);

    final stored = await PhotoStore.import(
      sourcePath: source.path,
      basename: 'dish_1',
    );

    expect(stored, isNotNull);
    expect(File(stored!).existsSync(), isTrue,
        reason: 'the row points at a file that is actually there');
    expect(stored, isNot(source.path),
        reason: 'it must be a copy — the original may be deleted tomorrow');

    // And the copy survives the original going away, which is the whole point.
    source.deleteSync();
    expect(File(stored).existsSync(), isTrue);
  });

  test('something that is not a picture is refused, not stored', () async {
    // Otherwise the row points at a file that cannot be rendered, and the
    // list shows a broken tile with no explanation.
    final notAPicture = File('${home.path}/notes.txt')
      ..writeAsStringSync('hello');
    expect(
      await PhotoStore.import(
        sourcePath: notAPicture.path,
        basename: 'dish_2',
      ),
      isNull,
    );
  });

  test('a file that is not there is refused', () async {
    expect(
      await PhotoStore.import(
        sourcePath: '${home.path}/never_existed.png',
        basename: 'dish_3',
      ),
      isNull,
    );
  });

  test('replacing a picture leaves no orphan of the old format', () async {
    // A dish photographed twice, jpg then png, would otherwise leave the jpg
    // on disk for ever with nothing pointing at it.
    File('${home.path}/a.jpg').writeAsBytesSync(_png);
    final first = await PhotoStore.import(
      sourcePath: '${home.path}/a.jpg',
      basename: 'dish_4',
    );
    File('${home.path}/b.png').writeAsBytesSync(_png);
    final second = await PhotoStore.import(
      sourcePath: '${home.path}/b.png',
      basename: 'dish_4',
    );

    expect(File(second!).existsSync(), isTrue);
    expect(File(first!).existsSync(), isFalse,
        reason: 'the superseded picture must go, not linger unreferenced');
  });

  test('removing a picture removes the file too', () async {
    File('${home.path}/c.png').writeAsBytesSync(_png);
    final stored = await PhotoStore.import(
      sourcePath: '${home.path}/c.png',
      basename: 'dish_5',
    );
    await PhotoStore.removeFor('dish_5');
    expect(File(stored!).existsSync(), isFalse);
  });
}

/// One transparent pixel, so there is a real file to copy.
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
