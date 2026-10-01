#!/usr/bin/env bash
# Screenshot every tab of every THEYE product, in both brightnesses.
#
# Runs each product's real Linux release build under Xvfb, signs in, and walks
# the sidebar with xdotool. Not a widget test: this is the shipped binary with
# the shipped database, which is the only thing that can show a screen nobody
# converted rendering white-on-white.
#
#   scripts/capture_screens.sh                 # everything
#   scripts/capture_screens.sh restaurant_manager agri_pos
#
# Each product is seeded from scratch first — the seeders are not idempotent,
# and a half-seeded database photographs worse than an empty one.
#
# Output: docs/screenshots/<product>/<nn>-<mode>.png
#
# Two things worth knowing before reading the output. The sidebar is walked by
# clicking down a column of fixed positions rather than by asking the app what
# its tabs are, so a click that lands on nothing produces a duplicate of the
# previous screen; duplicates are dropped by hash afterwards.
#
# What this does NOT reach is a screen's own inner tabs. Agri's Inventory, for
# one, carries Commodity Catalog / Replenishment Ledger / Change History inside
# it, and only the first is ever photographed — the walk knows about the
# sidebar and nothing else. Several of the estate's widest tables live on those
# inner tabs, so their layout is still unverified.
#
# And brightness is set before launch, not clicked to. Every product resolves it
# through the same shared ThemeProvider, which persists the choice under
# `flutter.theye_theme_mode` in that product's shared_preferences.json — so each
# product is run twice, once with that key written light and once dark. Driving
# it through each product's Settings screen instead would mean thirteen
# different Settings layouts, and would photograph the first tab in the wrong
# brightness every time.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/docs/screenshots_4k"
DISPLAY_NUM=":97"
SCREEN="4000x2600x24"

# product | binary path | state to clear | seeder directory | family | app id
#
# "state to clear" is a `;`-separated list of paths under $HOME, wiped before
# seeding because the seeders are not idempotent. It is a list of paths rather
# than one folder because the estate does not agree on where a database lives:
# eight products keep one under ~/Theye/<Product>/data and the three tills share
# ~/Theye/data, both through TheyeStorage; produce and car sales predate it and
# go through path_provider instead, which on Linux means
# ~/.local/share/<application id>.
#
# The app id is the GTK application id from `linux/CMakeLists.txt`. It is
# spelled out here rather than derived because it is both where the window's
# WM_CLASS comes from and where SharedPreferences keeps its file, and the
# estate uses two namespaces for it.
#
# The family decides where the login fields and the sidebar rows are. `shell`
# is the shared PosShell the eight newer products use; `till` is the four
# legacy tills, whose login card sits lower and whose sidebar is a 280px
# column of taller rows; `yard` is car sales, which opens a smaller window.
PRODUCTS=(
  "restaurant_manager|restaurant_manager/build/linux/x64/release/bundle/restaurant_manager|Theye/RestaurantManager|restaurant_manager|shell|uk.void7.restaurant_manager"
  "property_manager|property_manager/build/linux/x64/release/bundle/property_manager|Theye/PropertyManager|property_manager|shell|uk.void7.property_manager"
  "membership_manager|membership_manager/build/linux/x64/release/bundle/membership_manager|Theye/MembershipManager|membership_manager|shell|uk.void7.membership_manager"
  "social_manager|social_manager/build/linux/x64/release/bundle/social_manager|Theye/SocialManager|social_manager|shell|uk.void7.social_manager"
  "school_manager|school_manager/build/linux/x64/release/bundle/school_manager|Theye/SchoolManager|school_manager|shell|uk.void7.school_manager"
  "secondary_manager|secondary_manager/build/linux/x64/release/bundle/secondary_manager|Theye/SecondaryManager|secondary_manager|shell|uk.void7.secondary_manager"
  "campus_manager|campus_manager/build/linux/x64/release/bundle/campus_manager|Theye/CampusManager|campus_manager|shell|uk.void7.campus_manager"
  "movie_box|movie_box/build/linux/x64/release/bundle/movie_box|Theye/MovieBox|movie_box|shell|uk.void7.movie_box"
  "forex_terminal|forex_terminal/build/linux/x64/release/bundle/forex_terminal|Theye/ForexTerminal|forex_terminal|shell|uk.void7.forex_terminal"
  "agri_pos|agri_pos/build/linux/x64/release/bundle/agri_pos|Theye/data/agri_pos.db;Theye/photos/agri_pos|agri_pos|till|uk.sevenvoid.agri_pos"
  "pharma_pos|pharma_pos/build/linux/x64/release/bundle/pharma_pos|Theye/data/pharma_pos.db;Theye/photos/pharma_pos|pharma_pos|till|uk.sevenvoid.pharma_pos"
  "supermarket_pos|supermarket_pos/build/linux/x64/release/bundle/supermarket_pos|Theye/data/supermarket_pos.db;Theye/photos/supermarket_pos|supermarket_pos|till|uk.sevenvoid.supermarket_pos"
  "produce_system|produce_system/build/linux/x64/release/bundle/produce_system|.local/share/uk.sevenvoid.produce_system|produce_system|till|uk.sevenvoid.produce_system"
  "car_sales_system|car_sales_system/desktop_app/build/linux/x64/release/bundle/car_sales_system|.local/share/uk.sevenvoid.car_sales_system|car_sales_system/desktop_app|yard|uk.sevenvoid.car_sales_system"
)

