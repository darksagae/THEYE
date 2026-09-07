import 'dart:io';

import 'package:path/path.dart' as p;
import 'theye_storage.dart';

/// Where pictures live: a student's photograph, a product's picture, a dish.
///
/// Copied into the product's own folder rather than referenced where they were
/// picked from, for the same reason the company logo is: a path into someone's
/// Downloads folder stops working the moment the file is tidied away or the
/// machine is re-imaged, and a catalogue full of broken images is worse than
/// one with no images at all.
///
/// Pictures are **optional throughout**. Nothing requires one, nothing nags
/// for one, and anything without one shows its initials — never a bundled
/// silhouette or a grey camera icon.
///
/// It began as a school-only class for student photographs. It is shared
/// because "a picture of the thing, copied in, optional, initials otherwise"
/// is the same problem for a dish, a drug and a bag of maize, and five copies
/// of it would drift.
class PhotoStore {
  PhotoStore._();

  /// Accepted extensions. Deliberately narrow: anything else is rejected here
  /// rather than stored and found to be unreadable at render time.
  static const _allowed = {'.jpg', '.jpeg', '.png', '.webp'};

  static Future<Directory> Function()? _resolve;

  /// Point the store at a folder of the product's own choosing.
  ///
  /// The five tills that shipped before this package -- agri, pharma,
  /// supermarket, produce and car sales -- keep their own `TheyeStorage`, and
  /// never call the shared one's `configure()`. Without this they would reach
  /// [directory] below, find no product name configured, and throw the first
  /// time somebody attached a picture to a product.
  ///
  /// Those five also share a single `~/Theye` root between them, so each one
  /// passes a folder of its own here: `product_1.jpg` means a different thing
  /// in the pharmacy than it does in the supermarket, and one `photos` folder
  /// for all five would have them overwriting each other's pictures.
  static void configureDirectory(Future<Directory> Function()? resolve) {
    _resolve = resolve;
  }

  static Future<Directory> directory() async {
    final resolve = _resolve;
    final dir = resolve != null
        ? await resolve()
        : Directory(p.join((await TheyeStorage.root()).path, 'photos'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Copies [sourcePath] in under [basename] and returns the stored path.
  ///
  /// Returns null when the file does not exist or is not an image this can
  /// render, so the caller can say so rather than storing a path to nothing.
  static Future<String?> import({
    required String sourcePath,
    required String basename,
  }) async {
    final source = File(sourcePath);
    if (!await source.exists()) return null;

    final extension = p.extension(sourcePath).toLowerCase();
    if (!_allowed.contains(extension)) return null;

    // Any previous photo for this person goes first. Otherwise a student
    // photographed twice in different formats leaves an orphan on disk that
    // nothing will ever clean up.
    await removeFor(basename);

    final dest = p.join((await directory()).path, '$basename$extension');
    await source.copy(dest);
    return dest;
  }

  /// Deletes whatever photo is stored for [basename], whatever its extension.
  static Future<void> removeFor(String basename) async {
    final dir = await directory();
    for (final extension in _allowed) {
      final file = File(p.join(dir.path, '$basename$extension'));
      if (await file.exists()) await file.delete();
    }
  }
}
