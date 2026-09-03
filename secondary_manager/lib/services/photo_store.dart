import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:theye_pos/theye_pos.dart';

/// Where student and teacher photographs live.
///
/// Copied into the school's own folder rather than referenced where they were
/// picked from, for the same reason the company logo is: a path into someone's
/// Downloads folder stops working the moment the file is tidied away or the
/// machine is re-imaged, and a register full of broken images is worse than
/// one with no images at all.
///
/// Photos are **optional throughout**. Nothing requires one, nothing nags for
/// one, and a person without one shows their initials — never a bundled
/// silhouette.
class PhotoStore {
  PhotoStore._();

  /// Accepted extensions. Deliberately narrow: anything else is rejected here
  /// rather than stored and found to be unreadable at render time.
  static const _allowed = {'.jpg', '.jpeg', '.png', '.webp'};

  static Future<Directory> directory() async {
    final dir = Directory(p.join((await TheyeStorage.root()).path, 'photos'));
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
