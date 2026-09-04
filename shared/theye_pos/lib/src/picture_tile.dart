import 'dart:io';

import 'package:flutter/material.dart';

/// A picture of a thing, or its initials.
///
/// Shared because the rule is the same for a dish, a drug and a bag of maize,
/// and four copies of it would drift: a small square, the picture if there is
/// one, and otherwise the first letters of the name in a muted tile.
///
/// **Never a bundled placeholder.** A grey camera icon repeated down a list
/// tells the eye nothing and makes a catalogue with no pictures look broken
/// rather than merely plain. Initials at least distinguish one row from the
/// next, which is the whole reason to put anything there.
///
/// A stored path can stop resolving -- a file deleted outside the app, a
/// machine re-imaged, a database restored somewhere new -- so a missing file
/// falls back to the initials rather than showing a broken-image glyph.
class PictureTile extends StatelessWidget {
  const PictureTile({
    super.key,
    required this.name,
    this.path,
    this.size = 44,
  });

  /// What the thing is called. Only its initials are used.
  final String name;

  /// Where the picture was copied to, or null.
  final String? path;

  final double size;

  /// Up to two initials, from the first two words.
  static String initialsOf(String name) {
    final words = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) {
      final one = words.first;
      return (one.length == 1 ? one : one.substring(0, 2)).toUpperCase();
    }
    return '${words[0][0]}${words[1][0]}'.toUpperCase();
  }

  bool get _hasPicture {
    final p = path;
    return p != null && p.trim().isNotEmpty && File(p).existsSync();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(size * 0.22);

    if (_hasPicture) {
      // Decoded at the size it is drawn, never at the size it was taken.
      //
      // A shopkeeper photographs stock with a phone, so a stored picture is
      // routinely 4000x3000 -- about 48 MB of bitmap once decoded, for a
      // square 44 pixels wide. One of those on an inventory row is
      // survivable; a POS grid of thirty is how a cheap counter machine runs
      // out of memory. cacheWidth hands the bound to the decoder, so the full
      // image is never resident at all.
      //
      // Width only: forcing the height too would decode to a square and
      // squash anything that was not one, and BoxFit.cover is already
      // cropping to the tile.
      final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();
      return ClipRRect(
        borderRadius: radius,
        child: Image.file(
          File(path!),
          width: size,
          height: size,
          cacheWidth: pixels,
          fit: BoxFit.cover,
          // Even an existing file can fail to decode -- a renamed .txt, a
          // truncated copy. The initials are the answer to that too.
          errorBuilder: (context, _, __) => _initials(scheme, radius),
        ),
      );
    }
    return _initials(scheme, radius);
  }

  Widget _initials(ColorScheme scheme, BorderRadius radius) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: radius,
        ),
        child: Text(
          initialsOf(name),
          style: TextStyle(
            fontSize: size * 0.34,
            fontWeight: FontWeight.w700,
            color: scheme.onSurfaceVariant,
          ),
        ),
      );
}
