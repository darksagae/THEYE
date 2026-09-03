# web_core

What the thirteen product webs share, so there are thirteen apps and one copy
of the code they all need.

The same arrangement the desktop already has: thirteen Flutter products, one
`theye_ui` and one `theye_pos`. Each web stays its own Vercel project with its
own root directory and its own deploys; what it does not do is carry its own
thirteenth copy of the login form.

## The design language

`styles/glass.css` is nsb's card treatment painted with THEYE's colours.

Those turned out to be one design described twice. nsb's `.admin-card` is
`backdrop-filter: blur(40px) saturate(180%)`, a translucent gradient falling
from 0.72 to 0.38, a hairline border, and a triple box-shadow whose two inset
legs are what make it read as glass. THEYE's desktop paints
`GlassLiquidTheme` — a translucent panel over a tinted ground, a hairline
border, a soft drop shadow, `ImageFilter.blur(16)`. So this file takes nsb's
structure and `palette.ts` supplies the colour, which is a port of the Dart the
desktop already ships.

The consequence worth having: a product's web and a product's desktop look
alike because they are reading the same numbers. Car sales is charcoal on both.

Nothing in the stylesheet hardcodes a colour. `themeCss(themeForProduct(p))`
emits the 45 tokens for a product, in the three brightness states — light on
bare `:root`, dark under both `prefers-color-scheme` and `[data-theme="dark"]`,
so an explicit choice wins in either direction and "system" is a real answer
rather than a third stamp.

## Looking at it

```bash
node --experimental-strip-types scripts/preview.ts > preview.html
```

All four palettes, every component, on one page.

## What the tests hold

An undefined CSS custom property renders as *nothing at all*, with no error
anywhere — a card whose background variable is misspelt is simply transparent
and the page still loads. So `palette.test.ts` checks the stylesheet and the
emitter against each other, and holds three things that have already gone
wrong once:

- **Contrast, by role.** Fills clear 3:1, running text clears 4.5:1. Twelve
  products once shipped a light mode that was unreadable because the accents
  stayed at their 500 weights.
- **The derived glyph colours.** `success` in light is `#059669`, which is
  3.77:1 on a white panel — fine for a chip's fill, below AA for the 13px line
  under a KPI. `readableOn` steps it to `#05875F` for glyph colour only, so the
  palette stays the exact port it is and the chips do not all darken.
- **The page ground.** Its tints come only from tokens a product actually
  overrides. Drawing them from the rainbow accents put teal and purple washes
  under car sales, which has been grey since the day it shipped.

## Still to move here

The plumbing half — database and tenancy helpers, tokens and sessions,
`mirror.ts`, the `/api/sync/*` and `/api/auth/*` handlers — is still in
`access_portal/lib`. When it moves, `access_portal` becomes 7VoidLabs' own
console rather than a company-facing portal, which is what the product webs
are for.
