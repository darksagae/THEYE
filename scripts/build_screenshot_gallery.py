#!/usr/bin/env python3
"""Build one HTML page from docs/screenshots/, for publishing as an artifact.

Every image is embedded as a data URI: a published artifact loads no external
images at all, so a page that links out to files renders empty. That caps how
much can go in, which is why these are downscaled JPEGs rather than the PNGs —
the originals stay in the repo at full size, and the page says so.

    scripts/build_screenshot_gallery.py [out.html]
"""

import base64
import html
import io
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Overridable so the page can be built from a snapshot of the frames while a
# capture sweep is still writing to the real folder -- reading a directory the
# sweep is halfway through rewriting gives you half-written PNGs.
SHOTS = os.environ.get('THEYE_SHOTS') or os.path.join(ROOT, 'docs', 'screenshots')

# Product order, and what each one is, so the page reads as an estate rather
# than as a directory listing.
PRODUCTS = [
    ('restaurant_manager', 'Restaurant', 'Waiter terminal, kitchen display, tables and the till'),
    ('property_manager', 'Property', 'Units, tenants, leases, the rent desk and late fees'),
    ('membership_manager', 'Membership', 'Members, plans, subscriptions and check-ins'),
    ('social_manager', 'Social', 'Calendar, composer, media, queue and channel connections'),
    ('school_manager', 'Primary school', 'Pupils, marks, report cards, timetable and fees'),
    ('secondary_manager', 'Secondary school', 'Streams, combinations, results and the timetable'),
    ('campus_manager', 'University', 'Programmes, enrolment, transcripts and the fees desk'),
    ('movie_box', 'Movie box', 'A remote-driven library for a screening room'),
    ('agri_pos', 'Agrovet till', 'Seed, feed and veterinary counter with loans and books'),
    ('pharma_pos', 'Pharmacy till', 'Batches, expiry, purchase orders and the cash drawer'),
    ('supermarket_pos', 'Supermarket till', 'Barcode counter, shelves and the day’s reconciliation'),
    ('produce_system', 'Produce yard', 'Truck weighing, bag registers and worker payouts'),
    ('car_sales_system', 'Car sales', 'Stock, buyers, quotations, invoices and demand letters'),
    ('forex_terminal', 'Forex terminal', 'Live charts, an order ticket, the risk limits and the trade journal'),
]

THUMB_WIDTH = 760
JPEG_QUALITY = 68


def thumbnail(path):
    """Downscaled JPEG bytes, via ImageMagick."""
    out = subprocess.run(
        ['convert', path, '-resize', f'{THUMB_WIDTH}x', '-quality', str(JPEG_QUALITY),
         '-strip', 'jpg:-'],
        capture_output=True)
    out.check_returncode()
    return out.stdout


def shots_for(product):
    d = os.path.join(SHOTS, product)
    if not os.path.isdir(d):
        return []
    names = sorted(n for n in os.listdir(d) if n.endswith('.png'))
    # Pair each screen with its two brightnesses: 03-light.png and 03-dark.png
    # are the same screen, and showing them side by side is the whole point.
    screens = {}
    for n in names:
        stem, mode = n[:-4].rsplit('-', 1)
        screens.setdefault(stem, {})[mode] = os.path.join(d, n)
    return sorted(screens.items())


def label_for(stem):
    """The caption under a frame's number."""
    if stem.startswith('00'):
        return '<b>00</b>sign in'
    if stem.startswith('web_'):
        page = stem[4:].replace('_', ' ').replace('-', ' ')
        return f'<b>web</b>{html.escape(page)}'
    try:
        return f'<b>{html.escape(stem)}</b>tab {int(stem)}'
    except ValueError:
        # An unnumbered frame somebody added by hand. Better to caption it
        # with its own name than to fail the whole gallery over it.
        return f'<b>&middot;</b>{html.escape(stem)}'


FONTS = (
    '<link rel="preconnect" href="https://fonts.googleapis.com">'
    '<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>'
    '<link rel="stylesheet" href="https://fonts.googleapis.com/css2?'
    'family=Archivo:wght@500;600;700&family=IBM+Plex+Mono:wght@400;500&'
    'family=Source+Sans+3:wght@400;600&display=swap">'
)

