#!/usr/bin/env bash
# Idempotent setup for the Enchiridion dotfiles.
# Installs prerequisites, system packages, dotfiles, and bash configuration.
# Safe to run on a fresh machine or an already-configured one.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
DOTFILES_DIR="$REPO_DIR/dotfiles"

echo "--- Enchiridion Setup ---"
echo "Repository: $REPO_DIR"

OS="$(uname)"

# Helper: read a package list file, stripping comments and blank lines
read_packages() {
    grep -v '^\s*#' "$REPO_DIR/packages/$1" | grep -v '^\s*$' | tr '\n' ' '
}

# Helper: stow a dotfiles target idempotently. Stow succeeds when the links
# already exist; it fails, and links nothing, when a real file is in the way.
stow_target() {
    local target="$1" output
    if output="$(stow -t ~ --dotfiles --ignore='CLAUDE\.md' --ignore='README\.md' -S "$target" 2>&1)"; then
        echo "  Stowed $target."
    else
        echo "  ERROR: $target was not stowed. Move the conflicting files away and re-run:" >&2
        echo "$output" >&2
    fi
}

# ── Prerequisites ─────────────────────────────────────────────────────

echo -e "\n--- Prerequisites ---"

if [[ "$OS" == "Linux" ]]; then
    echo "Detected Linux (Arch)."

    if ! command -v stow &>/dev/null; then
        echo "-> Installing base prerequisites..."
        sudo pacman -S --noconfirm --needed base-devel git stow
    else
        echo "- stow already installed."
    fi

    if ! command -v paru &>/dev/null; then
        echo "-> Building paru from AUR..."
        # paru builds with cargo. Install rustup first, or makepkg pulls in the
        # rust package, which conflicts with rustup from the package list.
        sudo pacman -S --noconfirm --needed rustup
        rustup default &>/dev/null || rustup default stable
        PARU_DIR="$(mktemp -d)"
        git clone https://aur.archlinux.org/paru.git "$PARU_DIR/paru"
        pushd "$PARU_DIR/paru" > /dev/null
        makepkg -si --noconfirm
        popd > /dev/null
        rm -rf "$PARU_DIR"
        echo "- paru installed."
    else
        echo "- paru already installed."
    fi

elif [[ "$OS" == "Darwin" ]]; then
    echo "Detected macOS."

    if ! xcode-select -p &>/dev/null; then
        echo "-> Installing Xcode Command Line Tools..."
        xcode-select --install
        echo "   Re-run this script after installation completes."
        exit 0
    else
        echo "- Xcode CLI tools already installed."
    fi

    if ! command -v brew &>/dev/null; then
        echo "-> Installing Homebrew..."
        /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
        eval "$(/opt/homebrew/bin/brew shellenv)"
    else
        echo "- Homebrew already installed."
    fi

    if ! command -v stow &>/dev/null; then
        echo "-> Installing stow..."
        brew install stow
    else
        echo "- stow already installed."
    fi

else
    echo "Unsupported OS: $OS" >&2
    exit 1
fi

# ── macOS Defaults ────────────────────────────────────────────────────

if [[ "$OS" == "Darwin" ]]; then
    echo -e "\n--- macOS Defaults ---"
    "$REPO_DIR/macos-defaults.sh"
fi

# ── System Packages ───────────────────────────────────────────────────

echo -e "\n--- System Packages ---"

