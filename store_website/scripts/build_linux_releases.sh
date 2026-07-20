#!/bin/bash
# Build Linux release zips for all THEYE POS/produce products into dist/.
# The Car Sales System desktop app is built separately (see car_sales_system/).
# Windows zips must be built on Windows: flutter build windows --release,
# then zip build/windows/x64/runner/Release as <app>_windows_x64.zip.
set -e
cd "$(dirname "$0")/.."
mkdir -p dist
for app in agri_pos pharma_pos supermarket_pos produce_system; do
  echo "=== building $app ==="
  (cd "$app" && flutter build linux --release)
  bundle="$app/build/linux/x64/release/bundle"
  (cd "$bundle" && zip -qr "$(pwd -P | sed "s#$app/build.*##")dist/${app}_linux_x64.zip" .)
  echo "=== packaged dist/${app}_linux_x64.zip ==="
done
ls -la dist
