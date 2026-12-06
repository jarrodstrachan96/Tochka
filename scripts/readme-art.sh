#!/bin/bash
# Regenerates the README images in docs/images.
# Renders the real Settings and menu panel views from a debug build (off screen, with demo
# settings; your saved settings aren't touched), then draws the banner, demo and framing.
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build-app.sh debug
shots="$(mktemp -d)"
open -W -n --env TOCHKA_RENDER_SCREENSHOTS="$shots" build/Tochka.app
swift scripts/readme-art.swift "$PWD" "$shots"
echo "Rebuild the release app with scripts/build-app.sh before running Tochka from build/."
