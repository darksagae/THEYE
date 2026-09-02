#!/bin/bash
#
# Photograph every product web, both brightnesses, into docs/screenshots/.
#
#   scripts/web_capture/capture.sh
#
# Files land beside the desktop sweep's own — `web-01-home-light.png` next to
# `01-pos-terminal-light.png` — so one gallery can show a product's app and
# its web together, which is the comparison worth having.
#
# There is no Neon here and there does not need to be: `fake_portal.mjs`
# stands in, serving the union of every product's resources. What the pictures
# show is the pages, not the data.
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HERE="$ROOT/scripts/web_capture"
SHOTS="$ROOT/docs/screenshots"
PORTAL_PORT=${PORTAL_PORT:-4591}
WEB_PORT=${WEB_PORT:-4592}

shoot() {
  product="$1"; company="$2"; shift 2
  # A stale listener means the next product is photographed through the last
  # one's server, and every frame looks plausible and is wrong.
  fuser -k "$PORTAL_PORT/tcp" "$WEB_PORT/tcp" >/dev/null 2>&1
  sleep 1

  FAKE_PORT="$PORTAL_PORT" FAKE_PRODUCT="$product" FAKE_COMPANY="$company" \
    node "$HERE/fake_portal.mjs" >/dev/null 2>&1 &
  sleep 1
  ( cd "$ROOT/$product/web_app" && \
    PORTAL_ORIGIN="http://localhost:$PORTAL_PORT" \
    npx next start -p "$WEB_PORT" >/dev/null 2>&1 & )
  sleep 7

  mkdir -p "$SHOTS/$product"
  for mode in light dark; do
    # One browser per pass. Reusing it across passes left the emulated colour
    # scheme from the previous run in place often enough to matter.
    pkill -f "debugging-port=934[4]" >/dev/null 2>&1
    sleep 1
    node "$HERE/shoot.mjs" "$WEB_PORT" web "$SHOTS/$product" "$mode" "$@"
  done
  fuser -k "$PORTAL_PORT/tcp" "$WEB_PORT/tcp" >/dev/null 2>&1
  echo "$product done"
}

shoot pharma_pos          "Acme Pharmacy"       / /sales /books /inventory
shoot agri_pos            "Nakawa Agrovet"      / /sales /stock /books
shoot supermarket_pos     "Ntinda Supermarket"  / /sales /inventory /books
shoot school_manager      "St Mary's Primary"   / /arrears /fees /pupils
shoot secondary_manager   "Kibuli SS"           / /exams /fees /teachers
shoot campus_manager      "Nkumba University"   / /results /enrolments /fees
shoot property_manager    "Kigozi Lettings"     / /arrears /rent /properties
shoot membership_manager  "Kabira Club"         / /renewals /members /checkins
shoot restaurant_manager  "The Lawns"           / /orders /menu /books
shoot social_manager      "7VoidLabs Social"    / /queue /performance /media
shoot produce_system      "Kasese Produce Yard" / /offloading /onloading /trucks
