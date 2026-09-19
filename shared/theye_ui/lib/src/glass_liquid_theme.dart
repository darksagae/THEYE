import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'glass_palette.dart';

/// Global theme class for Glass Liquid UI design system
/// Provides consistent colors, spacing, and styling across the app
class GlassLiquidTheme {
  // Private constructor to prevent instantiation
  GlassLiquidTheme._();

  // ========== THE PALETTE ==========
  //
  // Every colour below reads from one swappable [GlassPalette]. They were
  // `static const` until light mode needed them not to be; the names and the
  // dark values are unchanged, so the roughly one thousand call sites reading
  // `GlassLiquidTheme.accentBlue` never noticed.

  static GlassPalette _palette = GlassPalettes.neutralDark;
  static GlassPalette _dark = GlassPalettes.neutralDark;
  static GlassPalette _light = GlassPalettes.neutralLight;

  /// Which pair of palettes this product uses. Call once, before `runApp`.
  ///
  /// This is how a product keeps a look of its own without forking the theme:
  /// car sales hands over its charcoal pair and gets exactly the appearance it
  /// has always had, from the same shared code everything else runs.
  static void configure({
    required GlassPalette dark,
    required GlassPalette light,
  }) {
    _dark = dark;
    _light = light;
    _palette = _palette.isDark ? dark : light;
    _resetBackgroundsFromPalette();
  }

  /// Swap to the other brightness. Called by `ThemeProvider`, which owns the
  /// decision of *which* brightness that is.
  static void applyBrightness(Brightness brightness) {
    final next = brightness == Brightness.dark ? _dark : _light;
    if (identical(next, _palette)) return;
    _palette = next;
    _resetBackgroundsFromPalette();
  }

  static Brightness get brightness => _palette.brightness;
  static bool get isDark => _palette.isDark;

  /// The four the provider overwrites, reset to whatever the new palette says.
  ///
  /// Without this, flipping to light leaves the page painted the dark
  /// background until the provider happens to push its own colours — which
  /// looks exactly like the switch not working.
  static void _resetBackgroundsFromPalette() {
    _currentBackground = _palette.background;
    _glassPrimary = _palette.glassPrimary;
    _glassSecondary = _palette.glassSecondary;
    _glassAccent = _palette.glassAccent;
  }

  // Background Colors (Dynamic - updated by ThemeProvider)
  static Color _currentBackground = GlassPalettes.neutralDark.background;
  static Color _glassPrimary = GlassPalettes.neutralDark.glassPrimary;
  static Color _glassSecondary = GlassPalettes.neutralDark.glassSecondary;
  static Color _glassAccent = GlassPalettes.neutralDark.glassAccent;

  // Glass Effect Colors
  static Color get glassBorder => _palette.glassBorder;
  static Color get glassOverlay => _palette.glassOverlay;
  static Color get glassShadow => _palette.shadowSoft;
  static Color get glassShadowLarge => _palette.shadowStrong;

  // Backdrop Filter
  static ImageFilter get backdropBlur => ImageFilter.blur(sigmaX: 16, sigmaY: 16);

  // ========== SURFACES ==========
  //
  // What the widgets used to write inline as `Colors.white.withValues(...)`,
  // which is a sentence that cannot be said in light mode.

  static Color get surfaceWash => _palette.surfaceWash;
  static Color get surfaceSunken => _palette.surfaceSunken;
  static Color get surfaceSubtle => _palette.surfaceSubtle;
  static Color get surfacePanel => _palette.surfacePanel;
  static Color get surfaceChip => _palette.surfaceChip;
  static Color get surfaceSelected => _palette.surfaceSelected;
  static Color get surfaceDisabled => _palette.surfaceDisabled;
  static Color get surfaceDialog => _palette.surfaceDialog;

  static Color get borderFaint => _palette.borderFaint;
  static Color get borderSubtle => _palette.borderSubtle;
  static Color get borderStandard => _palette.borderStandard;

  /// The hover language. See [GlassPalette.hoverFill] for why this is the one
  /// role that genuinely inverts between brightnesses.
  static Color get hoverFill => _palette.hoverFill;
  static Color get hoverBorder => _palette.hoverBorder;
  static Color get hoverForeground => _palette.hoverForeground;
  static Color get hoverForegroundMuted => _palette.hoverForegroundMuted;
  static Color get hoverSurfaceTint => _palette.hoverSurfaceTint;