if [[ "$OS" == "Linux" ]]; then
    echo "-> Installing pacman packages..."
    sudo pacman -S --noconfirm --needed $(read_packages arch-pacman.txt)

    echo "-> Installing AUR packages..."
    paru -S --noconfirm --needed $(read_packages arch-aur.txt)

    # SOF firmware: install only if SOF/ACP PDM audio hardware is detected
    # (needed for internal speakers/mic on modern AMD/Intel laptops)
    if grep -qiE 'sof|acppdm|acp-pdm' /proc/asound/cards 2>/dev/null; then
        echo "-> SOF/ACP PDM audio hardware detected, installing sof-firmware..."
        sudo pacman -S --noconfirm --needed sof-firmware
        echo "- sof-firmware installed."
    else
        echo "- No SOF audio hardware detected, skipping sof-firmware."
    fi

    # Bluetooth: install only if hardware is detected
    has_bluetooth=false
    if (command -v lspci &>/dev/null && lspci | grep -qi bluetooth) || \
       (command -v lsusb &>/dev/null && lsusb | grep -qi bluetooth) || \
       { [[ -d /sys/class/bluetooth ]] && compgen -G "/sys/class/bluetooth/hci*" &>/dev/null; }; then
        has_bluetooth=true
    fi

    if $has_bluetooth; then
        echo "-> Bluetooth hardware detected, installing bluez..."
        sudo pacman -S --noconfirm --needed bluez bluez-utils blueman
        sudo systemctl enable bluetooth.service
        echo "- bluez + blueman installed and bluetooth.service enabled."
    else
        echo "- No Bluetooth hardware detected, skipping bluez."
    fi

    # Fingerprint: install and configure only if a sensor is detected
    # Strategy: keep fprintd OUT of PAM entirely — ly and sudo don't handle
    # concurrent fingerprint+password well. Only hyprlock uses fingerprint,
    # via its native D-Bus auth block (parallel with password).
    if compgen -G "/sys/class/fingerprint/*" &>/dev/null; then
        echo "-> Fingerprint sensor detected, installing fprintd..."
        sudo pacman -S --noconfirm --needed fprintd
        # Clean up fprintd from system-wide and login PAM (blocks ly)
        for pamfile in system-auth ly; do
            if grep -q pam_fprintd /etc/pam.d/$pamfile; then
                sudo sed -i '/pam_fprintd/d' /etc/pam.d/$pamfile
                echo "- Removed pam_fprintd from $pamfile."
            fi
        done
        # Add fprintd to sudo (scan finger or wait 10s for password fallback)
        if ! grep -q pam_fprintd /etc/pam.d/sudo; then
            sudo sed -i '/^auth/i auth       sufficient   pam_fprintd.so max_tries=1 timeout=10' /etc/pam.d/sudo
            echo "- PAM configured for fingerprint sudo (10s timeout)."
        else
            echo "- sudo already configured for fingerprint."
        fi
        # Enroll fingerprint interactively (used by hyprlock only)
        if ! fprintd-list "$USER" 2>/dev/null | grep -q "right-index-finger"; then
            echo "-> Enrolling right index finger (touch the sensor repeatedly)..."
            sudo fprintd-enroll -f right-index-finger "$USER"
            echo "- Fingerprint enrolled."
        else
            echo "- Fingerprint already enrolled."
        fi
    else
        echo "- No fingerprint sensor detected, skipping fprintd."
    fi

    # Power button: open power menu instead of instant shutdown
    # Uses a logind.conf.d drop-in so it survives systemd upgrades
    if [[ ! -f /etc/systemd/logind.conf.d/power-button.conf ]]; then
        echo "-> Configuring power button to open power menu..."
        sudo mkdir -p /etc/systemd/logind.conf.d
        printf '[Login]\nHandlePowerKey=ignore\n' | sudo tee /etc/systemd/logind.conf.d/power-button.conf > /dev/null
        echo "- Power button set to ignore (Hyprland handles it via wlogout)."
    else
        echo "- Power button already configured."
    fi

    # TPM2 disk unlock: auto-unlock LUKS root via TPM2 so users only enter
    # their password once (at ly login) instead of twice (cryptroot + login).
    # Only runs if: TPM2 exists, LUKS root is detected, and not already enrolled.
    luks_dev=""
    if [[ -c /dev/tpmrm0 ]]; then
        # Find the LUKS device backing cryptroot
        luks_dev=$(lsblk -nrpo NAME,FSTYPE | awk '$2 == "crypto_LUKS" {print $1; exit}')
    fi
    if [[ -n "$luks_dev" ]]; then
        if sudo systemd-cryptenroll "$luks_dev" --tpm2-device=list &>/dev/null; then
            # Check if TPM2 is already enrolled
            if ! sudo cryptsetup luksDump "$luks_dev" 2>/dev/null | grep -q "systemd-tpm2"; then
                echo "-> Enrolling TPM2 for automatic disk unlock..."
                echo "   (You will be prompted for your LUKS passphrase)"
                sudo systemd-cryptenroll "$luks_dev" --tpm2-device=auto --tpm2-pcrs=7
                echo "- TPM2 enrolled. Disk will auto-unlock on trusted boot."
                echo "  NOTE: Your passphrase still works as a fallback."
            else
                echo "- TPM2 already enrolled for disk unlock."
            fi
        fi
    else
        echo "- No TPM2 + LUKS detected, skipping auto-unlock."
    fi

    # Quiet boot: suppress normal systemd/kernel output during boot.
    # Errors and interactive prompts (e.g. LUKS passphrase) still show.
    BOOT_ENTRY="/boot/loader/entries/arch.conf"
    if [[ -f "$BOOT_ENTRY" ]] && ! grep -q 'quiet' "$BOOT_ENTRY"; then
        echo "-> Enabling quiet boot..."
        sudo sed -i '/^options / s/$/ quiet loglevel=3 systemd.show_status=auto splash/' "$BOOT_ENTRY"
        echo "- Quiet boot enabled (errors and prompts still visible)."
    elif [[ -f "$BOOT_ENTRY" ]] && ! grep -q 'splash' "$BOOT_ENTRY"; then
        echo "-> Adding splash to boot entry..."
        sudo sed -i '/^options / s/$/ splash/' "$BOOT_ENTRY"
        echo "- splash parameter added."
    else
        echo "- Quiet boot already configured (or no systemd-boot entry found)."
    fi

    # Plymouth boot splash: show Arch logo animation during boot instead
    # of a black screen. Requires plymouth hook in initramfs.
    if command -v plymouth-set-default-theme &>/dev/null; then
        CURRENT_THEME="$(plymouth-set-default-theme 2>/dev/null)"
        if [[ "$CURRENT_THEME" != "arch-logo" ]]; then
            echo "-> Setting Plymouth theme to arch-logo..."
            sudo plymouth-set-default-theme -R arch-logo
            echo "- Plymouth theme set and initramfs rebuilt."
        else
            echo "- Plymouth theme already set to arch-logo."
        fi
        # Ensure plymouth hook is in mkinitcpio
        if ! grep -q 'plymouth' /etc/mkinitcpio.conf; then
            echo "-> Adding plymouth hook to mkinitcpio..."
            sudo sed -i 's/\(base systemd\)/\1 plymouth/' /etc/mkinitcpio.conf
            sudo mkinitcpio -P
            echo "- plymouth hook added and initramfs rebuilt."
        else
            echo "- plymouth hook already configured."
        fi
    else
        echo "- Plymouth not installed, skipping boot splash."
    fi

    # Swap and hibernate support: create swap file sized to RAM.
    # Swap file lives inside the LUKS volume, so it's encrypted at rest automatically.
    # Hibernate backs the suspend-then-hibernate sleep mode configured below.
    # NOTE: 'linux' 7.0 to 7.2.14 had an amdgpu/TTM eviction NULL-deref
    # (ttm_lru_bulk_move_del) that hard-hangs on resume. If it comes back, boot
    # the linux-lts entry; see docs/suspend-resume-issue.md.
    BOOT_ENTRY="/boot/loader/entries/arch.conf"
    SWAPFILE="/swapfile"
    # Swap must be >= RAM for hibernate to write the full memory image
    SWAP_SIZE_GB=$(awk '/MemTotal/ {printf "%d", ($2 / 1048576) + 1}' /proc/meminfo)

    if [[ -f "$BOOT_ENTRY" ]] && grep -q 'cryptroot' "$BOOT_ENTRY"; then
        # Create swap file if it doesn't exist
        if [[ ! -f "$SWAPFILE" ]]; then
            echo "-> Creating ${SWAP_SIZE_GB}G swap file..."
            sudo dd if=/dev/zero of="$SWAPFILE" bs=1M count=$((SWAP_SIZE_GB * 1024)) status=progress
            sudo chmod 600 "$SWAPFILE"
            sudo mkswap "$SWAPFILE"
            sudo swapon "$SWAPFILE"
            echo "- Swap file created and activated."
        else
            # Ensure swap is active
            if ! swapon --show | grep -q "$SWAPFILE"; then
                sudo swapon "$SWAPFILE"
            fi
            echo "- Swap file already exists."
        fi

        # Add swap to /etc/fstab if not already present
        if ! grep -q "$SWAPFILE" /etc/fstab; then
            echo "$SWAPFILE none swap defaults 0 0" | sudo tee -a /etc/fstab > /dev/null
            echo "- Swap file added to /etc/fstab."
        else
            echo "- Swap file already in /etc/fstab."
        fi

        # Resume kernel parameters tell the initramfs where the hibernate image
        # is. Without them the machine cold-boots after hibernating and the
        # session is lost. Every boot entry needs them, the LTS one included.
        # resume_offset is where the swap file starts on disk. It only moves if
        # the file is recreated, so it is rechecked on every run and corrected.
        RESUME_OFFSET=$(sudo filefrag -v "$SWAPFILE" | awk '$1=="0:" {print $4}' | sed 's/\.\.//')
        if [[ -z "$RESUME_OFFSET" ]]; then
            echo "- WARNING: Could not determine swap file offset. Run 'sudo filefrag -v $SWAPFILE' manually."
        else
            for entry in "$BOOT_ENTRY" /boot/loader/entries/arch-lts.conf; do
                [[ -f "$entry" ]] || continue
                if grep -qE "resume_offset=${RESUME_OFFSET}([[:space:]]|$)" "$entry"; then
                    echo "- Resume parameters already in $(basename "$entry")."
                elif grep -q 'resume_offset=' "$entry"; then
                    echo "-> Swap file moved; updating resume_offset in $(basename "$entry")..."
                    sudo sed -i -E "/^options[[:space:]]/ s|resume_offset=[0-9]+|resume_offset=${RESUME_OFFSET}|" "$entry"
                    echo "- resume_offset=${RESUME_OFFSET} set."
                else
                    echo "-> Adding resume parameters to $(basename "$entry")..."
                    sudo sed -i -E "/^options[[:space:]]/ s|$| resume=/dev/mapper/cryptroot resume_offset=${RESUME_OFFSET}|" "$entry"
                    echo "- resume=/dev/mapper/cryptroot resume_offset=${RESUME_OFFSET} added."
                fi
            done
        fi

        # A busybox initramfs (base/udev/encrypt) reads those parameters only
        # through the 'resume' hook, which must run after 'encrypt' unlocks the
        # volume holding the swap file. A systemd initramfs resumes on its own.
        MKINITCPIO_CONF="/etc/mkinitcpio.conf"
        if grep -qE '^HOOKS=.*\bsystemd\b' "$MKINITCPIO_CONF"; then
            echo "- systemd initramfs resumes from hibernate natively."
        elif grep -qE '^HOOKS=.*\bresume\b' "$MKINITCPIO_CONF"; then
            echo "- resume hook already in initramfs."
        elif grep -qE '^HOOKS=.*\bencrypt\b' "$MKINITCPIO_CONF"; then
            echo "-> Adding resume hook to mkinitcpio..."
            sudo sed -i -E '/^HOOKS=/ s/\bencrypt\b/encrypt resume/' "$MKINITCPIO_CONF"
            sudo mkinitcpio -P
            echo "- resume hook added and initramfs rebuilt. Reboot before the next hibernate."
        else
            echo "- WARNING: no 'encrypt' or 'systemd' hook in $MKINITCPIO_CONF; add the 'resume' hook manually."
        fi

        # Lid close: suspend-then-hibernate (takes effect after reboot). Suspend
        # (s2idle) for the first 6h saves battery with instant resume; after that
        # it hands off to hibernate for zero drain.
        LID_CONF="/etc/systemd/logind.conf.d/lid-sleep.conf"
        if ! grep -qs '^HandleLidSwitch=suspend-then-hibernate$' "$LID_CONF"; then
            echo "-> Setting lid close to suspend-then-hibernate..."
            sudo mkdir -p /etc/systemd/logind.conf.d
            printf '[Login]\nHandleLidSwitch=suspend-then-hibernate\nHandleLidSwitchExternalPower=suspend-then-hibernate\nHandleLidSwitchDocked=ignore\n' \
                | sudo tee "$LID_CONF" > /dev/null
            sudo rm -f /etc/systemd/logind.conf.d/lid-hibernate.conf
            echo "- Lid close set to suspend-then-hibernate."
        else
            echo "- Lid close already configured."
        fi

        # Hand off from suspend to hibernate after 6h asleep (or early on low
        # battery), so a forgotten laptop powers off instead of draining. 6h keeps
        # instant-resume s2idle for typical daytime sleeps; only longer ones (e.g.
        # overnight) fall through to zero-drain hibernate.
        if ! grep -qs '^HibernateDelaySec=6h$' /etc/systemd/sleep.conf.d/hibernate-delay.conf; then
            echo "-> Setting suspend-to-hibernate handoff delay (6h)..."
            sudo mkdir -p /etc/systemd/sleep.conf.d
            printf '[Sleep]\nHibernateDelaySec=6h\n' \
                | sudo tee /etc/systemd/sleep.conf.d/hibernate-delay.conf > /dev/null
            echo "- HibernateDelaySec=6h configured."
        else
            echo "- Suspend-to-hibernate delay already configured."
        fi
    else
        echo "- No LUKS + systemd-boot detected, skipping swap/hibernate setup."
    fi

    # Fallback kernel: linux-lts is installed via arch-pacman.txt as a known-good
    # boot option for when the mainline 'linux' kernel regresses (e.g. the 7.0
    # amdgpu/TTM hibernate-resume lockup). Create its boot entry by cloning the
    # options line from arch.conf so LUKS/resume parameters stay in sync.
    BOOT_ENTRY="/boot/loader/entries/arch.conf"
    LTS_ENTRY="/boot/loader/entries/arch-lts.conf"
    if [[ -f /boot/vmlinuz-linux-lts && -f "$BOOT_ENTRY" ]]; then
        if [[ ! -f "$LTS_ENTRY" ]]; then
            echo "-> Creating systemd-boot entry for linux-lts..."
            {
                echo "title   Arch Linux (LTS)"
                echo "linux   /vmlinuz-linux-lts"
                echo "initrd  /initramfs-linux-lts.img"
                grep '^options' "$BOOT_ENTRY"
            } | sudo tee "$LTS_ENTRY" > /dev/null
            echo "- arch-lts.conf created."
        else
            echo "- linux-lts boot entry already exists."
        fi

        # Default to the mainline 'linux' entry; linux-lts stays in the boot menu
        # as the fallback. This also moves a machine off an earlier LTS pin.
        LOADER_CONF="/boot/loader/loader.conf"
        if [[ ! -f "$LOADER_CONF" ]]; then
            echo "- No $LOADER_CONF, skipping default boot entry."
        elif grep -qE '^default[[:space:]]+arch\.conf[[:space:]]*$' "$LOADER_CONF"; then
            echo "- Default boot entry already arch.conf."
        else
            echo "-> Setting linux as the default boot entry..."
            # A loader.conf may have no 'default' line at all, so add one then.
            if grep -qE '^default[[:space:]]' "$LOADER_CONF"; then
                sudo sed -i -E 's/^default[[:space:]].*/default arch.conf/' "$LOADER_CONF"
            else
                echo "default arch.conf" | sudo tee -a "$LOADER_CONF" > /dev/null
            fi
            echo "- Default boot entry set to arch.conf."
        fi
    else
        echo "- linux-lts or systemd-boot entry not present, skipping LTS boot entry."
    fi

    # SysRq safety net: enable the REISUB key sequence so a kernel soft lockup
    # (interrupts still serviced) can be escaped with a synced reboot instead of
    # a hard power-off. 244 = unraw(4) + sync(16) + remount-ro(32) +
    # signal-tasks(64) + reboot(128); excludes console/dmesg dumping keys.
    if [[ ! -f /etc/sysctl.d/99-sysrq.conf ]]; then
        echo "-> Enabling SysRq keys for emergency recovery (REISUB)..."
        printf 'kernel.sysrq = 244\n' | sudo tee /etc/sysctl.d/99-sysrq.conf > /dev/null
        sudo sysctl --quiet kernel.sysrq=244
        echo "- SysRq enabled (Alt+SysRq+R,E,I,S,U,B to recover from lockups)."
    else
        echo "- SysRq already configured."
    fi