start_display() {
  pkill -f "Xvfb $DISPLAY_NUM" 2>/dev/null || true
  sleep 1
  Xvfb "$DISPLAY_NUM" -screen 0 "$SCREEN" >/dev/null 2>&1 &
  sleep 2
}

# Every coordinate in this file is measured against the window, not the screen,
# because that is what a screenshot shows and so what can actually be measured.
# xdotool clicks in screen coordinates, so the window's own origin is added
# back at click time.
#
# For most products the two are the same -- their window fills the 1400x900
# display, so it sits at 0,0 -- which is why this went unnoticed. Car sales
# asks for 1280x800 and the server places it at 60,50, and every click in its
# login form landed 60 across and 50 down from where it was aimed: in the
# photograph beside the form. It came back with both fields empty and
# "Please enter your username" under them.
WIN_X=0
WIN_Y=0

read_window_origin() {
  local win="$1" line
  WIN_X=0
  WIN_Y=0
  line=$(xdotool getwindowgeometry --shell "$win" 2>/dev/null) || return 0
  eval "$(echo "$line" | grep -E '^(X|Y)=')" 2>/dev/null || return 0
  WIN_X=${X:-0}
  WIN_Y=${Y:-0}
}

# Click a point given in window coordinates.
click_in_window() {
  xdotool mousemove $(( $1 + WIN_X )) $(( $2 + WIN_Y )) click 1
}

# Signs in as the manager. Every login has a role selector and refuses a manager
# account picked as staff, so Manager is chosen first — which is the guard
# working, not a bug to route around.
#
# The card sits in a different place per family, so the three click targets are
# passed in rather than assumed. Coordinates come from reading a real capture of
# each family's login screen, not from the layout code: the card is centred in
# whatever window the compositor gave it.
type_login() {
  local ux="$1" uy="$2" px="$3" py="$4" rx="${5:-}" ry="${6:-}"
  # Car sales has no role selector — it authenticates one local account and
  # reads the role off it — so the first click is skipped rather than aimed at
  # empty space, where it would land in the login card and steal the focus.
  [ -n "$rx" ] && { click_in_window "$rx" "$ry"; sleep 1; }
  click_in_window "$ux" "$uy"; sleep 1
  xdotool key ctrl+a; xdotool type --delay 40 "manager"; sleep 1
  click_in_window "$px" "$py"; sleep 1
  xdotool key ctrl+a; xdotool type --delay 40 "manager"; sleep 1
  # Return rather than a click on Sign in: car sales opens a 1024x640 window
  # and its login card does not fit, so the button is below the visible area.
  xdotool key Return; sleep 10
}

