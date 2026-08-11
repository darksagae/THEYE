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

FLUTTER_DIR="$HOME/flutter"
if [ ! -d "$FLUTTER_DIR" ]; then
  echo "==> Cloning Flutter SDK (stable channel)"
  git clone --branch stable --depth 1 https://github.com/flutter/flutter.git "$FLUTTER_DIR"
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