elif [[ "$OS" == "Darwin" ]]; then
    echo "-> Checking Homebrew taps..."
    for tap in $(read_packages brew-taps.txt); do
        if ! brew tap | grep -q "^${tap}$"; then
            echo "   Tapping $tap..."
            brew tap "$tap" || echo "   ! could not tap $tap (check gh auth for private taps)"
        else
            echo "   - $tap already tapped."
        fi
    done

    echo "-> Installing Homebrew formulae..."
    brew install $(read_packages brew-formulae.txt) 2>/dev/null || true

    echo "-> Installing dev tools..."
    brew install $(read_packages brew-devtools.txt) 2>/dev/null || true

    # Machine-local package list, gitignored and copied between machines by hand
    if [[ -f "$REPO_DIR/packages/brew-private.txt" ]]; then
        echo "-> Installing private packages..."
        brew install $(read_packages brew-private.txt) 2>/dev/null \
            || echo "   ! some private packages failed (run 'gh auth login', then re-run setup)"
    fi

    echo "-> Installing Homebrew casks..."
    brew install --cask $(read_packages brew-casks.txt) 2>/dev/null || true

    # Build SbarLua if not present
    if ! lua -e "require('sketchybar')" &>/dev/null; then
        echo "-> Building SbarLua from source..."
        SBARLUA_DIR="$(mktemp -d)"
        git clone https://github.com/FelixKratz/SbarLua.git "$SBARLUA_DIR/SbarLua"
        pushd "$SBARLUA_DIR/SbarLua" > /dev/null
        make install
        popd > /dev/null
        rm -rf "$SBARLUA_DIR"
        echo "- SbarLua installed."
    else
        echo "- SbarLua already installed."
    fi

    # Download sketchybar-app-font if not present
    FONT_FILE="$HOME/Library/Fonts/sketchybar-app-font.ttf"
    if [[ ! -f "$FONT_FILE" ]]; then
        echo "-> Downloading sketchybar-app-font..."
        mkdir -p "$HOME/Library/Fonts"
        curl -fsSL -o "$FONT_FILE" \
            "https://github.com/kvndrsslr/sketchybar-app-font/releases/download/v2.0.28/sketchybar-app-font.ttf"
        echo "- sketchybar-app-font installed."
    else
        echo "- sketchybar-app-font already installed."
    fi

    # Start window-manager services (grant Accessibility to yabai/skhd in
    # System Settings > Privacy & Security afterwards)
    echo "-> Starting window-manager services..."
    for svc in yabai skhd; do
        if ! launchctl list | grep -q "com\.[a-z]*\.${svc}\$"; then
            "$svc" --start-service || echo "   ! could not start $svc"
        else
            echo "   - $svc already running."
        fi
    done
    for svc in sketchybar borders; do
        brew services start "$svc" >/dev/null && echo "   - $svc service running."
    done

    echo "-> Per-project tools install through each repo's 'just setup' recipe."
