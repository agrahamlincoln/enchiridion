#!/usr/bin/env bash
# Generate Wayle's config.toml from config.base.toml plus host-type overrides.
# wayle.sh runs this at launch and wallpaper-accent.py runs it when the accent
# changes; Wayle reloads the file when it is rewritten.
#   - Desktop: bar scale 1.0, no battery or backlight modules
#   - Laptop:  bar scale 0.8, all modules enabled (base config defaults)

set -euo pipefail

WAYLE_DIR="$HOME/.config/wayle"
BASE_CONFIG="$WAYLE_DIR/config.base.toml"
CONFIG="$WAYLE_DIR/config.toml"
HOST_TYPE_FILE="$HOME/.config/hypr/host-type"

# Read host type; default to desktop
if [[ -f "$HOST_TYPE_FILE" ]]; then
    HOST_TYPE="$(tr -d '[:space:]' < "$HOST_TYPE_FILE")"
else
    HOST_TYPE="desktop"
fi

# Write to a temporary file and rename, so Wayle never reads a half-written config.
cp "$BASE_CONFIG" "$CONFIG.tmp"
if [[ "$HOST_TYPE" == "desktop" ]]; then
    sed -i -e 's/^scale = 0\.8$/scale = 1.0/' -e 's/"battery", //' -e 's/"custom-backlight", //' "$CONFIG.tmp"
fi
mv "$CONFIG.tmp" "$CONFIG"
