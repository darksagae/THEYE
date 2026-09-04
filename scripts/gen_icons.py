#!/usr/bin/env python3
"""Draw every app's icon from one mark and one catalogue.

All twenty-six apps shipped the stock Flutter icon -- verified as a single
md5 across every `app_icon.ico` and every `app_icon_512.png` in the repo. That
is not only unbranded: a customer running Pharma POS beside Pharma POS Control
had two identical squares in the taskbar and no way to tell which was which.

So the icon is generated rather than drawn by hand, from two inputs:

  * `scripts/brand/theye_mark.svg`, the THEYE T traced from the wordmark, and
  * `.github/apps.json`, which now carries each app's `accent` and `control`.

Nothing here is per-app except those two fields, which is the point: adding a
product means adding a line to the catalogue, not twenty-two image files.

A product is its accent with a white mark. A control app inverts that -- the
mark in the accent on near-black -- so the two are obviously a pair and still
distinguishable at 16px, which a badge or a superscript is not.

Written for the three platforms the repo ships:

  windows/runner/resources/app_icon.ico   sizes 256 down to 16 in one file
  macos/.../AppIcon.appiconset/*.png      the seven sizes Xcode's set names
  linux                                   nothing: build-linux.yml derives its
                                          AppImage png from frame 0 of the .ico,
                                          so the largest frame is written first

Needs ImageMagick, which the Linux build already depends on.
"""

from __future__ import annotations

import json
import pathlib
import subprocess
import tempfile
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
MARK = ROOT / 'scripts' / 'brand' / 'theye_mark.svg'
CATALOGUE = ROOT / '.github' / 'apps.json'

# Frame 0 must be the largest: build-linux.yml runs `convert "$ICO[0]"` to make
# the AppImage's png, and a 16px frame there would put a blurred smudge on
# every Linux desktop entry.
ICO_SIZES = [256, 128, 64, 48, 32, 16]

# The names are Xcode's, not ours -- Contents.json in each appiconset refers to
# them, and renaming one silently produces an app with no icon.
MACOS_SIZES = [16, 32, 64, 128, 256, 512, 1024]

# The mark sits on 62% of the square. Tighter and it looks cramped inside the
# rounded mask macOS applies; looser and it disappears at 16px.
MARK_FRACTION = 0.62

# Rounded like every other desktop icon of the last decade. macOS applies its
# own mask on top, and a square underneath it shows as a square.
CORNER_FRACTION = 0.22

CONTROL_GROUND = '#111827'


def _size_of(path: str) -> tuple[int, int]:
    """The rendered mark keeps the mark's aspect, so its height is not `mark`."""
    out = subprocess.run(
        ['identify', '-format', '%w %h', path],
        check=True, capture_output=True, text=True,
    ).stdout.split()
    return int(out[0]), int(out[1])


def render(size: int, accent: str, control: bool, out: pathlib.Path) -> None:
    """One icon, at one size."""
    ground = CONTROL_GROUND if control else accent
    ink = accent if control else '#FFFFFF'
    mark = max(1, round(size * MARK_FRACTION))
    radius = max(1, round(size * CORNER_FRACTION))

    # The mark is used as a stencil and the ink is painted through it.
    #
    # Worth knowing, because every wrong version of this still exited 0 and
    # wrote a plausible file: the failure mode here is a *blank rounded
    # square*, which looks like a deliberate minimal icon rather than a bug.
    # The mark must be checked for actual coverage, never just for a written
    # file -- `identify -format %[fx:mean.a]` on the rendered mark is 0 when
    # nothing was drawn.
    #
    # Two things caused that. ImageMagick's built-in SVG renderer does not
    # understand `fill="currentColor"`, so the master mark carries an explicit
    # hex fill; and it renders the mark as grayscale-plus-alpha, where
    # `-colorize` mixes the fill into the wrong channels. Extracting the alpha
    # and filling through it is independent of both.
    with tempfile.NamedTemporaryFile(suffix='.png') as stencil, \
            tempfile.NamedTemporaryFile(suffix='.png') as tinted:
        # White where the mark is, black where it is not.
        subprocess.run(
            [
                'convert', '-background', 'none', str(MARK),
                '-resize', f'{mark}x{mark}', '-alpha', 'extract',
                stencil.name,
            ],
            check=True,
            capture_output=True,
        )
        width, height = _size_of(stencil.name)
        # A rectangle of the ink colour, wearing the stencil as its alpha.
        subprocess.run(
            [
                'convert', '-size', f'{width}x{height}', f'xc:{ink}',
                stencil.name, '-alpha', 'off',
                '-compose', 'CopyOpacity', '-composite',
                tinted.name,
            ],
            check=True,
            capture_output=True,
        )
        subprocess.run(
            [
                'convert',
                '-size', f'{size}x{size}', 'xc:none',
                # Drawn rather than masked: a mask leaves the corners black in
                # the .ico, which not every Windows shell reads as transparent.
                '-fill', ground, '-draw',
                f'roundrectangle 0,0 {size - 1},{size - 1} {radius},{radius}',
                tinted.name, '-gravity', 'center', '-composite',
                str(out),
            ],
            check=True,
            capture_output=True,
        )