sign_in() {
  case "$1" in
    till) type_login 3147 1449 3147 1647 3408 1251 ;;
    yard) type_login 2877 1179 2877 1464 ;;
    *)    type_login 2880 1353 2880 1611 3153 1092 ;;
  esac
}

# The window is found by WM_CLASS, not by title.
#
# MaterialApp sets the title to the company name once one is configured, and to
# the product's display name before that — "Secondary Management", never
# "secondary_manager". Searching by name found some products and silently
# missed others depending on what their seeder had written.
#
# WM_CLASS is the GTK application id from `linux/CMakeLists.txt`, and the estate
# has two namespaces: the four legacy tills are `uk.sevenvoid.<product>` and the
# rest are `uk.void7.<product>`. Both are tried, then the bare product name —
# xdotool matches --class as a substring, so that catches either.
#
# And the LAST match, not the first. There is no window manager on this display,
# so a killed app can leave its window behind; searching returns them oldest
# first, and the oldest is the one nobody is drawing into any more. Every
# capture of car sales came back solid black until this was `tail`.
find_window() {
  local name="$1" win
  for cls in "uk.void7.$name" "uk.sevenvoid.$name" "$name"; do
    win=$(xdotool search --onlyvisible --class "$cls" 2>/dev/null | tail -1)
    [ -n "$win" ] && { echo "$win"; return; }
  done
  xdotool search --onlyvisible --name "$name" 2>/dev/null | tail -1
}

# The sidebar rows, per family. Each list runs past the last real tab so no
# product is cut short; a click that lands on empty space repeats the previous
# screen and is dropped by hash afterwards.
#
# What is deliberately NOT in these lists is the Log out row, which every
# sidebar ends with. Clicking it mid-sweep would sign the walker out and
# photograph the login screen ten more times.
sidebar_rows() {
  case "$1" in
    # 280px column, 50px pitch, first row under the company card.
    till) echo 639 789 939 1089 1239 1389 1539 1689 1839 ;;
    # Same 50px pitch, but the column starts lower: car sales' company card is
    # two lines of text taller. Re-measured from a signed-in 1280x800 capture;
    # the old list started 36px high and drifted further down the column with
    # every row.
    yard) echo 711 867 1017 1167 1317 1467 1617 1767 1917 ;;
    # The shared PosShell, whose rows are 41px apart.
    *)    echo 402 525 648 771 894 1017 1140 1263 1386 1509 1632 1755 ;;
  esac
}

# Car sales asks for a 1280x800 window, and whether it gets one depends on the
# display: there is no window manager here to grant the request, so it has
# opened at both that and its 1024x640 minimum on different runs. At the
# smaller size its own sidebar does not fit -- Reports, Settings and Log out
# sit below the bottom edge -- and, worse, the login fields move, so a single
# pair of click coordinates cannot describe both.
#
# So the window is squared up to 1280x800 BEFORE anything is typed into it,
# which both fixes the sidebar and makes the login coordinates mean one thing.
# Resizing directly is what a window manager would have done, and photographs
# what a real desktop shows rather than an artefact of the capture rig.
resize_window() {
  local family="$1" win="$2"
  [ "$family" = "yard" ] || return 0
  xdotool windowsize "$win" 3840 2400
  sleep 4
}

# Brightness is a preference, so it is written rather than clicked.
#
# ThemeProvider reads `theye_theme_mode` through SharedPreferences, which on
# Linux is a flat JSON file per application id with every key prefixed
# `flutter.`. The file is merged rather than replaced: it also holds the theme's
# colour triples and a migration marker, and rewriting it whole would quietly
# reset those to defaults.
set_mode() {
  local appid="$1" mode="$2"
  local f="$HOME/.local/share/$appid/shared_preferences.json"
  mkdir -p "$(dirname "$f")"
  MODE="$mode" python3 "$ROOT/scripts/set_theme_mode.py" "$f"
}