fi

# ── Rust Toolchain ───────────────────────────────────────────────────

echo -e "\n--- Rust Toolchain ---"

if [[ "$OS" == "Linux" ]]; then
    # rustup is installed via pacman; just ensure a default toolchain exists
    if command -v rustup &>/dev/null; then
        if ! rustup default &>/dev/null 2>&1; then
            echo "-> Installing stable Rust toolchain via rustup..."
            rustup default stable
            echo "- Stable toolchain installed."
        else
            echo "- Rust toolchain already configured ($(rustup default | awk '{print $1}'))."
        fi
    else
        echo "- rustup not found, skipping toolchain setup."
    fi
elif [[ "$OS" == "Darwin" ]]; then
    # rustup-init is installed via Homebrew; initialize if no toolchain present
    if command -v rustup &>/dev/null; then
        if ! rustup default &>/dev/null 2>&1; then
            echo "-> Installing stable Rust toolchain via rustup..."
            rustup default stable
            echo "- Stable toolchain installed."
        else
            echo "- Rust toolchain already configured ($(rustup default | awk '{print $1}'))."
        fi
    elif command -v rustup-init &>/dev/null; then
        echo "-> Initializing rustup with stable toolchain..."
        rustup-init -y --no-modify-profile
        echo "- Stable toolchain installed."
    else
        echo "- rustup not found, skipping toolchain setup."
    fi
