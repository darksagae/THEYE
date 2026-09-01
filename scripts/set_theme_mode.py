#!/usr/bin/env python3
"""Set the persisted theme brightness in a product's shared_preferences.json.

Used by capture_screens.sh to photograph every product in both brightnesses
without walking thirteen different Settings screens. Every THEYE product
resolves its brightness through the shared ThemeProvider, which reads
`theye_theme_mode` via SharedPreferences — one flat JSON file per application
id, with every key prefixed `flutter.`.

The file is read and merged rather than replaced. It also carries the theme's
colour triples and a migration marker, and a product that finds those missing
rebuilds them from defaults, which would discard whatever palette it had.

    MODE=dark set_theme_mode.py ~/.local/share/uk.void7.movie_box/shared_preferences.json
"""

import json
import os
import sys

MODES = ('light', 'dark', 'system')


def main() -> int:
    if len(sys.argv) != 2:
        print('usage: MODE=<light|dark|system> set_theme_mode.py <prefs.json>',
              file=sys.stderr)
        return 2

    mode = os.environ.get('MODE', '').strip()
    if mode not in MODES:
        print(f'MODE must be one of {", ".join(MODES)}, not {mode!r}',
              file=sys.stderr)
        return 2

    path = sys.argv[1]
    # A missing or half-written file is the normal first-run case, not an
    # error: the product has simply never saved a preference yet.
    try:
        with open(path) as fh:
            data = json.load(fh)
    except (OSError, ValueError):
        data = {}
    if not isinstance(data, dict):
        data = {}

    data['flutter.theye_theme_mode'] = mode
    with open(path, 'w') as fh:
        json.dump(data, fh, indent=2)
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
