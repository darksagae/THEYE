#!/usr/bin/env bash
# Runs once when the Codespace is created. Installs everything needed to
# build/run the Flutter desktop apps (car_sales_system, agri_pos, pharma_pos,
# supermarket_pos, produce_system) inside the noVNC desktop the desktop-lite
# feature provides.
set -euo pipefail

echo "==> Installing Flutter Linux desktop build dependencies"
sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  curl git unzip xz-utils zip libglu1-mesa \
  clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev

# Every product in this repo (.metadata in car_sales_system, agri_pos,
# pharma_pos, supermarket_pos, produce_system) was built against this exact
# Flutter revision. Later "stable" releases made IconData a final class,
# which breaks the font_awesome_flutter version this repo's pubspecs pin
# (it still extends IconData) -- so we pin to the revision the apps were
# actually written against instead of tracking latest stable.
#
# IMPORTANT: this must be a full clone, not a shallow single-SHA fetch.
# Flutter's own tool determines its version via `git describe --tags`; with
# no tags present (as a bare-SHA shallow fetch gives you) it falls back to
# an "unknown source" version, which then fails pub's SDK-constraint checks
# for packages like qr_flutter even though the toolchain itself is fine.
FLUTTER_REVISION="19074d12f7eaf6a8180cd4036a430c1d76de904e"
FLUTTER_DIR="$HOME/flutter"
if [ ! -d "$FLUTTER_DIR" ]; then
  echo "==> Cloning Flutter SDK (full history, so version tags resolve) and pinning to $FLUTTER_REVISION"
  git clone https://github.com/flutter/flutter.git "$FLUTTER_DIR"
  git -C "$FLUTTER_DIR" checkout "$FLUTTER_REVISION"
fi

if ! grep -q 'flutter/bin' "$HOME/.bashrc" 2>/dev/null; then
  echo 'export PATH="$HOME/flutter/bin:$PATH"' >> "$HOME/.bashrc"
fi
export PATH="$FLUTTER_DIR/bin:$PATH"

flutter config --enable-linux-desktop --no-analytics
flutter precache --linux
flutter doctor -v || true

cat <<'EOF'

==> Setup complete.

To see a Flutter app's real, interactive UI from your phone:
  1. Open the PORTS tab in this Codespace and open port 6080 in the browser
     (password: vscode) -- that's your virtual Linux desktop.
  2. In a Codespace terminal:
       cd car_sales_system/desktop_app   # or agri_pos, pharma_pos, etc.
       flutter pub get
       flutter run -d linux
  3. The app window opens inside the noVNC desktop tab -- click around it
     like a normal Windows/Linux machine.

To see the Next.js web apps instead:
  cd store_website   # or website_template
  npm install
  npm run dev
Then open the forwarded port 3000 from the PORTS tab.
EOF