  /// The primary dialog action. See [GlassPalette.primaryActionFill].
  static Color get primaryActionFill => _palette.primaryActionFill;
  static Color get primaryActionBorder => _palette.primaryActionBorder;

  /// The floating label and focus ring on a text field.
  static Color get focusAccent => _palette.focusAccent;

  static Color get shadowDialog => _palette.shadowDialog;
  static Color get scrim => _palette.scrim;

  // Accent Colors
  static Color get accentBlue => _palette.accentBlue;
  static Color get accentGreen => _palette.accentGreen;
  static Color get accentPurple => _palette.accentPurple;
  static Color get accentOrange => _palette.accentOrange;
  static Color get accentRed => _palette.accentRed;
  static Color get accentPink => _palette.accentPink;
  static Color get accentTeal => _palette.accentTeal;
  static Color get accentIndigo => _palette.accentIndigo;

  // Text Colors
  static Color get textPrimary => _palette.textPrimary;
  static Color get textSecondary => _palette.textSecondary;
  static Color get textTertiary => _palette.textTertiary;
  static Color get textDisabled => _palette.textDisabled;

  // Status Colors
  static Color get success => _palette.success;
  static Color get warning => _palette.warning;
  static Color get error => _palette.error;
  static Color get info => _palette.info;

  // ========== SPACING ==========
  static const double spacingXSmall = 4.0;
  static const double spacingSmall = 8.0;
  static const double spacingMedium = 16.0;
  static const double spacingLarge = 24.0;
  static const double spacingXLarge = 32.0;
  static const double spacingXXLarge = 48.0;

  // ========== BORDER RADIUS ==========
  static const double radiusSmall = 8.0;
  static const double radiusMedium = 16.0;
  static const double radiusLarge = 20.0;
  static const double radiusXLarge = 28.0;
  static const double radiusXXLarge = 36.0;

  // ========== TEXT STYLES ==========
  //
  // Built once per palette rather than per read, so a screen reading
  // `GlassLiquidTheme.caption` three hundred times does three hundred field
  // reads and no allocations.

  static TextStyle get heading1 => _palette.heading1;
  static TextStyle get heading2 => _palette.heading2;
  static TextStyle get heading3 => _palette.heading3;
  static TextStyle get bodyLarge => _palette.bodyLarge;
  static TextStyle get bodyMedium => _palette.bodyMedium;
  static TextStyle get bodySmall => _palette.bodySmall;
  static TextStyle get caption => _palette.caption;
  static TextStyle get button => _palette.button;

