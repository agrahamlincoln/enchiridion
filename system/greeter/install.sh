#!/usr/bin/env bash
# Switch the login screen from ly to greetd + ReGreet, themed from the design
# tokens, or back again.
#
#   sudo bash system/greeter/install.sh            install and enable
#   sudo bash system/greeter/install.sh --revert   go back to ly
#
# Both take effect at the next boot. The running session is not touched.

set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SHARED=/var/lib/enchiridion-greeter

die() { echo "install.sh: $*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || die "run with sudo"
[[ -n "${SUDO_USER:-}" && "$SUDO_USER" != root ]] || die "run with sudo from your own account, not as root"

if [[ "${1:-}" == "--revert" ]]; then
    systemctl disable greetd.service
    systemctl enable ly@tty2.service
    echo "- ly is the login screen again from the next boot."
    exit 0
fi
[[ $# -eq 0 ]] || die "unknown argument '$1'"

[[ -f "$HERE/regreet.css" && -f "$HERE/regreet.toml" ]] || die "run theme/render.py first: the greeter theme is not rendered"

USER_HOME="$(getent passwd "$SUDO_USER" | cut -d: -f6)"
HYPR_DIR="$USER_HOME/.config/hypr"

pacman -S --needed --noconfirm greetd greetd-regreet

# The session's keyboard layout, so the password is typed the same way.
kb_variant=""
if [[ "$(tr -d '[:space:]' < "$HYPR_DIR/kb-layout" 2>/dev/null || echo dvorak)" == "dvorak" ]]; then
    kb_variant="dvorak"
fi

install -m 0644 "$HERE/config.toml" /etc/greetd/config.toml
install -m 0644 "$HERE/regreet.toml" /etc/greetd/regreet.toml
sed -e "s/@KB_VARIANT@/$kb_variant/" "$HERE/hyprland.lua" > /etc/greetd/hyprland.lua
chmod 0644 /etc/greetd/hyprland.lua

# The stylesheet and wallpaper live in a directory the user owns, so
# wallpaper-accent.py can update them without root. The greeter only reads it.
install -d -o "$SUDO_USER" -g greeter -m 0755 "$SHARED"
install -o "$SUDO_USER" -g greeter -m 0644 "$HERE/regreet.css" "$SHARED/regreet.css"

# Start on the password prompt: ReGreet otherwise opens on its user and
# session pickers until someone has logged in once.
if [[ ! -s /var/lib/regreet/state.toml ]]; then
    install -d -o greeter -g greeter -m 0755 /var/lib/regreet
    printf 'last_user = "%s"\n\n[user_to_last_sess]\n%s = "Hyprland"\n' "$SUDO_USER" "$SUDO_USER" > /var/lib/regreet/state.toml
    chown greeter:greeter /var/lib/regreet/state.toml
fi

# ly may run on any tty (Arch's default is tty2), so disable every instance.
for unit in /etc/systemd/system/*.wants/ly@*.service; do
    if [[ -L "$unit" ]]; then
        systemctl disable "$(basename "$unit")"
    fi
done
systemctl enable greetd.service

echo "- greetd + ReGreet is the login screen from the next boot."
echo "- The wallpaper appears on it after the next wallpaper change in your session."
echo "- To go back: sudo bash $HERE/install.sh --revert"
