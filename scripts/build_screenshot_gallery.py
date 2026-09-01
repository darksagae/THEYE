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
SHOTS = os.path.join(ROOT, 'docs', 'screenshots')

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


CSS = """
:root {
  --bg: #f4f4f5; --panel: #ffffff; --ink: #18181b; --muted: #52525b;
  --line: #e4e4e7; --accent: #2563eb; --chip: #f4f4f5;
}
@media (prefers-color-scheme: dark) {
  :root:not([data-theme="light"]) {
    --bg: #0f0f11; --panel: #17171a; --ink: #f4f4f5; --muted: #a1a1aa;
    --line: #27272a; --accent: #60a5fa; --chip: #232327;
  }
}
:root[data-theme="dark"] {
  --bg: #0f0f11; --panel: #17171a; --ink: #f4f4f5; --muted: #a1a1aa;
  --line: #27272a; --accent: #60a5fa; --chip: #232327;
}
* { box-sizing: border-box; }
body {
  background: var(--bg); color: var(--ink);
  font: 15px/1.6 -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
  margin: 0; padding: 0 20px 80px;
}
header { max-width: 1100px; margin: 0 auto; padding: 48px 0 8px; }
h1 { font-size: 30px; margin: 0 0 8px; letter-spacing: -0.02em; }
.lede { color: var(--muted); max-width: 62ch; margin: 0 0 4px; }
.toc { max-width: 1100px; margin: 24px auto 0; display: flex; flex-wrap: wrap; gap: 8px; }
.toc a {
  color: var(--ink); background: var(--chip); border: 1px solid var(--line);
  border-radius: 999px; padding: 5px 12px; font-size: 13px; text-decoration: none;
}
.toc a:hover { border-color: var(--accent); color: var(--accent); }
section { max-width: 1100px; margin: 56px auto 0; }
h2 { font-size: 21px; margin: 0 0 2px; letter-spacing: -0.01em; }
h2 .count { color: var(--muted); font-weight: 400; font-size: 14px; margin-left: 8px; }
.sub { color: var(--muted); margin: 0 0 20px; font-size: 14px; }
.screen {
  background: var(--panel); border: 1px solid var(--line); border-radius: 12px;
  padding: 14px; margin-bottom: 18px;
}
.screen h3 { font-size: 13px; margin: 0 0 12px; color: var(--muted);
  font-weight: 600; text-transform: uppercase; letter-spacing: 0.06em; }
.pair { display: grid; grid-template-columns: repeat(auto-fit, minmax(320px, 1fr)); gap: 14px; }
figure { margin: 0; }
figcaption { font-size: 12px; color: var(--muted); margin-bottom: 6px; }
img { width: 100%; display: block; border-radius: 8px; border: 1px solid var(--line); }
footer { max-width: 1100px; margin: 64px auto 0; color: var(--muted); font-size: 13px;
  border-top: 1px solid var(--line); padding-top: 20px; }
code { background: var(--chip); padding: 1px 5px; border-radius: 4px; font-size: 0.92em; }
"""


def main():
    out_path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, 'gallery.html')
    parts = [
        '<title>THEYE Screens</title>',
        f'<style>{CSS}</style>',
        '<header>',
        '<h1>THEYE — every tab, both brightnesses</h1>',
        '<p class="lede">Captured from each product’s real Linux release build, '
        'signed in against a seeded database and walked tab by tab. Not widget '
        'tests: this is the shipped binary showing the shipped data.</p>',
        '<p class="lede">Light and dark are the same screen twice — the pair is '
        'the point. Screens that appear once were reached in only one run.</p>',
        '</header>',
    ]

    toc, body, total = [], [], 0
    for product, title, blurb in PRODUCTS:
        screens = shots_for(product)
        if not screens:
            continue
        toc.append(f'<a href="#{product}">{html.escape(title)}</a>')
        body.append(f'<section id="{product}">')
        body.append(f'<h2>{html.escape(title)}'
                    f'<span class="count">{len(screens)} screens</span></h2>')
        body.append(f'<p class="sub">{html.escape(blurb)}</p>')
        for stem, modes in screens:
            label = 'Sign in' if stem.startswith('00') else f'Screen {stem}'
            body.append('<div class="screen">')
            body.append(f'<h3>{html.escape(label)}</h3><div class="pair">')
            for mode in ('light', 'dark'):
                path = modes.get(mode)
                if not path:
                    continue
                b64 = base64.b64encode(thumbnail(path)).decode('ascii')
                body.append(
                    f'<figure><figcaption>{mode}</figcaption>'
                    f'<img alt="{html.escape(title)} {html.escape(label)} {mode}" '
                    f'src="data:image/jpeg;base64,{b64}"></figure>')
                total += 1
            body.append('</div></div>')
        body.append('</section>')

    parts.append('<nav class="toc">' + ''.join(toc) + '</nav>')
    parts.extend(body)
    parts.append(
        '<footer><p>Images here are downscaled JPEGs so the whole estate fits '
        'in one page. The originals are full-resolution PNGs in the repository '
        'under <code>docs/screenshots/</code>, and <code>scripts/capture_screens.sh</code> '
        'regenerates them.</p></footer>')

    with io.open(out_path, 'w', encoding='utf-8') as fh:
        fh.write('\n'.join(parts))
    size = os.path.getsize(out_path)
    print(f'{out_path}: {total} images, {size / 1024 / 1024:.1f} MB')
    if size > 15 * 1024 * 1024:
        print('WARNING: over the 16MB artifact limit; lower THUMB_WIDTH', file=sys.stderr)


if __name__ == '__main__':
    main()