fi

# ── Dotfiles ──────────────────────────────────────────────────────────

echo -e "\n--- Dotfiles ---"

# Render the design tokens into the configs before they are linked. The
# rendered files are gitignored: a fresh checkout has none of them.
python3 "$REPO_DIR/theme/render.py"

pushd "$DOTFILES_DIR" > /dev/null
if [[ "$OS" == "Darwin" ]]; then
    for target in kitty yabai skhd borders sketchybar git zed vim; do
        stow_target "$target"
    done
else
    # Create the user unit directory first. Otherwise stow links the whole of
    # ~/.config/systemd into the hypr package, and every unit installed or
    # enabled later is written into this repo.
    # The same goes for gtk-3.0, where GTK writes this machine's bookmarks.
    mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user" "$HOME/.config/gtk-3.0"
    for target in kitty hypr wayle wlogout zed vim rofi gtk qt6ct wpaperd thumbnailers; do
        stow_target "$target"
    done

    # File chooser bookmarks are per machine, so they are not stowed. Only the
    # projects folder is added everywhere. A link here is left over from when
    # the gtk package held the file.
    GTK_BOOKMARKS="$HOME/.config/gtk-3.0/bookmarks"
    if [[ -L "$GTK_BOOKMARKS" ]]; then
        rm "$GTK_BOOKMARKS"
    fi
    if ! grep -qxF "file://$HOME/projects" "$GTK_BOOKMARKS" 2>/dev/null; then
        echo "file://$HOME/projects" >> "$GTK_BOOKMARKS"
    fi
