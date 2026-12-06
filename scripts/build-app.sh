#!/usr/bin/env bash
# Builds Tochka with SwiftPM and wraps the binary in a signed .app bundle.
#
#   scripts/build-app.sh            # release build -> build/Tochka.app
#   scripts/build-app.sh debug      # debug build
#   scripts/build-app.sh --install  # also copy to ~/Applications
set -euo pipefail

cd "$(dirname "$0")/.."

CONFIG="release"
INSTALL=0
for arg in "$@"; do
  case "$arg" in
    debug) CONFIG="debug" ;;
    release) CONFIG="release" ;;
    --install) INSTALL=1 ;;
    *) echo "unknown argument: $arg" >&2; exit 2 ;;
  esac
done

swift build -c "$CONFIG" --product Tochka
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

APP="build/Tochka.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Tochka" "$APP/Contents/MacOS/Tochka"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# App icon and menu bar icon (sources in Design/Icon).
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/MenuBarIcon.pdf "$APP/Contents/Resources/MenuBarIcon.pdf"
/usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist" >/dev/null

# Ad-hoc signature: enough to run locally and to register as a login item.
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP ($CONFIG)"

if [[ "$INSTALL" == 1 ]]; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/Tochka.app"
  cp -R "$APP" "$HOME/Applications/Tochka.app"
  echo "Installed to ~/Applications/Tochka.app"
fi
