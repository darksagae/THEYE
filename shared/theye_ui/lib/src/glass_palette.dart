import 'package:flutter/material.dart';

/// Every colour the glass design system paints, for one brightness.
///
/// This exists because [GlassLiquidTheme] held its colours as `static const`,
/// which is a promise that they never change — and light mode is precisely the
/// requirement that they change. Rather than make forty fields mutable and
/// hope every one gets assigned, the whole set moves here as immutable data
/// and the theme swaps one reference.
///
/// Two rules this file lives by:
///
///  * **The dark values are the values that shipped.** Every one is the exact
///    literal it replaced, whether it came from a named constant or from a
///    `Colors.white.withValues(alpha: 0.08)` written inline in a widget. There
///    is a test asserting each one, because a palette that quietly shifts a
///    shade is worse than no palette.
///  * **A token is named for its job, not its value.** `surfacePanel`, not
///    `white08`. That is what lets the light palette answer the same question
///    with a different answer — a panel in light mode is a wash of *black*,
///    and no name containing "white" could survive that.
@immutable
class GlassPalette {
  GlassPalette({
    required this.brightness,
    required this.background,
    required this.glassPrimary,
    required this.glassSecondary,
    required this.glassAccent,
    required this.glassBorder,
    required this.glassOverlay,
    required this.surfaceWash,
    required this.surfaceSunken,
    required this.surfaceSubtle,
    required this.surfacePanel,
    required this.surfaceChip,
    required this.surfaceSelected,
    required this.surfaceDisabled,
    required this.surfaceDialog,
    required this.borderFaint,
    required this.borderSubtle,
    required this.borderStandard,
    required this.hoverFill,
    required this.hoverBorder,
    required this.hoverForeground,
    required this.hoverForegroundMuted,
    required this.hoverSurfaceTint,
    required this.primaryActionFill,
    required this.primaryActionBorder,
    required this.focusAccent,
    required this.shadowSoft,
    required this.shadowStrong,
    required this.shadowDialog,
    required this.scrim,
    required this.accentBlue,
    required this.accentGreen,
    required this.accentPurple,
    required this.accentOrange,
    required this.accentRed,
    required this.accentPink,
    required this.accentTeal,
    required this.accentIndigo,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.textDisabled,
    required this.success,
    required this.warning,
    required this.error,
    required this.info,
  })  : heading1 = TextStyle(
          fontSize: 32,
          fontWeight: FontWeight.bold,
          color: textPrimary,
          height: 1.2,
        ),
        heading2 = TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.bold,
          color: textPrimary,
          height: 1.3,
        ),
        heading3 = TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: textPrimary,
          height: 1.4,
        ),
        bodyLarge = TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.normal,
          color: textSecondary,
          height: 1.5,
        ),
        bodyMedium = TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.normal,
          color: textSecondary,
          height: 1.5,
        ),
        bodySmall = TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.normal,
          color: textSecondary,
          height: 1.4,
        ),
        caption = TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.normal,
          color: textTertiary,
          height: 1.3,
        ),
        button = TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: textPrimary,
          height: 1.2,
        );

  final Brightness brightness;

  /// The page behind everything, and the two gradient stops painted on it.
  ///
  /// These four are the ones `ThemeProvider` overwrites per preset and per
  /// hue/depth setting; the palette supplies the starting point. [glassAccent]
  /// is deliberately never overwritten — see `GlassLiquidTheme.glassAccent`.
  final Color background, glassPrimary, glassSecondary, glassAccent;

  final Color glassBorder, glassOverlay;

  /// The frosted surfaces, lightest to heaviest.
  ///
  /// Six steps rather than the ten alpha values found scattered through the
  /// widgets: 0.04 and 0.10 and 0.14 were drift, not design, and each now
  /// snaps to its nearest neighbour.
  final Color surfaceWash,
      surfaceSunken,
      surfaceSubtle,
      surfacePanel,
      surfaceChip,
      surfaceSelected,
      surfaceDisabled;

  /// Denser than a panel on purpose: a dialog has to read as sitting above the
  /// page rather than being part of it.
  final Color surfaceDialog;

  final Color borderFaint, borderSubtle, borderStandard;

  /// The hover language, and the only role that genuinely inverts.
  ///
  /// Dark mode: a card goes green and its text flips to black. In light mode
  /// that same green on near-white is a hover state you cannot see, so the
  /// constant is the *hue* and the side it sits on flips: a light page goes
  /// to a deep green with pale green text.
  ///
  /// It was a cream before the house dropped blue and settled on greys.
  /// Against a neutral palette cream reads as one more off-white; the green
  /// is the one colour left that says "the pointer is here" without saying
  /// anything else.
  final Color hoverFill,
      hoverBorder,
      hoverForeground,
      hoverForegroundMuted,
      hoverSurfaceTint;

  /// The primary action in a dialog.
  ///
  /// A token rather than a hardcoded accent because two products disagree on
  /// purpose. agri and pharma make it neutral white, with the same comment in
  /// both — *"neutral, matching the home cards (no blue)"* — while the others
  /// use the accent. Both are defensible, so the theme carries the answer
  /// instead of the widget assuming one, and car sales' charcoal gets a
  /// sensible value for free rather than a blue that does not belong in it.
  final Color primaryActionFill, primaryActionBorder;

  /// What a text field does when the cursor is in it — the floating label and
  /// the focus ring.
  ///
  /// The accent by default. pharma_pos draws these in plain white instead,
  /// the same instinct behind its neutral primary button, so it is a token for
  /// the same reason: the theme should carry a product's answer rather than
  /// the widget assuming one.
  final Color focusAccent;

  /// Shadows are cast by light and stay black in both brightnesses; only the
  /// alpha drops, because a heavy shadow on a white page reads as dirt.
  final Color shadowSoft, shadowStrong, shadowDialog, scrim;

  final Color accentBlue,
      accentGreen,
      accentPurple,
      accentOrange,
      accentRed,
      accentPink,
      accentTeal,
      accentIndigo;

  final Color textPrimary, textSecondary, textTertiary, textDisabled;
  final Color success, warning, error, info;

  /// Built from the text colours at construction, so a screen reading
  /// `GlassLiquidTheme.caption` gets the current brightness without every call
  /// site allocating a TextStyle.
  final TextStyle heading1,
      heading2,
      heading3,
      bodyLarge,
      bodyMedium,
      bodySmall,
      caption,
      button;


  /// A palette that differs from this one in a few places.
  ///
  /// How a product keeps a look of its own without a second copy of the file:
  /// car sales' charcoal is `neutralDark.copyWith(...)` with a few colours
  /// changed,
  /// and agri and pharma keep their neutral primary action the same way.
  GlassPalette copyWith({
    Brightness? brightness,
    Color? background,
    Color? glassPrimary,
    Color? glassSecondary,
    Color? glassAccent,
    Color? glassBorder,
    Color? glassOverlay,
    Color? surfaceWash,
    Color? surfaceSunken,
    Color? surfaceSubtle,
    Color? surfacePanel,
    Color? surfaceChip,
    Color? surfaceSelected,
    Color? surfaceDisabled,
    Color? surfaceDialog,
    Color? borderFaint,
    Color? borderSubtle,
    Color? borderStandard,
    Color? hoverFill,
    Color? hoverBorder,
    Color? hoverForeground,
    Color? hoverForegroundMuted,
    Color? hoverSurfaceTint,
    Color? primaryActionFill,
    Color? primaryActionBorder,
    Color? focusAccent,
    Color? shadowSoft,
    Color? shadowStrong,
    Color? shadowDialog,
    Color? scrim,
    Color? accentBlue,
    Color? accentGreen,
    Color? accentPurple,
    Color? accentOrange,
    Color? accentRed,
    Color? accentPink,
    Color? accentTeal,
    Color? accentIndigo,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? textDisabled,
    Color? success,
    Color? warning,
    Color? error,
    Color? info,
  }) {
    return GlassPalette(
        brightness: brightness ?? this.brightness,
        background: background ?? this.background,
        glassPrimary: glassPrimary ?? this.glassPrimary,
        glassSecondary: glassSecondary ?? this.glassSecondary,
        glassAccent: glassAccent ?? this.glassAccent,
        glassBorder: glassBorder ?? this.glassBorder,
        glassOverlay: glassOverlay ?? this.glassOverlay,
        surfaceWash: surfaceWash ?? this.surfaceWash,
        surfaceSunken: surfaceSunken ?? this.surfaceSunken,
        surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
        surfacePanel: surfacePanel ?? this.surfacePanel,
        surfaceChip: surfaceChip ?? this.surfaceChip,
        surfaceSelected: surfaceSelected ?? this.surfaceSelected,
        surfaceDisabled: surfaceDisabled ?? this.surfaceDisabled,
        surfaceDialog: surfaceDialog ?? this.surfaceDialog,
        borderFaint: borderFaint ?? this.borderFaint,
        borderSubtle: borderSubtle ?? this.borderSubtle,
        borderStandard: borderStandard ?? this.borderStandard,
        hoverFill: hoverFill ?? this.hoverFill,
        hoverBorder: hoverBorder ?? this.hoverBorder,
        hoverForeground: hoverForeground ?? this.hoverForeground,
        hoverForegroundMuted: hoverForegroundMuted ?? this.hoverForegroundMuted,
        hoverSurfaceTint: hoverSurfaceTint ?? this.hoverSurfaceTint,
        primaryActionFill: primaryActionFill ?? this.primaryActionFill,
        primaryActionBorder: primaryActionBorder ?? this.primaryActionBorder,
        focusAccent: focusAccent ?? this.focusAccent,
        shadowSoft: shadowSoft ?? this.shadowSoft,
        shadowStrong: shadowStrong ?? this.shadowStrong,
        shadowDialog: shadowDialog ?? this.shadowDialog,
        scrim: scrim ?? this.scrim,
        accentBlue: accentBlue ?? this.accentBlue,
        accentGreen: accentGreen ?? this.accentGreen,
        accentPurple: accentPurple ?? this.accentPurple,
        accentOrange: accentOrange ?? this.accentOrange,
        accentRed: accentRed ?? this.accentRed,
        accentPink: accentPink ?? this.accentPink,
        accentTeal: accentTeal ?? this.accentTeal,
        accentIndigo: accentIndigo ?? this.accentIndigo,
        textPrimary: textPrimary ?? this.textPrimary,
        textSecondary: textSecondary ?? this.textSecondary,
        textTertiary: textTertiary ?? this.textTertiary,
        textDisabled: textDisabled ?? this.textDisabled,
        success: success ?? this.success,
        warning: warning ?? this.warning,
        error: error ?? this.error,
        info: info ?? this.info,
    );
  }

  bool get isDark => brightness == Brightness.dark;
}