  // ========== GLASS EFFECTS ==========
  static BoxDecoration get glassDecoration => BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        glassPrimary.withValues(alpha: 0.8),
        glassSecondary.withValues(alpha: 0.6),
      ],
    ),
    borderRadius: BorderRadius.circular(radiusLarge),
    border: Border.all(
      color: glassBorder.withValues(alpha: 0.3),
      width: 1,
    ),
    boxShadow: [
      BoxShadow(
        color: glassShadow,
        blurRadius: 28,
        offset: const Offset(0, 10),
      ),
    ],
  );

  static BoxDecoration get glassCardDecoration => BoxDecoration(
    color: glassPrimary.withValues(alpha: 0.72),
    borderRadius: BorderRadius.circular(radiusXLarge),
    border: Border.all(
      color: glassBorder.withValues(alpha: 0.2),
      width: 1,
    ),
    boxShadow: [
      BoxShadow(
        color: glassShadow,
        blurRadius: 20,
        offset: const Offset(0, 6),
      ),
    ],
  );

  static LinearGradient get glassGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      glassPrimary.withValues(alpha: 0.8),
      glassSecondary.withValues(alpha: 0.6),
    ],
  );

  // ========== GETTERS FOR DYNAMIC COLORS ==========
  static Color get currentBackground => _currentBackground;
  static Color get glassPrimary => _glassPrimary;
  static Color get glassSecondary => _glassSecondary;
  static Color get glassAccent => _glassAccent;

  // ========== DYNAMIC COLOR UPDATES ==========
  
  /// Updates the background colours dynamically. Called by ThemeProvider.
  ///
  /// The argument names do not line up with the field names, and that is
  /// deliberate — do not "fix" it. ThemeProvider supplies three *background*
  /// colours; this class has three slots that actually get painted:
  ///
  ///   primary   -> _currentBackground  the page behind everything
  ///   secondary -> _glassPrimary       first stop of the glass gradient
  ///   accent    -> _glassSecondary     second stop of the glass gradient
  ///
  /// See [glassDecoration], which blends _glassPrimary into _glassSecondary.
  /// Re-pointing these at the same-named fields shifts both gradient stops and
  /// changes how every screen looks.
  ///
  /// [_glassAccent] is intentionally not assigned, and that is load-bearing
  /// rather than an oversight. car_sales_system reads [glassAccent] five times
  /// — for `primaryColor`, `ColorScheme.primary` and the default button
  /// background — so leaving it pinned to the palette's value is what keeps
  /// that product charcoal whichever preset is selected. Assigning it here
  /// would make its buttons follow the hue slider.
  static void updateBackgroundColors({
    Color? primary,
    Color? secondary,
    Color? accent,
  }) {
    if (primary != null) _currentBackground = primary;
    if (secondary != null) _glassPrimary = secondary;
    if (accent != null) _glassSecondary = accent;
  }

  /// The `ThemeData` a product hands to `MaterialApp`.
  ///
  /// Thirteen `main.dart` files each wrote out the same object with
  /// `brightness: Brightness.dark` hardcoded twice, which is thirteen places
  /// to miss when light mode arrives. A product that needs more than this —
  /// car sales adds button and input themes — can still build its own; this
  /// is the common case, not a mandate.
  static ThemeData materialTheme(Brightness brightness) {
    final palette = brightness == Brightness.dark ? _dark : _light;
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: palette.background,
      colorScheme: ColorScheme.fromSeed(
        seedColor: palette.accentBlue,
        brightness: brightness,
      ),
    );
    return base.copyWith(
      // Poppins for the text the glass widgets do not style themselves.
      //
      // Every glass widget sets `GoogleFonts.poppins` on its own labels, but
      // the text they are *given* does not go through them: the cells handed
      // to GlassDataTable, the child of a GlassButton, the title on a
      // GlassCard. Those inherit the Material text theme, which was Roboto —
      // so a table has drawn Poppins headings over Roboto rows in every
      // product since this package existed. The gallery goldens show it.
      textTheme: GoogleFonts.poppinsTextTheme(base.textTheme),
    );
  }

  /// Resets to default theme colors.
  ///
  /// Also restores the default palette pair and returns to dark. Tests call
  /// this in `tearDown`; without the palette reset, a test that flipped to
  /// light would leak that brightness into every test after it.
  static void resetToDefault() {
    _dark = GlassPalettes.neutralDark;
    _light = GlassPalettes.neutralLight;
    _palette = _dark;
    _resetBackgroundsFromPalette();
  }
}

/// PDF-specific theme colors for PDF generation
class PdfGlassLiquidTheme {
  // Private constructor to prevent instantiation
  PdfGlassLiquidTheme._();

  // PDF Color variants (darker for better print contrast)
  static const Color accentBlue50 = Color(0xFFEFF6FF);
  static const Color accentBlue100 = Color(0xFFDBEAFE);
  static const Color accentBlue200 = Color(0xFFBFDBFE);
  static const Color accentBlue300 = Color(0xFF93C5FD);
  static const Color accentBlue400 = Color(0xFF60A5FA);
  static const Color accentBlue500 = Color(0xFF3B82F6);
  static const Color accentBlue600 = Color(0xFF2563EB);
  static const Color accentBlue700 = Color(0xFF1D4ED8);
  static const Color accentBlue800 = Color(0xFF1E40AF);
  static const Color accentBlue900 = Color(0xFF1E3A8A);

  // Text colors for PDF
  static const Color textPrimary = Color(0xFF1F2937);
  static const Color textSecondary = Color(0xFF374151);
  static const Color textTertiary = Color(0xFF6B7280);
}