fi
popd > /dev/null

# Zen Browser: symlink theme into active profile (can't use stow — random profile dir)
# Zen manages its own chrome/ directory, so we symlink individual files into it.
# The workspace accent color lives in zen-sessions.jsonlz4 (binary), patched separately.
# Zen stores profiles in ~/.zen, ~/.config/zen or ~/Library/Application Support/zen.
ZEN_DIR=""
for candidate in "$HOME/.zen" "$HOME/.config/zen" "$HOME/Library/Application Support/zen"; do
    if [[ -f "$candidate/profiles.ini" ]]; then
        ZEN_DIR="$candidate"
        break
    fi
done
ZEN_SRC="$DOTFILES_DIR/zen-browser"
if [[ -n "$ZEN_DIR" ]]; then
    # Find the active profile — [Install*] Default= takes precedence
    ZEN_PROFILE_REL=$(awk -F= '/^\[Install/{inst=1} /^\[/{if(!/^\[Install/)inst=0} inst && /^Default=/{print $2; exit}' "$ZEN_DIR/profiles.ini")
    # Fallback: [Profile*] with Default=1
    if [[ -z "$ZEN_PROFILE_REL" ]]; then
        ZEN_PROFILE_REL=$(awk -F= '/^\[/{section=$0} /^Default=1/{found=section} /^Path=/{if(section==found) print $2}' "$ZEN_DIR/profiles.ini")
    fi
    if [[ -n "$ZEN_PROFILE_REL" ]]; then
        ZEN_PROFILE="$ZEN_DIR/$ZEN_PROFILE_REL"
        mkdir -p "$ZEN_PROFILE/chrome"
        # Symlink userChrome.css and userContent.css into existing chrome/ dir
        for cssfile in userChrome.css userContent.css; do
            if [[ -L "$ZEN_PROFILE/chrome/$cssfile" ]]; then
                echo "- Zen Browser $cssfile already symlinked."
            else
                ln -sf "$ZEN_SRC/chrome/$cssfile" "$ZEN_PROFILE/chrome/$cssfile"
                echo "  Symlinked Zen Browser $cssfile."
            fi
        done
        # Symlink user.js
        if [[ -L "$ZEN_PROFILE/user.js" ]]; then
            echo "- Zen Browser user.js already symlinked."
        else
            ln -sf "$ZEN_SRC/user.js" "$ZEN_PROFILE/user.js"
            echo "  Symlinked Zen Browser user.js."
        fi
        # Patch workspace accent color to Arch Blue
        if [[ -f "$ZEN_PROFILE/zen-sessions.jsonlz4" ]]; then
            ZEN_PY=python3
            if ! python3 -c 'import lz4.block' 2>/dev/null; then
                python3 -m venv "$HOME/.cache/enchiridion-venv" \
                    && "$HOME/.cache/enchiridion-venv/bin/pip" install -q lz4 \
                    && ZEN_PY="$HOME/.cache/enchiridion-venv/bin/python"
            fi
            "$ZEN_PY" "$ZEN_SRC/patch-zen-theme.py"
        else
            echo "- Zen Browser: no session file yet. Launch Zen, close it, and re-run setup.sh."
        fi
    else
        echo "- Zen Browser: no profile found in profiles.ini."
    fi
