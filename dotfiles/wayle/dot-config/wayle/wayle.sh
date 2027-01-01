#!/usr/bin/env bash
# Wayle launcher — generates host-specific config (generate-config.sh) and
# starts the desktop shell.

LOGTAG="wayle"
WAYLE_DIR="$HOME/.config/wayle"

log() { echo "$1" | systemd-cat -t "$LOGTAG"; }

# Stop a running shell first (its process is named "wayle").
if pgrep -x wayle >/dev/null; then
    log "Stopping the running wayle shell..."
    wayle panel stop 2>&1 | systemd-cat -t "$LOGTAG"
    sleep 0.5
fi

# Install icons if not present
ICON_DIR="$HOME/.local/share/wayle/icons"
if [[ ! -d "$ICON_DIR" ]] || [[ -z "$(ls -A "$ICON_DIR" 2>/dev/null)" ]]; then
    log "Installing wayle icons..."
    wayle icons setup 2>&1 | systemd-cat -t "$LOGTAG"

    # Install icon sets we need for workspace app icons and modules
    wayle icons install lucide terminal brain globe zap app-window sun moon monitor \
        thermometer bell bell-dot bell-off package hard-drive music cat \
        heart heart-crack external-link 2>&1 | systemd-cat -t "$LOGTAG"
    wayle icons install tabler brand-vscode sword minus 2>&1 | systemd-cat -t "$LOGTAG"
    wayle icons install simple-icons discord steam firefox 2>&1 | systemd-cat -t "$LOGTAG"
fi

# --- Generate config.toml from base + host-type overrides ---

if ! bash "$WAYLE_DIR/generate-config.sh"; then
    log "ERROR: could not generate config.toml"
    exit 1
fi

log "Starting wayle-shell..."
exec wayle panel start 2>&1 | systemd-cat -t "$LOGTAG"
