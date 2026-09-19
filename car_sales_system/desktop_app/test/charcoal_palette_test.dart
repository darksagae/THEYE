import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theye_ui/theme.dart';

import 'package:car_sales_system/theme/charcoal_palette.dart';

/// Guards the one thing the theme migration could silently break.
///
/// This product deleted its own copy of `GlassLiquidTheme` and now reads the
/// shared one, keeping its charcoal identity as a configured palette. If a
/// future change to the shared navy palette leaked through the `copyWith`, or
/// if `configure` stopped being called, the product would go blue and nothing
/// else in the estate would notice. These assertions are the exact literals
/// from the deleted `lib/widgets/glass_liquid_theme.dart`.
void main() {
  tearDown(GlassLiquidTheme.resetToDefault);

  group('charcoal palette', () {
    test('dark is the colour set this product shipped', () {
      GlassLiquidTheme.configure(
        dark: CharcoalPalettes.dark,
        light: CharcoalPalettes.light,
      );
      GlassLiquidTheme.applyBrightness(Brightness.dark);

      expect(GlassLiquidTheme.currentBackground, const Color(0xFF0A0A0A));
      expect(GlassLiquidTheme.glassPrimary, const Color(0xFF1C1C1C));
      expect(GlassLiquidTheme.glassSecondary, const Color(0xFF2A2A2A));
      expect(GlassLiquidTheme.glassAccent, const Color(0xFF3A3A3A));
      // Inherited, not chosen here -- and it used to be the shared
      // palette's blue-grey slate, the one bluish thing left in a
      // charcoal product. The house has since dropped blue and the
      // shared border went neutral, so this product gets what it
      // always wanted without asking for it.
      expect(GlassLiquidTheme.glassBorder, const Color(0xFF4A4A4A));
      // Named blue, coloured silver — deliberately, across 385 call sites.
      expect(GlassLiquidTheme.accentBlue, const Color(0xFFD4D4D8));
      expect(GlassLiquidTheme.info, const Color(0xFFA3A3A3));
    });

    test('everything it never overrode still matches the shared palette', () {
      GlassLiquidTheme.configure(
        dark: CharcoalPalettes.dark,
        light: CharcoalPalettes.light,
      );
      GlassLiquidTheme.applyBrightness(Brightness.dark);

      expect(GlassLiquidTheme.accentGreen, GlassPalettes.neutralDark.accentGreen);
      expect(
        GlassLiquidTheme.accentOrange,
        GlassPalettes.neutralDark.accentOrange,
      );
      expect(GlassLiquidTheme.textPrimary, GlassPalettes.neutralDark.textPrimary);
      expect(
        GlassLiquidTheme.textSecondary,
        GlassPalettes.neutralDark.textSecondary,
      );
      expect(GlassLiquidTheme.error, GlassPalettes.neutralDark.error);
    });

    test('light keeps the button fill dark enough for its white label', () {
      GlassLiquidTheme.configure(
        dark: CharcoalPalettes.dark,
        light: CharcoalPalettes.light,
      );
      GlassLiquidTheme.applyBrightness(Brightness.light);

      // glassAccent is ColorScheme.primary and the ElevatedButton background,
      // both drawn with a white foreground in this product's ThemeData. A
      // naively inverted pale grey there is an unreadable button, so assert
      // the contrast rather than the colour.
      final onButton = _contrast(
        GlassLiquidTheme.glassAccent,
        const Color(0xFFFFFFFF),
      );
      expect(onButton, greaterThan(4.5));

      // The silver accent doubles as label text, so it has to carry against
      // the light page too.
      final onPage = _contrast(
        GlassLiquidTheme.accentBlue,
        GlassLiquidTheme.currentBackground,
      );
      expect(onPage, greaterThan(4.5));
    });

    test('brightness flips both ways and lands back on charcoal', () {
      GlassLiquidTheme.configure(
        dark: CharcoalPalettes.dark,
        light: CharcoalPalettes.light,
      );

      GlassLiquidTheme.applyBrightness(Brightness.light);
      expect(GlassLiquidTheme.isDark, isFalse);
      expect(GlassLiquidTheme.currentBackground, const Color(0xFFF5F5F5));

      GlassLiquidTheme.applyBrightness(Brightness.dark);
      expect(GlassLiquidTheme.isDark, isTrue);
      expect(GlassLiquidTheme.glassPrimary, const Color(0xFF1C1C1C));
    });

    test('a card is still visibly a card in light mode', () {
      // The login form and every dashboard panel used to fill with a literal
      // `Colors.white.withOpacity(0.08)` and a `Colors.white.withOpacity(0.25)`
      // border -- a frosted look on the dark backdrop these were written for,
      // and next to nothing on a light one.
      GlassLiquidTheme.configure(
        dark: CharcoalPalettes.dark,
        light: CharcoalPalettes.light,
      );
      GlassLiquidTheme.applyBrightness(Brightness.light);

      final page = GlassLiquidTheme.currentBackground;

      // Composite each translucent colour over the page the way Flutter
      // actually paints it, rather than comparing the raw alpha colour to the
      // page -- an 8%-alpha white *is* almost the same colour as the page
      // underneath it once painted, which is exactly the bug. `computeLuminance`
      // also reads only a colour's RGB channels and ignores alpha, so this
      // step is what makes the comparison mean anything at all.
      double paintedContrast(Color c) =>
          _contrast(Color.alphaBlend(c, page), page);

      // `surfacePanel` moved on from "a translucent wash, just a less
      // see-through one" to a genuinely solid card: a screenshot of the
      // fix-in-progress (an opaque white fill scored on fill/page contrast
      // alone, the same way the old alpha wash was) showed a card no more
      // distinct from the page than the bug it replaced -- white-on-near-
      // white is inherently low contrast by fill alone. What actually reads
      // as "a card" here is the fill being unmistakably *white*, full stop,
      // with `borderStandard` (below) doing the job of separating it from
      // the page, the way an ordinary flat white UI card does.
      expect(GlassLiquidTheme.surfacePanel.computeLuminance(), greaterThan(0.95),
          reason: 'surfacePanel should read as white, not a grey wash');

      // A contrast ratio's floor is 1.0 (indistinguishable), so a value near
      // it is compared by how far *above* 1.0 it sits, not by its raw ratio
      // -- the old value is already so close to the floor that even a tiny
      // absolute gain reads as a huge (and meaningless) multiple.
      final oldBorderExcess = paintedContrast(Colors.white.withValues(alpha: 0.25)) - 1;
      final newBorderExcess = paintedContrast(GlassLiquidTheme.borderStandard) - 1;
      expect(newBorderExcess, greaterThan(oldBorderExcess * 5));
      expect(newBorderExcess, greaterThan(0.3));
    });
  });
}

/// WCAG contrast ratio, for the two readability assertions above.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