else
    echo "- Zen Browser: not installed or no profile yet, skipping theme."
fi

# ── Desktop Theme (Linux) ────────────────────────────────────────────

if [[ "$OS" == "Linux" ]]; then
    echo -e "\n--- Desktop Theme ---"
    # Set dark mode preference for GTK apps via gsettings
    if command -v gsettings &>/dev/null; then
        gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'
        gsettings set org.gnome.desktop.interface gtk-theme 'adw-gtk3-dark'
        gsettings set org.gnome.desktop.interface icon-theme 'Papirus-Dark'
        gsettings set org.gnome.desktop.interface cursor-theme 'Phinger Cursors (light)'
        gsettings set org.gnome.desktop.interface cursor-size 32
        # The UI font comes from the design tokens, through the rendered settings.ini.
        gsettings set org.gnome.desktop.interface font-name \
            "$(sed -n 's/^gtk-font-name=//p' "$REPO_DIR/dotfiles/gtk/dot-config/gtk-3.0/settings.ini")"
        gsettings set org.gnome.desktop.interface font-antialiasing 'rgba'
        gsettings set org.gnome.desktop.interface font-hinting 'slight'
        echo "- Dark theme and font settings applied via gsettings."
    else
        echo "- gsettings not available, skipping desktop theme."
    fi

    # Login screen (ly): background, text, border and error colours from the
    # design tokens. ly takes 0xSSRRGGBB, where SS is a style (01 = bold).
    LY_CONFIG=/etc/ly/config.ini
    TOKENS_JSON="$DOTFILES_DIR/hypr/dot-config/hypr/tokens.json"
    if [[ -f "$LY_CONFIG" && -f "$TOKENS_JSON" ]]; then
        ly_changed=0
        while read -r ly_key ly_style ly_token; do
            ly_value="0x${ly_style}$(jq -r ".color.${ly_token}" "$TOKENS_JSON" | tr -d '#' | tr 'a-f' 'A-F')"
            if ! grep -q "^${ly_key} = ${ly_value}$" "$LY_CONFIG"; then
                sudo sed -i "s/^${ly_key} = .*/${ly_key} = ${ly_value}/" "$LY_CONFIG"
                ly_changed=1
            fi
        done <<'LY'
bg 00 bg
fg 00 fg
border_fg 00 stroke_strong
error_bg 00 bg
error_fg 01 critical
LY
        if (( ly_changed )); then
            echo "- Login screen colours set (shown at the next login)."
        else
            echo "- Login screen colours already set."
        fi
    fi
fi

# ── Default Image Viewer (Linux) ─────────────────────────────────────

# f3d's native plugin claims image/* and would otherwise win the default,
# rendering photos as lit textures in a 3D scene.
if [[ "$OS" == "Linux" ]]; then
    echo -e "\n--- Default Image Viewer ---"
    if [[ -f /usr/share/applications/org.gnome.Loupe.desktop ]]; then
        xdg-mime default org.gnome.Loupe.desktop \
            image/png image/jpeg image/gif image/webp image/bmp image/tiff \
            image/avif image/heif image/jxl image/svg+xml image/x-icon
        echo "- Loupe set as default image viewer."
    else
        echo "- Loupe not installed, skipping image viewer default."
    fi
fi

# ── Autoclick (Linux, opt-in) ─────────────────────────────────────────

# Hold-to-autoclick is a per-host opt-in: it grants this user read access to
# every input device, which is not a trade worth making on a machine that will
# never use it. Enable with:
#     touch ~/.config/hypr/autoclick-enabled && ./setup.sh
if [[ "$OS" == "Linux" && -f "$HOME/.config/hypr/autoclick-enabled" ]]; then
    echo -e "\n--- Autoclick ---"

    echo "-> Installing ydotool..."
    sudo pacman -S --noconfirm --needed ydotool

    # ydotoold opens /dev/uinput, which is root-only by default. Tagging the
    # node "uaccess" makes logind grant an ACL to the seat user instead. Steam
    # and game-devices-udev ship equivalent rules, but neither is a dependency
    # here, so ship our own rather than inheriting uinput access by accident.
    UINPUT_RULE=/etc/udev/rules.d/99-uinput-uaccess.rules

    if [[ ! -f "$UINPUT_RULE" ]]; then
        echo "-> Installing uinput udev rule..."
        sudo tee "$UINPUT_RULE" > /dev/null <<'EOF'