def _ground_only(size: int, ground: str, out: pathlib.Path) -> None:
    """The same rounded square, with no mark on it."""
    radius = max(1, round(size * CORNER_FRACTION))
    subprocess.run(
        [
            'convert', '-size', f'{size}x{size}', 'xc:none',
            '-fill', ground, '-draw',
            f'roundrectangle 0,0 {size - 1},{size - 1} {radius},{radius}',
            str(out),
        ],
        check=True, capture_output=True,
    )


def _mark_is_missing(icon: pathlib.Path, size: int, ground: str) -> bool:
    """Whether a finished icon is identical to a bare square.

    This is measured rather than assumed because the failure mode is a
    *plausible-looking* one: a blank rounded square exits 0, is the right
    size, and reads as a deliberately minimal icon rather than a bug. Every
    wrong version of render() during this work produced exactly that.

    Compared against a mark-less render instead of against a variance
    threshold. A threshold looked like it worked and did not: the first
    version caught the thirteen control apps, whose dark ground has little
    variance, and passed all thirteen products, whose bright ground varies
    enough at the rounded corners to clear the bar while carrying no mark at
    all. An exact comparison has no bar to clear.
    """
    with tempfile.NamedTemporaryFile(suffix='.png') as bare:
        _ground_only(size, ground, pathlib.Path(bare.name))
        differing = subprocess.run(
            ['compare', '-metric', 'AE', str(icon), bare.name, 'null:'],
            capture_output=True, text=True,
        ).stderr.strip()
    return differing in ('0', '0.0')


def main() -> int:
    if not MARK.exists():
        print(f'missing the master mark: {MARK}', file=sys.stderr)
        return 1

    apps = json.loads(CATALOGUE.read_text())['apps']
    tmp = ROOT / 'build' / 'icons'
    tmp.mkdir(parents=True, exist_ok=True)
    written = 0

    for app in apps:
        accent, control = app['accent'], app['control']
        pkg = ROOT / app['path']

        frames = []
        for size in ICO_SIZES:
            frame = tmp / f'{app["name"]}-{size}.png'
            render(size, accent, control, frame)
            frames.append(str(frame))

        ico = pkg / 'windows' / 'runner' / 'resources' / 'app_icon.ico'
        if ico.parent.is_dir():
            subprocess.run(['convert', *frames, str(ico)], check=True)
            written += 1

        appicon = (pkg / 'macos' / 'Runner' / 'Assets.xcassets'
                   / 'AppIcon.appiconset')
        if appicon.is_dir():
            for size in MACOS_SIZES:
                render(size, accent, control, appicon / f'app_icon_{size}.png')
            written += 1

        proof = appicon / 'app_icon_256.png'
        ground = CONTROL_GROUND if control else accent
        if proof.exists() and _mark_is_missing(proof, 256, ground):
            print(
                f'{app["name"]}: the icon is identical to a bare square, so '
                f'the mark drew nothing. See the note in render().',
                file=sys.stderr,
            )
            return 1

        for frame in frames:
            pathlib.Path(frame).unlink()

    print(f'{written} icon sets across {len(apps)} apps')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