# Car sales puts Payments, Demand Letters, Reminders and Reports behind a PIN
# (AccessGate, default 235711 -- see lib/utils/access_gate.dart, guarded by
# its own test/access_gate_test.dart), and prompts again on every visit --
# there is no "unlocked for this session". The dialog is modal and refuses a
# barrier tap, so a walker that ignores it photographs the same locked dialog
# for every tab after the first, which is exactly what the first run of this
# did: nine tabs came back as six screens.
#
# Only the rows that are actually gated get the code. Typing it at an ungated
# screen would put "235711" in whatever search box had the focus and filter
# the list out from under the screenshot.
gated_rows() {
  case "$1" in
    yard) echo 1167 1317 1467 1617 ;;
    *)    echo ;;
  esac
}

# The dialog is centred in the 1280x800 window the yard is squared up to, so
# these two points are measured from a real capture of it rather than guessed.
readonly kGateFieldX=1920 kGateFieldY=1245
readonly kGateOkX=2184 kGateOkY=1440

answer_gate() {
  # Clicked into, not just typed at. There is no window manager on this
  # display to hand the dialog the keyboard, so a bare `xdotool type` goes to
  # whatever had focus before -- the PIN never arrived, the dialog stayed open
  # and modal, and every row after it photographed the same blocked screen.
  # That is what turned nine tabs into four.
  #
  # And the PIN itself was wrong. This typed "5216" for a long time, which is
  # a *stale* code: home_screen.dart used to hardcode `_kAccessCode = '5216'`
  # directly, before AccessGate took over gating the four tabs with its own
  # persisted, changeable code, default "235711". The dialog never accepted
  # "5216" as a result -- every attempt failed silently, the field never got
  # cleared, and each following gated row just appended another wrong "5216"
  # onto the same still-open text field. No amount of waiting around the
  # click was ever going to fix a PIN that was never right to begin with.
  sleep 3
  click_in_window $kGateFieldX $kGateFieldY
  sleep 1
  xdotool type --delay 40 "235711"
  sleep 1
  click_in_window $kGateOkX $kGateOkY
  sleep 3
}

capture_product() {
  local name="$1" family="$2" mode="$3"
  local win
  win=$(find_window "$name")
  [ -z "$win" ] && { echo "  ! no window for $name"; return 1; }

  mkdir -p "$OUT/$name"
  # Every sidebar in the estate is a column on the left at the same x; only the
  # rows differ.
  local n=0 gated
  gated=" $(gated_rows "$family") "
  for y in $(sidebar_rows "$family"); do
    n=$((n + 1))
    click_in_window 420 "$y"
    sleep 2
    [[ "$gated" == *" $y "* ]] && answer_gate
    sleep 3
    import -window "$win" "$OUT/$name/$(printf '%02d' $n)-$mode.png" 2>/dev/null
  done
}