# Grant the seat-local user an ACL on /dev/uinput so ydotoold can run
# unprivileged. Managed by the Enchiridion (setup.sh).
KERNEL=="uinput", SUBSYSTEM=="misc", TAG+="uaccess", OPTIONS+="static_node=uinput"
EOF
        sudo udevadm control --reload-rules
        sudo udevadm trigger --subsystem-match=misc --sysname-match=uinput
        echo "- uinput udev rule installed."
    else
        echo "- uinput udev rule already present."
    fi

    # autoclick.py reads key state off /dev/input/event*, which is 0660
    # root:input. Note this grants read access to every input device, i.e.
    # anything typed on this machine -- the standard cost of unprivileged evdev.
    if ! id -nG "$USER" | grep -qw input; then
        echo "-> Adding $USER to the 'input' group (evdev read access)..."
        sudo usermod -aG input "$USER"
        echo "- Added. Log out and back in for it to take effect."
    else
        echo "- $USER already in the 'input' group."
    fi
fi

# ── Available Upgrades (Linux) ────────────────────────────────────────

if [[ "$OS" == "Linux" ]]; then
    echo -e "\n--- Available Upgrades ---"
    AVAIL_UP_SRC="$REPO_DIR/bashrc/available-upgrades"

    echo "-> Linking available-upgrades.sh..."
    sudo ln -sf "$AVAIL_UP_SRC/available-upgrades.sh" /usr/local/bin/available-upgrades.sh
    echo "- available-upgrades.sh linked."

    mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
    for unit in available-upgrades.service available-upgrades.timer; do
        echo "-> Installing user unit $unit..."
        ln -sf "$AVAIL_UP_SRC/$unit" "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/$unit"
    done
    systemctl --user daemon-reload
    if ! systemctl --user is-enabled --quiet available-upgrades.timer 2>/dev/null; then
        systemctl --user enable --now available-upgrades.timer
        echo "- available-upgrades.timer enabled (user unit)."
    else
        echo "- available-upgrades.timer already enabled."
    fi
fi

# ── Bash Configuration ────────────────────────────────────────────────

echo -e "\n--- Bash Configuration ---"

pushd "$REPO_DIR/bashrc" > /dev/null
stow -t ~ --dotfiles --ignore='CLAUDE\.md' --ignore='README\.md' -S bashinit
popd > /dev/null
echo "- bashinit stowed."

# Go fetches GOPRIVATE modules with git over https, which has no credentials
# here. Rewrite the owner's GitHub URLs to ssh, which does.
if ! git config --global --get-all url."git@github.com:agrahamlincoln/".insteadOf | grep -qx "https://github.com/agrahamlincoln/"; then
    git config --global --add url."git@github.com:agrahamlincoln/".insteadOf "https://github.com/agrahamlincoln/"
    echo "- Private GitHub modules fetch over ssh."
else
    echo "- Private GitHub ssh rewrite already configured."
fi
# makepkg ignores ~/.gitconfig (GIT_CONFIG_GLOBAL=/dev/null) and reads only
# /etc/makepkg.d/gitconfig, so local tatara builds need the rewrite there too.
if [[ "$OS" == "Linux" ]] && ! git config --file /etc/makepkg.d/gitconfig --get-all url."git@github.com:agrahamlincoln/".insteadOf 2>/dev/null | grep -qx "https://github.com/agrahamlincoln/"; then
    sudo git config --file /etc/makepkg.d/gitconfig --add url."git@github.com:agrahamlincoln/".insteadOf "https://github.com/agrahamlincoln/"
    echo "- makepkg fetches private GitHub modules over ssh."
fi

if ! grep -q "source ~/.config/bashinit/bashinit.sh" ~/.bashrc; then
    echo "source ~/.config/bashinit/bashinit.sh" >> ~/.bashrc
    echo "- Added source line to ~/.bashrc."
else
    echo "- ~/.bashrc already configured."
fi

# macOS login shells read ~/.bash_profile, not ~/.bashrc
if [[ "$OS" == "Darwin" ]] && ! grep -qs 'bashrc' ~/.bash_profile; then
    echo '[ -r ~/.bashrc ] && . ~/.bashrc' >> ~/.bash_profile
    echo "- Added ~/.bashrc source line to ~/.bash_profile."
fi

# Git identity and commit signing are machine-local (~/.gitconfig)
if [[ -z "$(git config --global user.email 2>/dev/null)" ]]; then
    echo "! Set your git identity: git config --global user.name/user.email (and commit.gpgsign if you sign)."
fi

# ──────────────────────────────────────────────────────────────────────

echo -e "\n--- Setup Complete ---"
