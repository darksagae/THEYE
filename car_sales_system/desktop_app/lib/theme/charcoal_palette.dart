import 'package:flutter/material.dart';
import 'package:theye_ui/theme.dart';

/// Car sales' charcoal identity, expressed as data rather than as a fork.
///
/// This product never used the navy that the other twelve ship. Its panels are
/// neutral greys, its accent is a silver kept under the name `accentBlue`
/// because 385 call sites read that name, and its `info` is a mid grey rather
/// than a blue. Those are the only differences — five colours in dark, plus the
/// light twin's own answers — so the whole thing is a `copyWith` over the
/// shared palette instead of a second copy of the theme.
class CharcoalPalettes {
  CharcoalPalettes._();

  /// What this product has always looked like.
  ///
  /// Every value here is the exact literal from the deleted
  /// `lib/widgets/glass_liquid_theme.dart`; everything not listed was already
  /// identical to the shared navy palette and is inherited rather than
  /// restated.
  static final GlassPalette dark = GlassPalettes.navyDark.copyWith(
    glassPrimary: const Color(0xFF1C1C1C),
    glassSecondary: const Color(0xFF2A2A2A),
    glassAccent: const Color(0xFF3A3A3A),
    // Named blue, coloured silver. Renaming it would touch every screen.
    accentBlue: const Color(0xFFD4D4D8),
    info: const Color(0xFFA3A3A3),
    // A blue focus ring on a charcoal form would be the one blue thing in the
    // product. The silver does the same job in this product's own colour.
    primaryActionFill: Colors.white.withValues(alpha: 0.16),
    primaryActionBorder: Colors.white.withValues(alpha: 0.42),
    focusAccent: const Color(0xFFD4D4D8),
  );

  /// The light twin.
  ///
  /// Two things it must get right that a naive inversion does not.
  /// `glassAccent` stays *dark* — it is `ColorScheme.primary` and the elevated
  /// button fill, both drawn with white foreground, so a pale grey there is an
  /// unreadable button. And the silver `accentBlue` steps down to graphite,
  /// because the same token that fills a chip also colours label text, and
  /// `0xFFD4D4D8` on white is about 1.3:1.
  static final GlassPalette light = GlassPalettes.navyLight.copyWith(
    background: const Color(0xFFF5F5F5),
    glassPrimary: const Color(0xFFFFFFFF),
    glassSecondary: const Color(0xFFEBEBEB),
    glassAccent: const Color(0xFF3F3F46),
    glassBorder: const Color(0xFFD4D4D8),
    accentBlue: const Color(0xFF52525B),
    info: const Color(0xFF52525B),
    primaryActionFill: Colors.black.withValues(alpha: 0.10),
    primaryActionBorder: Colors.black.withValues(alpha: 0.28),
    focusAccent: const Color(0xFF52525B),
  );
}
