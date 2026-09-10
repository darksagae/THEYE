/**
 * The glass palette, ported from `shared/theye_ui/lib/src/glass_palette.dart`.
 *
 * The point of this file is that a product's web looks like a product's
 * desktop, because it is painting from the same numbers. Every value below is
 * the literal its Dart twin holds, in the same token names — `surfacePanel`,
 * not `white08` — so the two can be diffed by eye and the light palette can
 * answer the same question with a different answer.
 *
 * nsb's `.admin-card` arrived at the same treatment independently (blur,
 * translucent white gradient, hairline border, inset highlight). Rather than
 * copy nsb's slate literals into thirteen webs, this ports THEYE's own, which
 * nsb's design is already a description of.
 */

/** Dart's `Colors.white.withValues(alpha: a)`. */
const white = (a: number) => `rgba(255, 255, 255, ${a})`;
/** Dart's `Colors.black.withValues(alpha: a)`. */
const black = (a: number) => `rgba(0, 0, 0, ${a})`;
/** A hex with an alpha applied, as `const Color(0xFF3B82F6).withValues(...)`. */
const alpha = (hex: string, a: number) => {
  const n = hex.replace("#", "");
  const r = parseInt(n.slice(0, 2), 16);
  const g = parseInt(n.slice(2, 4), 16);
  const b = parseInt(n.slice(4, 6), 16);
  return `rgba(${r}, ${g}, ${b}, ${a})`;
};

/**
 * Named for the job, not the value — the rule the Dart file lives by, and the
 * reason a light panel can be a wash of black under a token whose name would
 * otherwise have to contain "white".
 */
export interface GlassPalette {
  brightness: "light" | "dark";

  background: string;
  glassPrimary: string;
  glassSecondary: string;
  glassAccent: string;
  /**
   * The page-ground wash `.glass-layout` tints itself with — a web-only
   * token, with no Dart twin, because `GlassLiquidTheme` never uses
   * `glassAccent` for a background: on desktop that field is reserved for
   * `ColorScheme.primary` and a button's fill, which is exactly why it must
   * stay dark in charcoal light (`#3F3F46`, white text sits on it). Reusing
   * that same dark value to tint the *page* in light mode painted a black
   * smear across an otherwise white app. For navy this equals `glassAccent`
   * — the two jobs happen to want the same colour there — so navy's wash is
   * unchanged; only charcoal light answers the two questions differently.
   */
  glassWash: string;
  glassBorder: string;
  glassOverlay: string;

  surfaceWash: string;
  surfaceSunken: string;
  surfaceSubtle: string;
  surfacePanel: string;
  surfaceChip: string;
  surfaceSelected: string;
  surfaceDisabled: string;
  surfaceDialog: string;

  borderFaint: string;
  borderSubtle: string;
  borderStandard: string;

  hoverFill: string;
  hoverBorder: string;
  hoverForeground: string;
  hoverForegroundMuted: string;
  hoverSurfaceTint: string;

  primaryActionFill: string;
  primaryActionBorder: string;
  focusAccent: string;

  shadowSoft: string;
  shadowStrong: string;
  shadowDialog: string;
  scrim: string;

  accentBlue: string;
  accentGreen: string;
  accentPurple: string;
  accentOrange: string;
  accentRed: string;
  accentPink: string;
  accentTeal: string;
  accentIndigo: string;

  textPrimary: string;
  textSecondary: string;
  textTertiary: string;
  textDisabled: string;

  success: string;
  warning: string;
  error: string;
  info: string;
}

/** Every token name, so the CSS emitter cannot silently miss one. */
export const TOKENS: (keyof GlassPalette)[] = [
  "background", "glassPrimary", "glassSecondary", "glassAccent", "glassWash",
  "glassBorder", "glassOverlay",
  "surfaceWash", "surfaceSunken", "surfaceSubtle", "surfacePanel",
  "surfaceChip", "surfaceSelected", "surfaceDisabled", "surfaceDialog",
  "borderFaint", "borderSubtle", "borderStandard",
  "hoverFill", "hoverBorder", "hoverForeground", "hoverForegroundMuted",
  "hoverSurfaceTint",
  "primaryActionFill", "primaryActionBorder", "focusAccent",
  "shadowSoft", "shadowStrong", "shadowDialog", "scrim",
  "accentBlue", "accentGreen", "accentPurple", "accentOrange",
  "accentRed", "accentPink", "accentTeal", "accentIndigo",
  "textPrimary", "textSecondary", "textTertiary", "textDisabled",
  "success", "warning", "error", "info",
];