/// The palettes the products actually use.
///
/// A product picks a pair — one dark, one light — at startup via
/// `GlassLiquidTheme.configure`. That is what lets car sales keep the charcoal
/// look it has always had without forking a line of shared code: the drift
/// becomes data with a name, not a second copy of the theme.
class GlassPalettes {
  GlassPalettes._();

  // ------------------------------------------------------------- neutral
  //
  // The default, and what every product ships with.
  //
  // These were navy: panels at 0xFF1A1A2E over 0xFF16213E, a slate border,
  // blue-grey text, and a 0xFF3B82F6 that filled every selected chip, focus
  // ring and primary action. The house has no blue in it, so the hues are
  // gone and the greys they were tinting are left: the two themes are dark
  // and light, not dark-blue and light-blue. `accentBlue` keeps its name
  // and carries a silver, because hundreds of call sites read that name;
  // car sales reached the same values first, in its own charcoal palette.

  static final GlassPalette neutralDark = GlassPalette(
    brightness: Brightness.dark,
    background: const Color(0xFF0A0A0A),
    glassPrimary: const Color(0xFF1C1C1C),
    glassSecondary: const Color(0xFF2A2A2A),
    glassAccent: const Color(0xFF3A3A3A),
    glassBorder: const Color(0xFF4A4A4A),
    glassOverlay: const Color(0x1AFFFFFF),
    surfaceWash: Colors.white.withValues(alpha: 0.03),
    surfaceSunken: Colors.white.withValues(alpha: 0.05),
    surfaceSubtle: Colors.white.withValues(alpha: 0.06),
    surfacePanel: Colors.white.withValues(alpha: 0.08),
    surfaceChip: Colors.white.withValues(alpha: 0.12),
    surfaceSelected: Colors.white.withValues(alpha: 0.16),
    surfaceDisabled: Colors.white.withValues(alpha: 0.04),
    surfaceDialog: const Color(0xFF141414).withValues(alpha: 0.88),
    borderFaint: Colors.white.withValues(alpha: 0.08),
    borderSubtle: Colors.white.withValues(alpha: 0.15),
    borderStandard: Colors.white.withValues(alpha: 0.25),
    hoverFill: const Color(0xFF10B981),
    hoverBorder: const Color(0xFF34D399),
    hoverForeground: Colors.black,
    hoverForegroundMuted: Colors.black87,
    hoverSurfaceTint: Colors.black.withValues(alpha: 0.08),
    primaryActionFill: Colors.white.withValues(alpha: 0.16),
    primaryActionBorder: Colors.white.withValues(alpha: 0.42),
    focusAccent: const Color(0xFFD4D4D8),
    shadowSoft: const Color(0x33000000),
    shadowStrong: const Color(0x66000000),
    shadowDialog: Colors.black.withValues(alpha: 0.45),
    scrim: Colors.black.withValues(alpha: 0.25),
    accentBlue: const Color(0xFFD4D4D8),
    accentGreen: const Color(0xFF10B981),
    accentPurple: const Color(0xFF8B5CF6),
    accentOrange: const Color(0xFFF59E0B),
    accentRed: const Color(0xFFEF4444),
    accentPink: const Color(0xFFEC4899),
    accentTeal: const Color(0xFF14B8A6),
    accentIndigo: const Color(0xFF6366F1),
    textPrimary: const Color(0xFFFFFFFF),
    textSecondary: const Color(0xFFE4E4E7),
    textTertiary: const Color(0xFFA1A1AA),
    textDisabled: const Color(0xFF71717A),
    success: const Color(0xFF10B981),
    warning: const Color(0xFFF59E0B),
    error: const Color(0xFFEF4444),
    info: const Color(0xFFA3A3A3),
  );

