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
rm -f dist/*.zip dist/*.apk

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
           school_manager secondary_manager campus_manager property_manager \
           membership_manager \
           restaurant_manager social_manager forex_terminal; do
  package "$app" "$app"
done
package car_sales_system car_sales_system/desktop_app

# The four control apps. They are Flutter desktop apps like everything above —
# an owner who wants the control centre on the same machine as the till should
# get one, and until now the release script simply did not build them.
for owner in agri_pos pharma_pos supermarket_pos produce_system; do
  package "${owner}_control" "$owner/control_app"
done

# Movie Box also ships on Android. Guarded, because this script's job is Linux
# zips and most people running it will not have an Android SDK — a missing SDK
# should skip the APK, not fail the whole release.
if [ -n "${ANDROID_HOME:-}${ANDROID_SDK_ROOT:-}" ]; then
  echo "=== building movie_box APKs ==="
  (cd movie_box && flutter build apk --release --split-per-abi >/dev/null)
  # arm64 is what Android TV boxes and modern phones run, and it is the one the
  # store links to. The others go alongside for older hardware.
  for abi in arm64-v8a armeabi-v7a x86_64; do
    src="movie_box/build/app/outputs/flutter-apk/app-${abi}-release.apk"
    [ -f "$src" ] || continue
    case "$abi" in
      arm64-v8a)   name=arm64 ;;
      armeabi-v7a) name=arm32 ;;
      *)           name="$abi" ;;
    esac
    cp "$src" "dist/movie_box_android_${name}.apk"
    echo "=== packaged dist/movie_box_android_${name}.apk ==="
  done
else
  echo "=== skipping movie_box APKs: no ANDROID_HOME/ANDROID_SDK_ROOT ==="
fi

ls -la dist/
