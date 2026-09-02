/**
 * Turning a palette into the custom properties `glass.css` paints from.
 *
 * The three-state rule the artifact and web platform both need: an explicit
 * choice stamps `data-theme` on the root, and the default — system — stamps
 * nothing, so only `prefers-color-scheme` separates the two. A colour whose
 * only definition lives inside a media query is a colour that disappears for
 * somebody, so the light palette is defined on bare `:root` and the dark one
 * redefines the same names twice: once under the media query (guarded so an
 * explicit light choice wins) and once under `[data-theme="dark"]`.
 */

import { TOKENS, type GlassPalette, type GlassTheme } from "./palette.ts";

/**
 * `surfacePanel` -> `--glass-surface-panel`.
 *
 * The five tokens whose Dart names already begin with `glass` lose it, so the
 * result reads `--glass-primary` rather than `--glass-glass-primary`. Nothing
 * collides: no other token is called `primary`, `secondary`, `accent`,
 * `border` or `overlay` on its own.
 */
export function cssName(token: string): string {
  const bare = token.startsWith("glass")
    ? token[5].toLowerCase() + token.slice(6)
    : token;
  return "--glass-" + bare.replace(/[A-Z]/g, (c) => "-" + c.toLowerCase());
}

function block(palette: GlassPalette, indent = "  "): string {
  const lines = TOKENS.map((t) => `${indent}${cssName(t)}: ${palette[t]};`);
  for (const t of TEXT_TOKENS) {
    lines.push(
      `${indent}${cssName(t)}-text: ` +
        `${readableOn(palette[t], palette.glassPrimary)};`,
    );
  }
  return lines.join("\n");
}

/**
 * The whole `:root` rule set for a product, ready to drop in a `<style>` or a
 * `globals.css`.
 *
 * Emitted rather than hand-written because there are 45 tokens and three
 * places each must appear; a hand-written copy drifts on the first token added
 * and the drift shows up only in one brightness.
 */
export function themeCss(theme: GlassTheme): string {
  return [
    ":root {",
    "  color-scheme: light dark;",
    block(theme.light),
    "}",
    "",
    "@media (prefers-color-scheme: dark) {",
    '  :root:not([data-theme="light"]) {',
    block(theme.dark, "    "),
    "  }",
    "}",
    "",
    ':root[data-theme="dark"] {',
    block(theme.dark),
    "}",
    "",
  ].join("\n");
}

// =========================================================== readable text

/**
 * The problem this solves, found by the contrast test rather than by eye.
 *
 * `success` in light mode is `#059669`, which is 3.77:1 on a white panel. That
 * is a fine colour for a chip's fill, a border, or a 28px number — and it is
 * below AA for the 13px line under a KPI that says "up 4% on last week". The
 * desktop uses the same token in both roles at sizes where it passes.
 *
 * Changing the palette to suit the smaller of the two roles would darken every
 * chip and every fill across thirteen products and their desktops, to fix
 * something only the running text has. So the palette stays the exact port it
 * is, and the three status colours get a *derived* companion that is stepped
 * until it clears 4.5:1 — used only where the stylesheet sets glyph colour.
 */

function srgbChannel(c: number): number {
  const s = c / 255;
  return s <= 0.03928 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
}

function parseHex(hex: string): [number, number, number] {
  const n = hex.replace("#", "");
  return [
    parseInt(n.slice(0, 2), 16),
    parseInt(n.slice(2, 4), 16),
    parseInt(n.slice(4, 6), 16),
  ];
}

function toHex(rgb: [number, number, number]): string {
  return (
    "#" +
    rgb
      .map((c) => Math.max(0, Math.min(255, Math.round(c))).toString(16).padStart(2, "0"))
      .join("")
      .toUpperCase()
  );
}

export function contrastRatio(a: string, b: string): number {
  const lum = (hex: string) => {
    const [r, g, bl] = parseHex(hex).map(srgbChannel);
    return 0.2126 * r + 0.7152 * g + 0.0722 * bl;
  };
  const [hi, lo] = [lum(a), lum(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
}

/**
 * Steps a colour toward black or toward white — whichever way the background
 * is not — until it clears [ratio], keeping its hue.
 *
 * Scaling the channels rather than mixing with grey is what keeps a green
 * green: mixing toward black desaturates, and a 4.5:1 "success" that reads as
 * charcoal would be worse than the contrast failure.
 */
export function readableOn(
  colour: string,
  background: string,
  ratio = 4.5,
): string {
  if (contrastRatio(colour, background) >= ratio) return colour;

  const bgIsDark = contrastRatio(background, "#FFFFFF") > contrastRatio(background, "#000000");
  const [r, g, b] = parseHex(colour);

  for (let step = 1; step <= 100; step++) {
    const t = step / 100;
    const next: [number, number, number] = bgIsDark
      ? [r + (255 - r) * t, g + (255 - g) * t, b + (255 - b) * t]
      : [r * (1 - t), g * (1 - t), b * (1 - t)];
    const hex = toHex(next);
    if (contrastRatio(hex, background) >= ratio) return hex;
  }
  // Only reachable if the background itself is mid-grey, which no palette has.
  return bgIsDark ? "#FFFFFF" : "#000000";
}

/** The status colours as glyph colour, safe at 13px. */
export const TEXT_TOKENS = ["success", "warning", "error", "info"] as const;