/** navy — no longer worn by any product, kept as the base charcoal is a `copyWith` of. */
export const navyDark: GlassPalette = {
  brightness: "dark",
  background: "#0A0A0A",
  glassPrimary: "#1A1A2E",
  glassSecondary: "#16213E",
  glassAccent: "#2A2A3E",
  glassWash: "#2A2A3E",
  glassBorder: "#4A5568",
  glassOverlay: white(0.102),
  surfaceWash: white(0.03),
  surfaceSunken: white(0.05),
  surfaceSubtle: white(0.06),
  surfacePanel: white(0.08),
  surfaceChip: white(0.12),
  surfaceSelected: white(0.16),
  surfaceDisabled: white(0.04),
  surfaceDialog: alpha("#12141C", 0.88),
  borderFaint: white(0.08),
  borderSubtle: white(0.15),
  borderStandard: white(0.25),
  hoverFill: "#FFFAF0",
  hoverBorder: "#FFF1E6",
  hoverForeground: "#000000",
  hoverForegroundMuted: black(0.87),
  hoverSurfaceTint: black(0.08),
  primaryActionFill: alpha("#3B82F6", 0.25),
  primaryActionBorder: alpha("#3B82F6", 0.6),
  focusAccent: "#3B82F6",
  shadowSoft: black(0.2),
  shadowStrong: black(0.4),
  shadowDialog: black(0.45),
  scrim: black(0.25),
  accentBlue: "#3B82F6",
  accentGreen: "#10B981",
  accentPurple: "#8B5CF6",
  accentOrange: "#F59E0B",
  accentRed: "#EF4444",
  accentPink: "#EC4899",
  accentTeal: "#14B8A6",
  accentIndigo: "#6366F1",
  textPrimary: "#FFFFFF",
  textSecondary: "#E2E8F0",
  textTertiary: "#94A3B8",
  textDisabled: "#64748B",
  success: "#10B981",
  warning: "#F59E0B",
  error: "#EF4444",
  info: "#3B82F6",
};

/**
 * The light twin. The accents step down to their 600 weights: a 500 green on a
 * near-white panel is about 2:1 against the page, which is fine as a fill and
 * unreadable as the label text these are also used for.
 */
export const navyLight: GlassPalette = {
  brightness: "light",
  background: "#F4F6FB",
  glassPrimary: "#FFFFFF",
  glassSecondary: "#E9EDF6",
  glassAccent: "#DCE3F0",
  glassWash: "#DCE3F0",
  glassBorder: "#CBD5E1",
  glassOverlay: black(0.078),
  surfaceWash: black(0.022),
  surfaceSunken: black(0.035),
  surfaceSubtle: black(0.045),
  surfacePanel: black(0.055),
  surfaceChip: black(0.07),
  surfaceSelected: black(0.1),
  surfaceDisabled: black(0.03),
  surfaceDialog: alpha("#F7F8FA", 0.92),
  borderFaint: black(0.06),
  borderSubtle: black(0.1),
  borderStandard: black(0.14),
  hoverFill: "#2A2418",
  hoverBorder: "#3D3423",
  hoverForeground: "#FFF8EC",
  hoverForegroundMuted: alpha("#FFF8EC", 0.72),
  hoverSurfaceTint: white(0.12),
  primaryActionFill: alpha("#2563EB", 0.18),
  primaryActionBorder: alpha("#2563EB", 0.55),
  focusAccent: "#2563EB",
  shadowSoft: black(0.078),
  shadowStrong: black(0.141),
  shadowDialog: black(0.18),
  scrim: black(0.12),
  accentBlue: "#2563EB",
  accentGreen: "#059669",
  accentPurple: "#7C3AED",
  accentOrange: "#B45309",
  accentRed: "#DC2626",
  accentPink: "#DB2777",
  accentTeal: "#0D9488",
  accentIndigo: "#4F46E5",
  textPrimary: "#0F172A",
  textSecondary: "#1E293B",
  textTertiary: "#475569",
  textDisabled: "#94A3B8",
  success: "#059669",
  warning: "#B45309",
  error: "#DC2626",
  info: "#2563EB",
};

