#!/bin/bash
# Build the Linux release zips for every THEYE product into dist/, using the
# exact filenames the store links to.
#
# Windows zips must be built on Windows and iOS on a Mac — Flutter cannot
# cross-compile either from Linux. On Windows:
#   flutter build windows --release
#   zip -r <app>_windows_x64.zip build/windows/x64/runner/Release/*
set -e
cd "$(dirname "$0")/.."
ROOT="$(pwd)"

mkdir -p dist
rm -f dist/*.zip

package() {
  local name="$1" dir="$2"
  echo "=== building $name ==="
  # build/flutter_assets is staging shared by every build mode. A debug run
  # drops a ~90 MB kernel_blob.bin there; a release build refreshes the other
  # assets but never deletes that file, and CMake then copies the whole
  # directory into the bundle. Clear both so the zip holds only AOT output.
  rm -rf "$dir/build/flutter_assets" "$dir/build/linux/x64/release/bundle"
  (cd "$dir" && flutter build linux --release >/dev/null)
  local bundle="$dir/build/linux/x64/release/bundle"
  if [ -e "$bundle/data/flutter_assets/kernel_blob.bin" ]; then
    echo "ERROR: $name release bundle contains a debug kernel blob" >&2
    exit 1
  fi
  (cd "$bundle" && zip -qr "$ROOT/dist/${name}_linux_x64.zip" .)
  echo "=== packaged dist/${name}_linux_x64.zip ==="
}

for app in agri_pos pharma_pos supermarket_pos produce_system movie_box \
           school_manager property_manager membership_manager restaurant_manager; do
  package "$app" "$app"
done
package car_sales_system car_sales_system/desktop_app

ls -la dist/