# A contact sheet, because that is what this is: numbered frames on a neutral
# ground, each one printed twice so the pair can be compared. The frame numbers
# are the sidebar's own order rather than decoration, and 00 is always the sign
# in screen — which is why they are set in the mono face, with the counts, and
# nothing else is.
CSS = """
:root {
  color-scheme: light;
  --ground: #f2f3f6;
  --panel: #ffffff;
  --sunken: #e8eaef;
  --ink: #16181d;
  --muted: #5a6070;
  --faint: #868da0;
  --rule: #dfe2e9;
  --accent: #1f6f78;
  --frame: #cfd4de;
}
@media (prefers-color-scheme: dark) {
  :root:not([data-theme="light"]) {
    color-scheme: dark;
    --ground: #101216;
    --panel: #181b21;
    --sunken: #1f232b;
    --ink: #e9ebf0;
    --muted: #9aa2b4;
    --faint: #6f7688;
    --rule: #272c35;
    --accent: #5fd3de;
    --frame: #2f3540;
  }
}
:root[data-theme="dark"] {
  color-scheme: dark;
  --ground: #101216;
  --panel: #181b21;
  --sunken: #1f232b;
  --ink: #e9ebf0;
  --muted: #9aa2b4;
  --faint: #6f7688;
  --rule: #272c35;
  --accent: #5fd3de;
  --frame: #2f3540;
}

* { box-sizing: border-box; }

body {
  margin: 0;
  background: var(--ground);
  color: var(--ink);
  font-family: "Source Sans 3", ui-sans-serif, system-ui, sans-serif;
  font-size: 16px;
  line-height: 1.6;
  -webkit-font-smoothing: antialiased;
}

.wrap { max-width: 1180px; margin: 0 auto; padding: 0 24px; }

/* ---- masthead ---- */
.masthead { padding: 72px 0 32px; border-bottom: 1px solid var(--rule); }
h1 {
  font-family: Archivo, ui-sans-serif, system-ui, sans-serif;
  font-weight: 700;
  font-size: clamp(30px, 4.4vw, 46px);
  line-height: 1.08;
  letter-spacing: -0.022em;
  margin: 0 0 18px;
  text-wrap: balance;
}
.lede { color: var(--muted); max-width: 64ch; margin: 0 0 14px; }
.lede:last-of-type { margin-bottom: 0; }

.tally {
  display: flex; flex-wrap: wrap; gap: 0 34px;
  margin: 28px 0 0; padding: 0; list-style: none;
  font-family: "IBM Plex Mono", ui-monospace, monospace;
  font-variant-numeric: tabular-nums;
}
.tally div { display: flex; flex-direction: column; gap: 2px; }
.tally b { font-size: 25px; font-weight: 500; letter-spacing: -0.01em; }
.tally span {
  font-size: 10.5px; letter-spacing: 0.13em; text-transform: uppercase;
  color: var(--faint);
}

/* ---- product index ---- */
.index {
  position: sticky; top: 0; z-index: 5;
  background: var(--ground);
  border-bottom: 1px solid var(--rule);
}
.index-inner {
  display: flex; gap: 6px; overflow-x: auto;
  padding: 10px 24px; max-width: 1180px; margin: 0 auto;
  scrollbar-width: thin;
}
.index a {
  flex: none;
  color: var(--muted); text-decoration: none;
  font-size: 13.5px; white-space: nowrap;
  padding: 5px 11px; border-radius: 4px;
  border: 1px solid transparent;
}
.index a:hover { color: var(--ink); background: var(--sunken); }
.index a:focus-visible { outline: 2px solid var(--accent); outline-offset: 1px; }

/* ---- product section ---- */
section { padding: 60px 0 8px; border-bottom: 1px solid var(--rule); }
section:last-of-type { border-bottom: 0; }
.head { display: flex; align-items: baseline; gap: 14px; flex-wrap: wrap; }
h2 {
  font-family: Archivo, ui-sans-serif, system-ui, sans-serif;
  font-weight: 600; font-size: 25px; letter-spacing: -0.014em;
  margin: 0; scroll-margin-top: 62px;
}
.count {
  font-family: "IBM Plex Mono", ui-monospace, monospace;
  font-size: 12px; color: var(--faint); font-variant-numeric: tabular-nums;
}
.blurb { color: var(--muted); margin: 6px 0 0; max-width: 68ch; font-size: 15px; }

/* ---- one frame: number in the margin, the pair beside it ---- */
.frame {
  display: grid; grid-template-columns: 58px 1fr; gap: 20px;
  padding: 30px 0; border-top: 1px solid var(--rule);
  margin-top: 30px;
}
.frame:first-of-type { border-top: 0; }
.no {
  font-family: "IBM Plex Mono", ui-monospace, monospace;
  font-size: 12px; color: var(--faint); font-variant-numeric: tabular-nums;
  padding-top: 2px;
}
.no b { display: block; color: var(--muted); font-weight: 500; font-size: 15px; }
.pair {
  display: grid; grid-template-columns: repeat(auto-fit, minmax(300px, 1fr));
  gap: 18px; overflow-x: auto;
}
figure { margin: 0; display: flex; flex-direction: column; gap: 7px; }
figcaption {
  font-family: "IBM Plex Mono", ui-monospace, monospace;
  font-size: 10.5px; letter-spacing: 0.13em; text-transform: uppercase;
  color: var(--faint);
}
img {
  width: 100%; display: block;
  background: var(--panel);
  border: 1px solid var(--frame); border-radius: 3px;
}

footer {
  padding: 48px 0 72px; color: var(--muted); font-size: 14.5px;
}
footer p { max-width: 68ch; margin: 0 0 10px; }
code {
  font-family: "IBM Plex Mono", ui-monospace, monospace;
  font-size: 0.88em; background: var(--sunken);
  padding: 1.5px 5px; border-radius: 3px;
}

@media (max-width: 620px) {
  .frame { grid-template-columns: 1fr; gap: 12px; }
  .masthead { padding-top: 48px; }
}
@media (prefers-reduced-motion: reduce) {
  * { animation: none !important; transition: none !important; }
}
"""


