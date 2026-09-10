import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theye_ui/theye_ui.dart';

/// The safety net for moving forty colours out of `static const` and into a
/// swappable palette.
///
/// Every assertion below names the literal that was in the code before the
/// move — several of them lifted out of a widget where they had been written
/// inline as `Colors.white.withValues(alpha: 0.08)`. If one of these fails,
/// the refactor changed how something looks, which it was never meant to do.
void main() {
  tearDown(GlassLiquidTheme.resetToDefault);

  group('dark is exactly what shipped', () {
    setUp(() => GlassLiquidTheme.applyBrightness(Brightness.dark));

    test('text', () {
      expect(GlassLiquidTheme.textPrimary, const Color(0xFFFFFFFF));
      expect(GlassLiquidTheme.textSecondary, const Color(0xFFE4E4E7));
      expect(GlassLiquidTheme.textTertiary, const Color(0xFFA1A1AA));
      expect(GlassLiquidTheme.textDisabled, const Color(0xFF71717A));
    });

    test('accents', () {
      // Named blue, coloured silver: the house has no blue in it, and
      // hundreds of call sites read this name.
      expect(GlassLiquidTheme.accentBlue, const Color(0xFFD4D4D8));
      expect(GlassLiquidTheme.accentGreen, const Color(0xFF10B981));
      expect(GlassLiquidTheme.accentPurple, const Color(0xFF8B5CF6));
      expect(GlassLiquidTheme.accentOrange, const Color(0xFFF59E0B));
      expect(GlassLiquidTheme.accentRed, const Color(0xFFEF4444));
      expect(GlassLiquidTheme.accentPink, const Color(0xFFEC4899));
      expect(GlassLiquidTheme.accentTeal, const Color(0xFF14B8A6));
      expect(GlassLiquidTheme.accentIndigo, const Color(0xFF6366F1));
    });

    test('status', () {
      expect(GlassLiquidTheme.success, const Color(0xFF10B981));
      expect(GlassLiquidTheme.warning, const Color(0xFFF59E0B));
      expect(GlassLiquidTheme.error, const Color(0xFFEF4444));
      expect(GlassLiquidTheme.info, const Color(0xFFA3A3A3));
    });

    test('glass effects', () {
      expect(GlassLiquidTheme.glassBorder, const Color(0xFF4A4A4A));
      expect(GlassLiquidTheme.glassOverlay, const Color(0x1AFFFFFF));
      expect(GlassLiquidTheme.glassShadow, const Color(0x33000000));
      expect(GlassLiquidTheme.glassShadowLarge, const Color(0x66000000));
    });

    test('surfaces, which used to be written inline in the widgets', () {
      expect(GlassLiquidTheme.surfaceWash, Colors.white.withValues(alpha: 0.03));
      expect(
        GlassLiquidTheme.surfaceSunken,
        Colors.white.withValues(alpha: 0.05),
      );
      expect(
        GlassLiquidTheme.surfaceSubtle,
        Colors.white.withValues(alpha: 0.06),
      );
      expect(
        GlassLiquidTheme.surfacePanel,
        Colors.white.withValues(alpha: 0.08),
      );
      expect(GlassLiquidTheme.surfaceChip, Colors.white.withValues(alpha: 0.12));
      expect(
        GlassLiquidTheme.surfaceSelected,
        Colors.white.withValues(alpha: 0.16),
      );
      expect(
        GlassLiquidTheme.surfaceDisabled,
        Colors.white.withValues(alpha: 0.04),
      );
      expect(
        GlassLiquidTheme.surfaceDialog,
        const Color(0xFF141414).withValues(alpha: 0.88),
      );
    });

    test('borders', () {
      expect(GlassLiquidTheme.borderFaint, Colors.white.withValues(alpha: 0.08));
      expect(
        GlassLiquidTheme.borderSubtle,
        Colors.white.withValues(alpha: 0.15),
      );
      expect(
        GlassLiquidTheme.borderStandard,
        Colors.white.withValues(alpha: 0.25),
      );
    });

    test('hover keeps the cream-and-black language', () {
      expect(GlassLiquidTheme.hoverFill, const Color(0xFF10B981));
      expect(GlassLiquidTheme.hoverBorder, const Color(0xFF34D399));
      expect(GlassLiquidTheme.hoverForeground, Colors.black);
      expect(GlassLiquidTheme.hoverForegroundMuted, Colors.black87);
      expect(
        GlassLiquidTheme.hoverSurfaceTint,
        Colors.black.withValues(alpha: 0.08),
      );
    });

    test('text styles still carry the text colours', () {
      expect(GlassLiquidTheme.heading1.color, GlassLiquidTheme.textPrimary);
      expect(GlassLiquidTheme.heading1.fontSize, 32);
      expect(GlassLiquidTheme.bodyMedium.color, GlassLiquidTheme.textSecondary);
      expect(GlassLiquidTheme.caption.color, GlassLiquidTheme.textTertiary);
      expect(GlassLiquidTheme.button.fontWeight, FontWeight.w600);
    });
  });

  group('light is genuinely a different palette', () {
    setUp(() => GlassLiquidTheme.applyBrightness(Brightness.light));

    test('the brightness is reported honestly', () {
      expect(GlassLiquidTheme.brightness, Brightness.light);
      expect(GlassLiquidTheme.isDark, isFalse);
    });

    test('text inverts', () {
      // The cheap assertion that catches a provider which silently stopped
      // pushing: if these ever match dark, nothing is switching.
      expect(GlassLiquidTheme.textPrimary, isNot(const Color(0xFFFFFFFF)));
      expect(GlassLiquidTheme.textPrimary.computeLuminance(), lessThan(0.2));
    });

    test('the page is light and the panels darken it', () {
      expect(
        GlassLiquidTheme.currentBackground.computeLuminance(),
        greaterThan(0.7),
      );
      // A panel in light mode is a wash of black, not of white - the whole
      // reason these are named for their job rather than their value.
      expect(GlassLiquidTheme.surfacePanel.r, 0);
      expect(GlassLiquidTheme.surfacePanel.g, 0);
      expect(GlassLiquidTheme.surfacePanel.b, 0);
    });

    test('hover inverts rather than disappearing', () {
      // The hover green on near-white is a hover state nobody can see. The
      // hue is the constant; the side it sits on flips.
      expect(
        GlassLiquidTheme.hoverFill.computeLuminance(),
        lessThan(0.2),
        reason: 'a light page must go to deep green, not to the light one',
      );
      expect(
        GlassLiquidTheme.hoverForeground.computeLuminance(),
        greaterThan(0.7),
      );
    });

    test('shadows soften rather than inverting', () {
      // Shadows are cast by light. They stay black; only the alpha drops.
      expect(GlassLiquidTheme.glassShadow.r, 0);
      expect(
        GlassLiquidTheme.glassShadow.a,
        lessThan(const Color(0x33000000).a),
      );
    });
  });

  group('print colours never follow the screen', () {
    // The single most damaging plausible mistake in this refactor is routing
    // the PDF colours through the palette and printing every invoice
    // white-on-white, discovered by a customer rather than by CI.
    test('stay put in dark', () {
      GlassLiquidTheme.applyBrightness(Brightness.dark);
      expect(PdfGlassLiquidTheme.textPrimary, const Color(0xFF1F2937));
    });

    test('stay put in light', () {
      GlassLiquidTheme.applyBrightness(Brightness.light);
      expect(PdfGlassLiquidTheme.textPrimary, const Color(0xFF1F2937));
      expect(PdfGlassLiquidTheme.textSecondary, const Color(0xFF374151));
    });
  });

  group('a product can bring its own palette', () {
    test('configure swaps both sides without forking the theme', () {
      // This is how car sales keeps its charcoal look: four colours changed on
      // the shared palette, not a second copy of the file.
      final charcoal = GlassPalettes.neutralDark.copyWith(
        glassPrimary: const Color(0xFF1C1C1C),
        glassSecondary: const Color(0xFF2A2A2A),
        glassAccent: const Color(0xFF3A3A3A),
        // The silver that lives under a token called blue. 385 call sites
        // depend on the name, so the name stays.
        accentBlue: const Color(0xFFD4D4D8),
        info: const Color(0xFFA3A3A3),
      );

      GlassLiquidTheme.configure(dark: charcoal, light: GlassPalettes.neutralLight);
      GlassLiquidTheme.applyBrightness(Brightness.dark);

      expect(GlassLiquidTheme.accentBlue, const Color(0xFFD4D4D8));
      expect(GlassLiquidTheme.glassPrimary, const Color(0xFF1C1C1C));
      // Untouched fields come through unchanged.
      expect(GlassLiquidTheme.textPrimary, const Color(0xFFFFFFFF));
    });

    test('a neutral primary action, which agri and pharma chose on purpose',
        () {
      // Their own comment: "neutral, matching the home cards (no blue)".
      final neutral = GlassPalettes.neutralDark.withNeutralPrimaryAction();
      GlassLiquidTheme.configure(dark: neutral, light: GlassPalettes.neutralLight);
      GlassLiquidTheme.applyBrightness(Brightness.dark);

      expect(
        GlassLiquidTheme.primaryActionFill,
        Colors.white.withValues(alpha: 0.16),
      );
      expect(GlassLiquidTheme.primaryActionFill.b, 1.0, reason: 'not blue');
    });

    test('the default primary action is neutral too, now', () {
      // It used to be the blue accent at 0.25, and withNeutralPrimaryAction
      // was how agri and pharma opted out of it. With no blue left in the
      // house the default *is* the neutral one, so the extension has become
      // a no-op rather than an escape hatch -- kept because it still says
      // what those two products mean, and would matter again if a preset
      // ever brought a coloured action back.
      GlassLiquidTheme.applyBrightness(Brightness.dark);
      expect(
        GlassLiquidTheme.primaryActionFill,
        Colors.white.withValues(alpha: 0.16),
      );
    });
  });
}