# Two files with the same content are the same screen reached twice — a click
# that landed on nothing. Keep the first.
#
# Within one brightness only. The light and dark runs are compared separately,
# because a screen that renders identically in both is not a duplicate click —
# it is a screen ignoring the theme, which is a finding rather than noise.
dedupe() {
  local dir="$1" mode="$2"
  declare -A seen
  for f in "$dir"/*-"$mode".png; do
    [ -e "$f" ] || continue
    local h
    h=$(md5sum "$f" | cut -d' ' -f1)
    if [ -n "${seen[$h]:-}" ]; then rm -f "$f"; else seen[$h]=1; fi
  done
}

main() {
  export PATH="/root/flutter/bin:$PATH"
  export DISPLAY="$DISPLAY_NUM"
  export GDK_SCALE=3
  start_display

  local wanted=("$@")
  for row in "${PRODUCTS[@]}"; do
    IFS='|' read -r name bin folder seeddir family appid <<<"$row"
    if [ ${#wanted[@]} -gt 0 ]; then
      local match=0
      for w in "${wanted[@]}"; do [ "$w" = "$name" ] && match=1; done
      [ $match -eq 0 ] && continue
    fi

    echo "=== $name"
    if [ ! -x "$ROOT/$bin" ]; then
      echo "  ! not built — run flutter build linux --release in $seeddir"
      continue
    fi

    # This script does not build. It photographs whatever bundle is on disk,
    # so a bundle older than the source photographs the *previous* version of
    # the product and reports success -- a whole sweep spent proving a change
    # that was never in the binary. Loud, and skipped, rather than silent.
    #
    # Compared against lib/libapp.so, NOT the executable beside it. The
    # executable is the C++ launcher and CMake does not relink it when only
    # Dart changed, so its mtime sits at whenever the runner last changed --
    # months old on a settled product. Every Dart line ends up in libapp.so
    # instead. Checking the wrong one of those two marks every product stale
    # on every sweep, which is how this guard was first written.
    stamp="$(dirname "$ROOT/$bin")/lib/libapp.so"
    [ -f "$stamp" ] || stamp="$ROOT/$bin"
    newest_source=$(find "$ROOT/$seeddir/lib" -name '*.dart' -newer "$stamp" \
      -print -quit 2>/dev/null)
    if [ -n "$newest_source" ]; then
      echo "  ! STALE BUILD — $(basename "$newest_source") is newer than the"
      echo "    bundle. Run: (cd $seeddir && flutter build linux --release)"
      echo "    Skipped, because photographing it would prove nothing."
      continue
    fi

    IFS=';' read -ra paths <<<"$folder"
    for pth in "${paths[@]}"; do rm -rf "${HOME:?}/$pth"; done
    if [ -f "$ROOT/$seeddir/tool/seed_demo.dart" ]; then
      # The exit code is not the signal here. The seeders written for this
      # sweep wrap their work in `test(...)`, but the eight that predate it use
      # a bare `main()`, so `flutter test` seeds the database and then exits
      # non-zero with "No tests were found". What matters is whether a database
      # appeared, so that is what is checked.
      (cd "$ROOT/$seeddir" && timeout 600 flutter test tool/seed_demo.dart \
        >/dev/null 2>&1) || true
      # Optional second pass: some products' base seeder only covers customers
      # and stock, leaving Invoices/Payments/Reports etc at zero. Where a
      # seed_invoices.dart exists it runs against that same real database
      # right after, so those screens have something in them too.
      if [ -f "$ROOT/$seeddir/tool/seed_invoices.dart" ]; then
        (cd "$ROOT/$seeddir" && timeout 600 flutter test tool/seed_invoices.dart \
          >/dev/null 2>&1) || true
      fi
      local found=0
      for pth in "${paths[@]}"; do
        [ -f "$HOME/$pth" ] && found=1
        [ -d "$HOME/$pth" ] && [ -n "$(find "$HOME/$pth" -name '*.db' -print -quit)" ] \
          && found=1
      done
      [ $found -eq 0 ] && echo "  ! no database after seeding; screens will be empty"
    fi

    mkdir -p "$OUT/$name"
    local proc win
    proc=$(basename "$bin")

    for mode in light; do  # light theme only, per the founder's call
      # -x matches the process NAME, not the command line. `pkill -f` would
      # match this script's own arguments and kill the sweep partway through.
      pkill -x "$proc" 2>/dev/null || true
      sleep 1
      # A killed app leaves its window behind on a display with no window
      # manager, and find_window would go on photographing that dead black
      # rectangle. A fresh server per run is cheaper than reaping them.
      start_display
      set_mode "$appid" "$mode"
      "$ROOT/$bin" >/dev/null 2>&1 &
      sleep 18  # bigger (3840px) surface, a little more warm-up time

      win=$(find_window "$name")
      [ -n "$win" ] && import -window "$win" "$OUT/$name/00-login-$mode.png" \
        2>/dev/null

      # Where this window actually sits, so window coordinates can be clicked.
      [ -n "$win" ] && read_window_origin "$win"

      # Before signing in, not after: the login coordinates below are measured
      # against a 1280x800 window, so the window has to be that size first.
      [ -n "$win" ] && { resize_window "$family" "$win"; read_window_origin "$win"; }
      sign_in "$family"
      capture_product "$name" "$family" "$mode"

      pkill -x "$proc" 2>/dev/null || true
      sleep 2
    done

    dedupe "$OUT/$name" light
    dedupe "$OUT/$name" dark
    echo "  captured $(ls "$OUT/$name" | wc -l) screens"
  done

  pkill -x Xvfb 2>/dev/null || true
}

main "$@"
