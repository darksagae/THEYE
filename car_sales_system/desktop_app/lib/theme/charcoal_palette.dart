import 'package:flutter/material.dart';
import 'package:theye_ui/theme.dart';

/// Car sales' charcoal identity, expressed as data rather than as a fork.
///
/// This product never used the navy the other twelve used to ship, and since
/// the house dropped blue altogether the shared palette has arrived at these
/// same greys -- so most of what is below now restates the default rather
/// than departing from it. It is kept because it still says what this
/// product's identity *is*, and would go on saying it if the shared palette
/// moved again. Its panels are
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
  /// identical to the shared palette and is inherited rather than
  /// restated.
  static final GlassPalette dark = GlassPalettes.neutralDark.copyWith(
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
  ///
  /// A third thing, found by screenshotting the dashboard rather than reading
  /// the theme: `surfacePanel`/`surfaceChip`/`surfaceSubtle`/`surfaceDialog`
  /// were still the shared light palette's originals -- faint *black* washes
  /// background, each just a few percent of alpha apart from `background`
  /// over a light background. On the old bluish `0xFFF4F6FB` that read as a
  /// card;
  /// on this product's neutral `0xFFF5F5F5` every one of them landed within a
  /// couple of RGB units of the page and of each other -- card, header and
  /// page all the same flat grey, which is what "cloudy" was describing.
  /// `ThemeProvider` compounds it: `GlassLiquidTheme.glassPrimary` and
  /// `.glassSecondary` are not this palette's values at runtime, they are
  /// `ThemeProvider`'s adjustable background-gradient stops (see
  /// `updateBackgroundColors`'s doc comment in `glass_liquid_theme.dart`),
  /// which for this product's light gradient default to `0xFFEDEDEE` and
  /// `0xFFE1E1E3` -- two more greys in the same narrow band, and why
  /// `GlassStatCard`/`GlassActivityCard`/`GlassProgressCard` (which read
  /// those two tokens for their own fill, elsewhere in this product) needed
  /// moving onto `surfacePanel` alongside this fix rather than a palette
  /// change alone: `glassPrimary`/`glassSecondary` are the one pair of
  /// tokens in this whole palette a card cannot trust.
  static final GlassPalette light = GlassPalettes.neutralLight.copyWith(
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
    // Solid white, not a black wash -- these are what a card actually
    // paints with (see `GlassContainer`'s `color`/`gradient`, and
    // `GlassQuickActionCard`'s fill), so they are what has to read as
    // "white" against the page, not merely score better in a contrast
    // test than the literal bug they replaced.
    surfacePanel: const Color(0xFFFFFFFF),
    surfaceSubtle: const Color(0xFFFFFFFF),
    surfaceDialog: const Color(0xFFFFFFFF),
    // Left a step off white, not whitened alongside the three above: this is
    // what a row sits on *inside* an already-white card (an activity list
    // entry, a nested chip) -- moving it to white too would make that row
    // and its card indistinguishable, which is a different flavour of the
    // same "everything is one grey" problem this whole fix is for.
    surfaceChip: const Color(0xFFF3F4F6),
    // `enhanced_reports_screen.dart`'s panels read this one instead of
    // `surfacePanel` -- same faint-black-wash bug, different token, found
    // only because Reports was screenshotted too.
    glassOverlay: const Color(0xFFFFFFFF),
  );
}
