import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

import {
  contrastRatio,
  cssName,
  readableOn,
  themeCss,
  TEXT_TOKENS,
} from "./css.ts";
import {
  TOKENS,
  charcoal,
  charcoalDark,
  charcoalLight,
  navy,
  navyDark,
  navyLight,
  themeForProduct,
  PRODUCT_THEMES,
  type GlassPalette,
} from "./palette.ts";

const css = readFileSync(
  fileURLToPath(new URL("../styles/glass.css", import.meta.url)),
  "utf8",
);

/**
 * The whole class of failure this file exists for: an undefined CSS custom
 * property renders as *nothing at all*, with no error anywhere. A card whose
 * background variable is misspelt is simply transparent, and the page still
 * loads. So the stylesheet and the emitter are checked against each other.
 */
describe("the stylesheet and the tokens agree", () => {
  const referenced = new Set(
    [...css.matchAll(/var\((--glass-[a-z0-9-]+)/g)].map((m) => m[1]),
  );
  const defined = new Set([
    ...TOKENS.map(cssName),
    // The derived glyph colours, emitted beside their palette twins.
    ...TEXT_TOKENS.map((t) => `${cssName(t)}-text`),
    // The stylesheet's own tokens, which have no desktop twin because
    // Flutter's BoxDecoration has no inset shadow.
    ...[...css.matchAll(/^\s*(--glass-[a-z0-9-]+):/gm)].map((m) => m[1]),
  ]);

  test("every variable the CSS reads is one something defines", () => {
    const orphans = [...referenced].filter((v) => !defined.has(v));
    assert.deepEqual(orphans, []);
  });

  test("the five glass-prefixed tokens do not stutter", () => {
    // `glassPrimary` must reach CSS as `--glass-primary`, not
    // `--glass-glass-primary` — which would be defined, referenced nowhere,
    // and leave every card unpainted.
    assert.equal(cssName("glassPrimary"), "--glass-primary");
    assert.equal(cssName("glassBorder"), "--glass-border");
    assert.equal(cssName("surfacePanel"), "--glass-surface-panel");
    assert.equal(cssName("textPrimary"), "--glass-text-primary");
  });

  test("the page ground uses only tokens a product overrides", () => {
    // Car sales overrides five colours and is grey everywhere else. Tinting
    // the layout with accentTeal and accentPurple put a teal and a purple wash
    // under it — inherited from navy, overridden by nothing, and visible.
    const rule = css.slice(
      css.indexOf(".glass-layout {"),
      css.indexOf("/* ============================================================== the card */"),
    );
    const allowed = new Set([
      "--glass-focus-accent",
      "--glass-wash",
      "--glass-border",
      "--glass-accent-blue",
      "--glass-background",
      "--glass-secondary",
    ]);
    const used = [...rule.matchAll(/var\((--glass-[a-z0-9-]+)/g)].map((m) => m[1]);
    assert.deepEqual(
      [...new Set(used)].filter((v) => !allowed.has(v)),
      [],
    );
    // And charcoal genuinely answers all four differently, or the rule above
    // would be satisfied by tokens it happens to share with navy.
    for (const v of ["focusAccent", "glassWash", "glassBorder", "accentBlue"] as const) {
      assert.notEqual(charcoalLight[v], navyLight[v], v);
    }
  });

  // The token that actually painted the light-mode smear: glassWash must not
  // merely differ from navy's, it must be nowhere near black, or the bug the
  // test above exists for is back under a new name.
  test("charcoal light's page wash is not a shade of black", () => {
    const [r, g, b] = [1, 3, 5].map((i) => parseInt(charcoalLight.glassWash.slice(i, i + 2), 16));
    assert.ok(r > 180 && g > 180 && b > 180, `glassWash ${charcoalLight.glassWash} is too dark for a light-mode page ground`);
  });

  test("a number is never broken across lines", () => {
    // `overflow-wrap: anywhere` on the KPI value rendered "USh 4,100,00 0" —
    // not a number, and not an error either, so nothing about it looks wrong
    // until somebody reads it. It only shows up once a shop takes a million.
    const rule = css.slice(
      css.indexOf(".glass-kpi-card__value {"),
      css.indexOf(".glass-kpi-card__delta {"),
    );
    // The declaration, not the word — the comment above it names the bug.
    assert.ok(
      !/^\s*overflow-wrap:\s*anywhere/m.test(rule),
      "the value must not break mid-digit",
    );
    assert.ok(rule.includes("clamp("), "the value must scale to fit instead");
  });

  test("no token's name collides with another's", () => {
    const names = TOKENS.map(cssName);
    assert.equal(new Set(names).size, names.length);
  });
});

describe("the three brightness states", () => {
  const emitted = themeCss(navy);

  test("light is defined on bare :root, so system light is not a media query", () => {
    const root = emitted.slice(
      emitted.indexOf(":root {"),
      emitted.indexOf("@media"),
    );
    for (const t of TOKENS) {
      assert.ok(
        root.includes(`${cssName(t)}: ${navyLight[t]};`),
        `${t} missing from :root`,
      );
    }
  });

  test("dark is defined twice — the media query and the explicit choice", () => {
    for (const t of TOKENS) {
      const occurrences = emitted.split(`${cssName(t)}: ${navyDark[t]};`).length - 1;
      assert.equal(occurrences, 2, `${t} defined ${occurrences} times in dark`);
    }
  });

  test("an explicit light choice beats the machine's dark preference", () => {
    // Without the :not() guard, somebody who chose light on a dark laptop gets
    // dark anyway and the toggle looks broken in one direction only.
    assert.ok(emitted.includes('@media (prefers-color-scheme: dark) {\n  :root:not([data-theme="light"]) {'));
  });

  test("no token is left out of the emitted CSS", () => {
    for (const t of TOKENS) {
      assert.ok(emitted.includes(cssName(t)), `${t} never emitted`);
    }
  });
});

/**
 * The contrast rules, split by the role a colour actually plays.
 *
 * Twelve products once shipped a light mode that was unreadable because the
 * accents stayed at their 500 weights — fine as a fill, about 2:1 as label
 * text. The fix was the 600 step-down, and this is what holds it.
 *
 * The two bars are different on purpose. A colour that fills a chip or draws a
 * border needs 3:1 against what is behind it; a colour that draws a 13px line
 * of text needs 4.5:1, which is why `readableOn` exists.
 */
describe("every colour is readable in the role it plays", () => {
  const asFill: (keyof GlassPalette)[] = [
    "accentBlue", "accentGreen", "accentPurple", "accentOrange",
    "accentRed", "accentPink", "accentTeal", "accentIndigo",
    "success", "warning", "error", "info",
  ];
  const asText: (keyof GlassPalette)[] = [
    "textPrimary", "textSecondary", "textTertiary",
  ];

  const palettes = [
    ["navy light", navyLight],
    ["navy dark", navyDark],
    ["charcoal light", charcoalLight],
    ["charcoal dark", charcoalDark],
  ] as const;

  for (const [name, palette] of palettes) {
    test(`${name}: fills and borders clear 3:1 on the panel`, () => {
      for (const token of asFill) {
        const ratio = contrastRatio(palette[token] as string, palette.glassPrimary);
        assert.ok(ratio >= 3, `${token} is ${ratio.toFixed(2)}:1 — needs 3`);
      }
    });

    test(`${name}: running text clears 4.5:1 on the panel`, () => {
      for (const token of asText) {
        const ratio = contrastRatio(palette[token] as string, palette.glassPrimary);
        assert.ok(ratio >= 4.5, `${token} is ${ratio.toFixed(2)}:1 — needs 4.5`);
      }
    });

    test(`${name}: the derived status text clears 4.5:1`, () => {
      for (const token of TEXT_TOKENS) {
        const derived = readableOn(palette[token], palette.glassPrimary);
        const ratio = contrastRatio(derived, palette.glassPrimary);
        assert.ok(ratio >= 4.5, `${token} derived to ${derived}, ${ratio.toFixed(2)}:1`);
      }
    });
  }

  test("a colour that already clears the bar is left exactly as it is", () => {
    // Otherwise every status colour drifts a shade darker for no reason, and
    // the web stops matching the desktop it is supposed to mirror.
    assert.equal(readableOn(navyLight.error, navyLight.glassPrimary), navyLight.error);
  });

  test("stepping keeps the hue rather than mixing toward grey", () => {
    // #059669 is 3.77:1 on white and has to move. It must still be green when
    // it gets there — a 4.5:1 "success" that reads as charcoal is worse than
    // the contrast failure it fixed.
    const derived = readableOn(navyLight.success, "#FFFFFF");
    assert.notEqual(derived, navyLight.success);
    const [r, g, b] = [1, 3, 5].map((i) => parseInt(derived.slice(i, i + 2), 16));
    assert.ok(g > r && g > b, `${derived} is no longer green`);
    assert.ok(contrastRatio(derived, "#FFFFFF") >= 4.5);
  });

  test("on a dark panel the step goes toward white, not black", () => {
    const derived = readableOn("#0F3D2E", navyDark.glassPrimary);
    assert.ok(contrastRatio(derived, navyDark.glassPrimary) >= 4.5);
    assert.ok(contrastRatio(derived, "#000000") > contrastRatio("#0F3D2E", "#000000"));
  });
});

describe("charcoal differs from navy in exactly the documented tokens", () => {
  test("it differs from navy in exactly the documented tokens", () => {
    const changed = TOKENS.filter((t) => charcoalDark[t] !== navyDark[t]);
    assert.deepEqual(changed.sort(), [
      "accentBlue",
      "focusAccent",
      "glassAccent",
      "glassPrimary",
      "glassSecondary",
      "glassWash",
      "info",
      "primaryActionBorder",
      "primaryActionFill",
    ]);
  });

  test("the light twin keeps glassAccent dark", () => {
    // It is the elevated button fill, drawn with a white foreground. A pale
    // grey there is an unreadable button, which is what a naive inversion
    // produces.
    assert.equal(charcoalLight.glassAccent, "#3F3F46");
  });

  test("nothing in charcoal is blue", () => {
    assert.notEqual(charcoalDark.accentBlue, navyDark.accentBlue);
    assert.notEqual(charcoalLight.focusAccent, navyLight.focusAccent);
  });
});

describe("which product wears which", () => {
  test("car sales is the charcoal one", () => {
    assert.equal(themeForProduct("car_sales_system"), charcoal);
  });

  test("everything else is charcoal too", () => {
    for (const [product, theme] of Object.entries(PRODUCT_THEMES)) {
      if (product === "car_sales_system") continue;
      assert.equal(theme, charcoal, product);
    }
  });

  test("nothing is navy anymore", () => {
    for (const [product, theme] of Object.entries(PRODUCT_THEMES)) {
      assert.notEqual(theme, navy, product);
    }
  });

  test("movie_box has no web and so no theme", () => {
    assert.ok(!("movie_box" in PRODUCT_THEMES));
  });

  test("a misspelt product is refused rather than quietly given a theme", () => {
    // Otherwise a typo ships some product's identity and nobody finds out
    // for months.
    assert.throws(() => themeForProduct("car_sales"), /No glass theme/);
  });
});