  /// The light twin.
  ///
  /// The accents step down to their 600 weights rather than staying at 500.
  /// A 500 green on a near-white panel is about 2:1 against the page, which is
  /// fine as a fill and unreadable as the label text these are also used for —
  /// and the same file already carries those exact darker values for print, in
  /// [PdfGlassLiquidTheme].
  static final GlassPalette neutralLight = GlassPalette(
    brightness: Brightness.light,
    background: const Color(0xFFF5F5F5),
    glassPrimary: const Color(0xFFFFFFFF),
    glassSecondary: const Color(0xFFEBEBEB),
    glassAccent: const Color(0xFFE0E0E0),
    glassBorder: const Color(0xFFD4D4D8),
    glassOverlay: const Color(0x14000000),
    surfaceWash: Colors.black.withValues(alpha: 0.022),
    surfaceSunken: Colors.black.withValues(alpha: 0.035),
    surfaceSubtle: Colors.black.withValues(alpha: 0.045),
    surfacePanel: Colors.black.withValues(alpha: 0.055),
    surfaceChip: Colors.black.withValues(alpha: 0.07),
    surfaceSelected: Colors.black.withValues(alpha: 0.10),
    surfaceDisabled: Colors.black.withValues(alpha: 0.03),
    surfaceDialog: const Color(0xFFF8F8F8).withValues(alpha: 0.92),
    borderFaint: Colors.black.withValues(alpha: 0.06),
    borderSubtle: Colors.black.withValues(alpha: 0.10),
    borderStandard: Colors.black.withValues(alpha: 0.14),
    hoverFill: const Color(0xFF064E3B),
    hoverBorder: const Color(0xFF065F46),
    hoverForeground: const Color(0xFFECFDF5),
    hoverForegroundMuted: const Color(0xFFECFDF5).withValues(alpha: 0.72),
    hoverSurfaceTint: Colors.white.withValues(alpha: 0.12),
    primaryActionFill: Colors.black.withValues(alpha: 0.10),
    primaryActionBorder: Colors.black.withValues(alpha: 0.28),
    focusAccent: const Color(0xFF52525B),
    shadowSoft: const Color(0x14000000),
    shadowStrong: const Color(0x24000000),
    shadowDialog: Colors.black.withValues(alpha: 0.18),
    scrim: Colors.black.withValues(alpha: 0.12),
    accentBlue: const Color(0xFF52525B),
    accentGreen: const Color(0xFF059669),
    accentPurple: const Color(0xFF7C3AED),
    accentOrange: const Color(0xFFB45309),
    accentRed: const Color(0xFFDC2626),
    accentPink: const Color(0xFFDB2777),
    accentTeal: const Color(0xFF0D9488),
    accentIndigo: const Color(0xFF4F46E5),
    textPrimary: const Color(0xFF18181B),
    textSecondary: const Color(0xFF27272A),
    textTertiary: const Color(0xFF52525B),
    textDisabled: const Color(0xFFA1A1AA),
    success: const Color(0xFF059669),
    warning: const Color(0xFFB45309),
    error: const Color(0xFFDC2626),
    info: const Color(0xFF52525B),
  );
}

/// Palette adjustments a product can apply without forking the file.
extension GlassPaletteVariants on GlassPalette {
  /// The primary dialog action drawn in plain glass rather than the accent.
  ///
  /// agri_pos and pharma_pos both chose this deliberately, with the same
  /// comment in each: *"Brighter white glass than a secondary button, so the
  /// primary action still stands out — neutral, matching the home cards (no
  /// blue)."* Keeping that choice is why `primaryActionFill` is a token at all.
  GlassPalette withNeutralPrimaryAction() => copyWith(
        primaryActionFill: isDark
            ? Colors.white.withValues(alpha: 0.16)
            : Colors.black.withValues(alpha: 0.10),
        primaryActionBorder: isDark
            ? Colors.white.withValues(alpha: 0.42)
            : Colors.black.withValues(alpha: 0.28),
        focusAccent: isDark
            ? Colors.white.withValues(alpha: 0.70)
            : Colors.black.withValues(alpha: 0.55),
      );
}