def main():
    out_path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, 'gallery.html')

    sections, index, frames, shots = [], [], 0, 0
    for product, title, blurb in PRODUCTS:
        screens = shots_for(product)
        if not screens:
            continue
        index.append(f'<a href="#{product}">{html.escape(title)}</a>')
        body = [f'<section id="{product}">',
                '<div class="head">',
                f'<h2>{html.escape(title)}</h2>',
                f'<span class="count">{len(screens)} screens</span>',
                '</div>',
                f'<p class="blurb">{html.escape(blurb)}</p>']
        for stem, modes in screens:
            # Three kinds of frame, and the numbers only mean something for
            # one of them. `00` is the sign-in screen every product opens on;
            # a numbered stem is the sidebar in its own order; and `web_*` is
            # the product's browser replica, which has no tab number because
            # its sidebar is not the app's.
            #
            # `int(stem)` on a web frame is a ValueError, which is how this
            # was found — the desktop sweep predates the webs by a stage.
            label = label_for(stem)
            body.append(f'<div class="frame"><div class="no">{label}</div>'
                        '<div class="pair">')
            for mode in ('light', 'dark'):
                path = modes.get(mode)
                if not path:
                    continue
                b64 = base64.b64encode(thumbnail(path)).decode('ascii')
                body.append(
                    f'<figure><figcaption>{mode}</figcaption>'
                    f'<img loading="lazy" alt="{html.escape(title)}, screen '
                    f'{html.escape(stem)}, {mode} mode" '
                    f'src="data:image/jpeg;base64,{b64}"></figure>')
                shots += 1
            body.append('</div></div>')
            frames += 1
        body.append('</section>')
        sections.append('\n'.join(body))

    page = [
        '<title>THEYE Contact Sheet</title>',
        FONTS,
        f'<style>{CSS}</style>',
        '<div class="wrap"><header class="masthead">',
        '<h1>Every tab of every THEYE product, printed twice</h1>',
        '<p class="lede">Each product\u2019s real Linux release build, launched '
        'against a seeded database, signed in, and walked down its sidebar one '
        'row at a time. Not widget tests \u2014 the shipped binary showing the '
        'shipped data.</p>',
        '<p class="lede">The frames marked <b>web</b> are the other half: the '
        'same product\u2019s browser replica, running against a stand-in portal '
        'rather than a live database. Each one is filed under its own product '
        'so an app and its web sit together \u2014 they paint from the same '
        'palette file, and this is where that either holds or does not.</p>',
        '<p class="lede">The food, the drug boxes, the groceries and the cars '
        'are real photographs, and they are demo data — public-domain '
        'pictures committed under <code>docs/demo_photos/</code>, copied in by '
        'each product’s seeder so the catalogues look like a business is '
        'running on them. No customer’s data appears anywhere in this '
        'sheet. People records keep their initials on purpose: strangers’ '
        'faces standing in for a school’s pupils or a gym’s members '
        'is not something to publish, and initials are what a real school sees '
        'on day one anyway.</p>',
        '<p class="lede">Every screen appears in light and dark. The pair is '
        'the point: a screen that reads correctly in one brightness and not the '
        'other is the failure this sweep exists to catch, and it found six.</p>',
        '<ul class="tally">',
        f'<div><b>{len(sections)}</b><span>products</span></div>',
        f'<div><b>{frames}</b><span>screens</span></div>',
        f'<div><b>{shots}</b><span>captures</span></div>',
        '</ul>',
        '</header></div>',
        '<nav class="index"><div class="index-inner">' + ''.join(index) + '</div></nav>',
        '<div class="wrap">',
        '\n'.join(sections),
        '<footer>',
        '<p>Frame numbers are the sidebar\u2019s own order, not a ranking: 00 is '
        'the sign-in screen every product opens on, and the rest follow the rows '
        'down the rail. A screen reached twice is kept once, per brightness.</p>',
        '<p>What the walk does not reach is a screen\u2019s own inner tabs \u2014 '
        'agri\u2019s Inventory carries three of them, and only the first is here.</p>',
        '<p>Images are downscaled so the estate fits one page. The originals are '
        'full-resolution PNGs, rebuilt by <code>scripts/capture_screens.sh</code>.</p>',
        '</footer></div>',
    ]

    with io.open(out_path, 'w', encoding='utf-8') as fh:
        fh.write('\n'.join(page))
    size = os.path.getsize(out_path)
    print(f'{out_path}: {frames} screens, {shots} images, '
          f'{size / 1024 / 1024:.1f} MB')
    if size > 15 * 1024 * 1024:
        print('WARNING: over the 16MB artifact limit; lower THUMB_WIDTH',
              file=sys.stderr)


if __name__ == '__main__':
    main()