/**
 * charcoal — THEYE's black-and-white identity, car sales' own first and now
 * every product's.
 *
 * Ported from `car_sales_system/desktop_app/lib/theme/charcoal_palette.dart`,
 * which is itself a `copyWith` on navy. Keeping that shape here is what makes
 * a product's drift data with a name rather than a second copy of the theme.
 */
export const charcoalDark: GlassPalette = {
  ...navyDark,
  glassPrimary: "#1C1C1C",
  glassSecondary: "#2A2A2A",
  glassAccent: "#3A3A3A",
  // Same value as glassAccent above: on a near-black background a dark grey
  // wash is already right, so dark mode's ground is unchanged by glassWash
  // existing at all. Left un-overridden it would fall through to navyDark's
  // `...navyDark` spread and paint charcoal's dark mode with navy's blue.
  glassWash: "#3A3A3A",
  accentBlue: "#D4D4D8",
  primaryActionFill: white(0.16),
  primaryActionBorder: white(0.42),
  focusAccent: "#D4D4D8",
  // Named blue, coloured silver; `info` is its own mid grey.
  info: "#A3A3A3",
};

export const charcoalLight: GlassPalette = {
  ...navyLight,
  background: "#F5F5F5",
  glassPrimary: "#FFFFFF",
  glassSecondary: "#EBEBEB",
  glassAccent: "#3F3F46",
  // glassAccent stays that dark on purpose (see the interface doc comment on
  // glassWash) — it is the elevated button's fill. The page ground needs a
  // different answer: the same pale warm grey as glassBorder, light enough
  // that the diagonal wash under the cards reads as "car sales' grey", not
  // as a shadow.
  glassWash: "#D4D4D8",
  glassBorder: "#D4D4D8",
  accentBlue: "#52525B",
  primaryActionFill: black(0.1),
  primaryActionBorder: black(0.28),
  focusAccent: "#52525B",
  info: "#52525B",
};

/** A product's identity: which pair of palettes it paints from. */
export interface GlassTheme {
  light: GlassPalette;
  dark: GlassPalette;
}

export const navy: GlassTheme = { light: navyLight, dark: navyDark };
export const charcoal: GlassTheme = { light: charcoalLight, dark: charcoalDark };

/**
 * Which theme each product's web wears, keyed by the directory it lives in.
 *
 * Every product wears charcoal — THEYE's black-and-white identity. Car sales
 * wore it first; the rest followed rather than staying the odd ones out in
 * blue. `navy` stays defined (charcoal's palettes are a `copyWith` on it,
 * and it is exercised in tests) but no product is wired to it anymore.
 *
 * `movie_box` is absent on purpose: it has no cloud replica and no web.
 */
export const PRODUCT_THEMES: Record<string, GlassTheme> = {
  agri_pos: charcoal,
  campus_manager: charcoal,
  car_sales_system: charcoal,
  excel_pos: charcoal,
  membership_manager: charcoal,
  pharma_pos: charcoal,
  produce_system: charcoal,
  property_manager: charcoal,
  restaurant_manager: charcoal,
  school_manager: charcoal,
  secondary_manager: charcoal,
  social_manager: charcoal,
  supermarket_pos: charcoal,
};

/**
 * A product web that names a product nobody has heard of would otherwise get
 * charcoal and look right, and the mistake would surface as a silently wrong
 * identity months later.
 */
export function themeForProduct(product: string): GlassTheme {
  const theme = PRODUCT_THEMES[product];
  if (!theme) {
    throw new Error(
      `No glass theme for "${product}". Add it to PRODUCT_THEMES, or check ` +
        `the spelling against the product's directory name.`,
    );
  }
  return theme;
}
