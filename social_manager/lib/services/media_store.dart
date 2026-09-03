import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:theye_pos/theye_pos.dart';

/// Where media lives once it has been attached to a post.
///
/// Copied into the company's own folder rather than referenced where it was
/// picked from, for the same reason the company logo is: a path into someone's
/// Downloads stops working the moment the file is tidied away or the machine
/// is re-imaged, and a schedule full of missing images is worse than an empty
/// one — it fails at the moment it was supposed to work.
///
/// This is also where the file will be read from when phase two uploads it to
/// public storage for Instagram to fetch, so it wants to be somewhere stable
/// and somewhere the operator can find.
class MediaStore {
  MediaStore._();

  /// What a platform will plausibly take. Deliberately narrow: anything else
  /// is refused here rather than stored and found unusable at post time.
  static const _allowed = {
    '.jpg',
    '.jpeg',
    '.png',
    '.gif',
    '.webp',
    '.mp4',
    '.mov',
  };

  static const _video = {'.mp4', '.mov'};

  static Future<Directory> directory() async {
    final dir = Directory(p.join((await TheyeStorage.root()).path, 'media'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static bool isVideo(String filename) =>
      _video.contains(p.extension(filename).toLowerCase());

  /// Copies [sourcePath] in and returns where it landed.
  ///
  /// Returns null when the file does not exist or is not something any of the
  /// four platforms would take, so the caller can say which rather than
  /// storing a path to nothing.
  static Future<String?> import(String sourcePath) async {
    final source = File(sourcePath);
    if (!await source.exists()) return null;

    final extension = p.extension(sourcePath).toLowerCase();
    if (!_allowed.contains(extension)) return null;

    final dir = await directory();
    // Timestamped, because two files called `photo.jpg` from two folders are
    // two different pictures and the second must not silently replace the
    // first.
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final name = '${p.basenameWithoutExtension(sourcePath)}_$stamp$extension';
    final destination = File(p.join(dir.path, name));
    await source.copy(destination.path);
    return destination.path;
  }
}
