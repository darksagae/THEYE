/**
 * Renders one static page showing every glass component in all four palettes,
 * so a change to `glass.css` can be looked at rather than reasoned about.
 *
 *   node --experimental-strip-types scripts/preview.ts > preview.html
 *
 * Each palette gets its own `.glass-layout` scope with its tokens set locally,
 * which is why the four appear on one page at once — a product's web sets them
 * on `:root` instead, via `themeCss()`.
 */

import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

import { cssName, readableOn, TEXT_TOKENS } from "../src/css.ts";
import {
  TOKENS,
  charcoalDark,
  charcoalLight,
  navyDark,
  navyLight,
  type GlassPalette,
} from "../src/palette.ts";

const css = readFileSync(
  fileURLToPath(new URL("../styles/glass.css", import.meta.url)),
  "utf8",
);

function scoped(selector: string, palette: GlassPalette): string {
  const lines = TOKENS.map((t) => `  ${cssName(t)}: ${palette[t]};`);
  for (const t of TEXT_TOKENS) {
    lines.push(`  ${cssName(t)}-text: ${readableOn(palette[t], palette.glassPrimary)};`);
  }
  // The three web-only tokens, which vary by brightness and have no Dart twin.
  if (palette.brightness === "dark") {
    lines.push("  --glass-inset-top: rgba(255, 255, 255, 0.14);");
    lines.push("  --glass-inset-bottom: rgba(255, 255, 255, 0.03);");
    lines.push("  --glass-sheen: rgba(255, 255, 255, 0.06);");
  } else {
    lines.push("  --glass-inset-top: rgba(255, 255, 255, 0.85);");
    lines.push("  --glass-inset-bottom: rgba(255, 255, 255, 0.12);");
    lines.push("  --glass-sheen: rgba(255, 255, 255, 0.55);");
  }
  return `${selector} {\n${lines.join("\n")}\n}`;
}

const SALES = [
  ["07:42", "Panadol 500mg × 2", "Sarah N.", "12,000"],
  ["09:15", "Amoxicillin 250mg", "Sarah N.", "38,500"],
  ["11:03", "Blood pressure check", "Joseph K.", "5,000"],
  ["14:28", "Zinc syrup 100ml", "Joseph K.", "22,000"],
];

function panel(id: string, name: string, palette: GlassPalette): string {
  return `
<section id="${id}" class="glass-layout preview-pane">
  <div class="glass-main">
    <p class="preview-name">${name}</p>

    <div class="glass-grid" style="margin-bottom:24px">
      <article class="glass-kpi-card">
        <p class="glass-kpi-card__label">Takings today</p>
        <p class="glass-kpi-card__value">UGX 77,500</p>
        <p class="glass-kpi-card__delta" data-direction="up">up 12% on yesterday</p>
      </article>
      <article class="glass-kpi-card">
        <p class="glass-kpi-card__label">Sales</p>
        <p class="glass-kpi-card__value">4</p>
        <p class="glass-kpi-card__delta" data-direction="down">2 fewer than yesterday</p>
      </article>
      <article class="glass-kpi-card">
        <p class="glass-kpi-card__label">Stock below reorder</p>
        <p class="glass-kpi-card__value">7</p>
        <p class="glass-kpi-card__delta">unchanged</p>
      </article>
      <article class="glass-kpi-card">
        <p class="glass-kpi-card__label">Last sync</p>
        <p class="glass-kpi-card__value">2m ago</p>
      </article>
    </div>

    <p class="glass-guest-banner" role="status">
      Signed in as a guest &mdash; grace. This machine&rsquo;s own records are
      not open, and nothing you do here is saved to it.
    </p>

    <section class="glass-card" style="margin-bottom:24px">
      <h2 class="glass-card__title">Today&rsquo;s sales</h2>
      <p class="glass-card__note">Everything this counter has rung up since opening.</p>
      <div class="glass-table-wrap" style="margin-top:16px">
        <table class="glass-table">
          <thead><tr><th>Time</th><th>Item</th><th>Served by</th><th class="is-numeric">Amount</th></tr></thead>
          <tbody>
            ${SALES.map(
              (r) =>
                `<tr><td>${r[0]}</td><td>${r[1]}</td><td>${r[2]}</td><td class="is-numeric">${r[3]}</td></tr>`,
            ).join("\n            ")}
          </tbody>
        </table>
      </div>
    </section>

    <section class="glass-card">
      <h2 class="glass-card__title">Controls</h2>
      <div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center;margin:16px 0">
        <button class="glass-button glass-button--primary">Record a sale</button>
        <button class="glass-button">Export</button>
        <button class="glass-button" disabled>Void</button>
        <span class="glass-chip" data-tone="success">Synced</span>
        <span class="glass-chip" data-tone="warning">Low stock</span>
        <span class="glass-chip" data-tone="error">Expired</span>
        <span class="glass-chip">Draft</span>
      </div>
      <label class="glass-label" for="${id}-q">Find a customer</label>
      <input class="glass-input" id="${id}-q" placeholder="Name or phone number">
      <p class="glass-error" style="margin-top:8px">No customer by that name.</p>
    </section>
  </div>
</section>`;
}

process.stdout.write(`<!doctype html>
<html lang="en"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>THEYE glass preview</title>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=IBM+Plex+Sans:wght@400;600&family=IBM+Plex+Mono:wght@400;600&display=swap" rel="stylesheet">
<style>
${css}

${scoped(".pane-navy-light", navyLight)}
${scoped(".pane-navy-dark", navyDark)}
${scoped(".pane-charcoal-light", charcoalLight)}
${scoped(".pane-charcoal-dark", charcoalDark)}

body { margin: 0; font-family: var(--glass-font-sans); }
.preview-pane { min-height: 0; }
.preview-name {
  margin: 0 0 20px; font-family: var(--glass-font-mono);
  font-size: 0.75rem; letter-spacing: 0.12em; text-transform: uppercase;
  color: var(--glass-text-tertiary);
}
</style>
</head><body>
${panel("navy-light", "navy · light — twelve products", navyLight).replace('class="glass-layout preview-pane"', 'class="glass-layout preview-pane pane-navy-light"')}
${panel("navy-dark", "navy · dark", navyDark).replace('class="glass-layout preview-pane"', 'class="glass-layout preview-pane pane-navy-dark"')}
${panel("charcoal-light", "charcoal · light — car sales", charcoalLight).replace('class="glass-layout preview-pane"', 'class="glass-layout preview-pane pane-charcoal-light"')}
${panel("charcoal-dark", "charcoal · dark", charcoalDark).replace('class="glass-layout preview-pane"', 'class="glass-layout preview-pane pane-charcoal-dark"')}
</body></html>
`);
