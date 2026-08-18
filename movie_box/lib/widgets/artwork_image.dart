import 'dart:io';

import 'package:flutter/widgets.dart';

/// Resolves a poster or backdrop reference to something Flutter can paint.
///
/// Movie Box stores artwork as a plain string and that string is now one of
/// two things, so every place that paints one needs the same rule in one
/// place:
///
///  * **a local file path** — the operator's own art found beside their media,
///    or a poster TMDB downloaded into `artwork/`. This is the normal case and
///    the only one that survives the connection dropping, which on a
///    television in a venue is the case that matters.
///  * **an http(s) URL** — a title being *browsed* but not yet owned, such as
///    an Internet Archive thumbnail on the discover screen. Nothing has been
///    written to disk for these, and nothing should be until the operator adds
///    the title.
///
/// Returns null when there is nothing to paint, which callers render as their
/// own fallback — never a bundled placeholder image, for the same reason the
/// logo has none.
ImageProvider? artworkProvider(String? pathOrUrl) {
  final value = pathOrUrl?.trim();
  if (value == null || value.isEmpty) return null;
  if (value.startsWith('http://') || value.startsWith('https://')) {
    return NetworkImage(value);
  }
  final file = File(value);
  // Checked synchronously because it decides which widget to build. Cheap: a
  // stat per visible card, not per frame.
  return file.existsSync() ? FileImage(file) : null;
}
