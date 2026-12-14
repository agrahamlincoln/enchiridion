#!/usr/bin/env bash
# Enchiridion sandbox: a throwaway Arch VM that runs this repo's desktop, so a
# change can be tried and screenshotted before it reaches a real machine.
#
# The VM boots the official Arch cloud image under QEMU/KVM with a virgl GPU
# and no window (egl-headless). The checkout this script lives in is shared
# into the guest over 9p at ~/projects/enchiridion, so the guest's stow
# symlinks resolve into it and an edit on the host is live in the guest.
#
# Run it from a git worktree, not from the checkout the host's own ~/.config
# links into: the per-host files (host-type, kb-layout, monitor-scale) and Wayle's
# generated config are written into the shared tree.
#
# Prerequisite: qemu-desktop (packages/arch-pacman.txt).
#
# Usage: sandbox.sh <command>
#   create                 Download the image, provision the base VM (slow, once)
#   up [--profile desktop|laptop] [--kb qwerty|dvorak] [--gui] [--no-login]
#                          Boot the VM and log in to Hyprland through ly
#   login                  Log in at the greeter (after up --no-login)
#   down                   Shut the VM down
#   reset                  Discard changes made since `create`
#   destroy                Delete all sandbox state
#   status                 Show whether the VM is running
#   ssh [cmd...]           Shell (or one command) in the guest
#   exec <cmd...>          Launch a program in the session (returns at once)
#   run <cmd...>           Run a command in the session and wait for it
#   hypr <args...>         hyprctl in the guest
#   shot [file.png]        Screenshot the Hyprland session (grim)
#   console [file.png]     Screenshot the display itself (ly greeter, boot)
#   greeter [file.png]     Screenshot the graphical greeter (system/greeter)
#   key <combo>            Send a key combination, e.g. ret, ctrl-alt-f2
#   click <x> <y>          Left-click at a pixel position in a `shot` screenshot
#   type <text>            Type lowercase letters, digits and spaces (physical
#                          keys: with --kb dvorak the guest remaps them)
#   vt <n>                 Switch the guest to virtual terminal n (ly is on 1)
#   setup                  Re-run setup.sh in the guest (after adding files)
#   log                    Print the guest's serial console log

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TREE="${SANDBOX_TREE:-$(git -C "$SCRIPT_DIR" rev-parse --show-toplevel)}"
STATE="${SANDBOX_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/enchiridion-sandbox}"
SHOTS="${SANDBOX_SHOTS:-$STATE/shots}"
WALLPAPERS="${SANDBOX_WALLPAPERS:-$HOME/.local/share/bijutsu/packs}"
SSH_PORT="${SANDBOX_SSH_PORT:-2222}"
MEMORY="${SANDBOX_MEMORY:-8G}"
CPUS="${SANDBOX_CPUS:-6}"
DISK_SIZE="${SANDBOX_DISK_SIZE:-40G}"

IMAGE_URL="https://geo.mirror.pkgbuild.com/images/latest/Arch-Linux-x86_64-cloudimg.qcow2"
IMAGE="$STATE/arch-cloudimg.qcow2"
BASE="$STATE/base.qcow2"
DISK="$STATE/disk.qcow2"
SEED="$STATE/seed"
CLIENT_KEY="$STATE/client_ed25519"
HOST_KEY="$STATE/guest_host_ed25519"
KNOWN_HOSTS="$STATE/known_hosts"
PIDFILE="$STATE/qemu.pid"
QMP_SOCK="$STATE/qmp.sock"
SERIAL_LOG="$STATE/serial.log"
GUEST_USER="graham"
GUEST_PASSWORD="sandbox"
GUEST_TREE="/home/$GUEST_USER/projects/enchiridion"
HYPR_DIR="$TREE/dotfiles/hypr/dot-config/hypr"

die() { echo "sandbox: $*" >&2; exit 1; }
info() { echo "sandbox: $*" >&2; }

# ── Guards ───────────────────────────────────────────────────────────

require_qemu() {
    command -v qemu-system-x86_64 >/dev/null || die "qemu-system-x86_64 not found. Install qemu-desktop."
    [[ -w /dev/kvm ]] || die "/dev/kvm is not writable; KVM is required."
}

# The guest writes per-host files into the shared tree. If that tree is the
# one the host's ~/.config links into, those writes change the host's desktop.
require_separate_tree() {
    local live
    live="$(readlink -f "$HOME/.config/hypr" 2>/dev/null || true)"
    if [[ "$live" == "$TREE"/* && "${SANDBOX_ALLOW_LIVE_TREE:-0}" != 1 ]]; then
        die "$TREE is the checkout this machine's ~/.config links into.
Run the sandbox from a worktree instead:
  git -C $TREE worktree add ../enchiridion-sandbox -b sandbox
  ../enchiridion-sandbox/sandbox/sandbox.sh up"
    fi
}

running() {
    [[ -f "$PIDFILE" ]] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null
}

require_running() {
    running || die "the VM is not running. Start it with: sandbox.sh up"
}

# ── SSH ──────────────────────────────────────────────────────────────

# Host verification stays on: the guest's host key is generated here and
# installed by cloud-init, so known_hosts is correct before first contact.
gssh() {
    ssh -i "$CLIENT_KEY" -p "$SSH_PORT" \
        -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=5 \
        -o UserKnownHostsFile="$KNOWN_HOSTS" -o StrictHostKeyChecking=yes \
        -o LogLevel=ERROR "$GUEST_USER@127.0.0.1" "$@"
}

# Run a command with the guest session's Wayland and Hyprland environment.
grun() {
    gssh sandbox-env "$(printf '%q ' "$@")"
}

wait_for_ssh() {
    local deadline=$((SECONDS + ${1:-300}))
    until gssh true 2>/dev/null; do
        running || die "QEMU exited while booting. See: sandbox.sh log"
        (( SECONDS < deadline )) || die "the guest did not answer SSH in time. See: sandbox.sh log"
        sleep 3
    done
}

# ── QMP ──────────────────────────────────────────────────────────────

# Send one QMP command (a JSON object) and print its return value.
qmp() {
    python3 - "$QMP_SOCK" "$1" <<'PY'
import json
import socket
import sys

sock = socket.socket(socket.AF_UNIX)
sock.connect(sys.argv[1])
stream = sock.makefile("rw")


def reply():
    while True:
        message = json.loads(stream.readline())
        if "event" not in message:
            return message


reply()  # greeting
result = {}
for command in ({"execute": "qmp_capabilities"}, json.loads(sys.argv[2])):
    stream.write(json.dumps(command) + "\n")
    stream.flush()
    result = reply()
if "error" in result:
    sys.exit("qmp: " + result["error"]["desc"])
print(json.dumps(result.get("return", {})))
PY
}

# Press the given qcodes together, e.g. `send_keys ctrl alt f2`.
send_keys() {
    local keys="" code
    for code in "$@"; do
        keys+="${keys:+,}{\"type\":\"qcode\",\"data\":\"$code\"}"
    done
    qmp "{\"execute\":\"send-key\",\"arguments\":{\"keys\":[$keys]}}" >/dev/null
}

# ── State ────────────────────────────────────────────────────────────

fetch_image() {
    [[ -f "$IMAGE" ]] && return
    info "downloading the Arch cloud image..."
    curl -fL --progress-bar -o "$IMAGE.part" "$IMAGE_URL"
    local expected actual
    expected="$(curl -fsSL "$IMAGE_URL.SHA256" | awk '{print $1}')"
    actual="$(sha256sum "$IMAGE.part" | awk '{print $1}')"
    if [[ "$expected" != "$actual" ]]; then
        rm -f "$IMAGE.part"
        die "image checksum mismatch (expected $expected, got $actual)"
    fi
    mv "$IMAGE.part" "$IMAGE"
}

make_keys() {
    [[ -f "$CLIENT_KEY" ]] || ssh-keygen -q -t ed25519 -N "" -C enchiridion-sandbox -f "$CLIENT_KEY"
    [[ -f "$HOST_KEY" ]] || ssh-keygen -q -t ed25519 -N "" -C enchiridion-sandbox-host -f "$HOST_KEY"
    echo "[127.0.0.1]:$SSH_PORT $(cut -d' ' -f1,2 "$HOST_KEY.pub")" > "$KNOWN_HOSTS"
}

# cloud-init NoCloud seed. QEMU serves the directory as a FAT volume labelled
# cidata, so no ISO tool is needed.
make_seed() {
    mkdir -p "$SEED"
    printf 'instance-id: enchiridion-sandbox\nlocal-hostname: enchiridion-sandbox\n' > "$SEED/meta-data"
    (
        umask 077
        cat > "$SEED/user-data" <<EOF
#cloud-config
users:
  - name: $GUEST_USER
    uid: 1000
    groups: [wheel, input, systemd-journal]
    shell: /bin/bash
    sudo: "ALL=(ALL) NOPASSWD:ALL"
    lock_passwd: false
    plain_text_passwd: $GUEST_PASSWORD
    ssh_authorized_keys:
      - $(cat "$CLIENT_KEY.pub")
ssh_pwauth: false
ssh_deletekeys: true
ssh_keys:
  ed25519_private: |
$(sed 's/^/    /' "$HOST_KEY")
  ed25519_public: $(cat "$HOST_KEY.pub")
EOF
    )
}

# ── QEMU ─────────────────────────────────────────────────────────────

# start_vm <disk> <width> <height> <display>
start_vm() {
    local disk="$1" width="$2" height="$3" display="$4"
    running && die "the VM is already running. Stop it with: sandbox.sh down"
    rm -f "$QMP_SOCK" "$PIDFILE"

    local args=(
        -name enchiridion-sandbox
        -enable-kvm -machine q35 -cpu host -smp "$CPUS" -m "$MEMORY"
        -drive "file=$disk,if=virtio,format=qcow2,discard=unmap"
        -drive "file.driver=vvfat,file.dir=$SEED,file.label=cidata,format=raw,if=virtio,readonly=on"
        -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:$SSH_PORT-:22"
        -device "virtio-net-pci,netdev=net0"
        -virtfs "local,path=$TREE,mount_tag=enchiridion,security_model=none,id=tree"
        -device "virtio-vga-gl,xres=$width,yres=$height"
        -device virtio-tablet-pci
        -display "$display"
        -qmp "unix:$QMP_SOCK,server=on,wait=off"
        -serial "file:$SERIAL_LOG"
        -pidfile "$PIDFILE"
        -daemonize
    )
    if [[ -d "$WALLPAPERS" ]]; then
        args+=(-virtfs "local,path=$WALLPAPERS,mount_tag=wallpapers,security_model=none,readonly=on,id=walls")
    fi

    qemu-system-x86_64 "${args[@]}"
}

stop_vm() {
    running || return 0
    local pid deadline=$((SECONDS + 60))
    pid="$(cat "$PIDFILE")"
    gssh sudo systemctl poweroff 2>/dev/null || qmp '{"execute":"system_powerdown"}' >/dev/null 2>&1 || true
    while kill -0 "$pid" 2>/dev/null; do
        if (( SECONDS >= deadline )); then
            info "the guest did not power off; stopping QEMU."
            kill "$pid"
            break
        fi
        sleep 1
    done
    rm -f "$PIDFILE" "$QMP_SOCK"
}

# ── Provisioning ─────────────────────────────────────────────────────

# Pacman repo sections from the host beyond the official ones (the tatara
# repo that carries wayle), so the guest installs the same packages.
host_extra_repos() {
    awk '
        /^\[/ { keep = ($0 !~ /^\[(options|core|extra|multilib|.*testing)\]$/) }
        keep && !/^[[:space:]]*#/ && NF
    ' /etc/pacman.conf
}

# /etc/hosts lines for the hosts those repo sections name.
host_repo_addresses() {
    host_extra_repos | sed -n 's|^Server *= *[a-z]*://\([^:/]*\).*|\1|p' | sort -u |
        while read -r name; do getent hosts "$name" || true; done
}

provision() {
    local repos hosts
    repos="$(host_extra_repos)"
    hosts="$(host_repo_addresses)"

    info "waiting for cloud-init to finish..."
    gssh cloud-init status --wait >/dev/null || true

    info "provisioning the guest (packages, AUR builds, setup.sh)..."
    gssh REPOS="$(printf %q "$repos")" HOSTS="$(printf %q "$hosts")" GUEST_TREE="$GUEST_TREE" bash -s <<'GUEST'
set -euo pipefail

# Mount the shared tree first: a kernel upgrade below removes the running
# kernel's modules, after which 9p could no longer be loaded until reboot.
packs="$HOME/.local/share/bijutsu/packs"
mkdir -p "$GUEST_TREE" "$packs"
opts="trans=virtio,version=9p2000.L,msize=1048576,nofail"
if ! grep -q '^enchiridion ' /etc/fstab; then
    printf '%s\n' \
        "enchiridion $GUEST_TREE 9p $opts 0 0" \
        "wallpapers $packs 9p ro,$opts 0 0" | sudo tee -a /etc/fstab >/dev/null
fi
sudo systemctl daemon-reload
sudo mount -a

if [[ -n "$HOSTS" ]] && ! grep -qF "$HOSTS" /etc/hosts; then
    printf '%s\n' "$HOSTS" | sudo tee -a /etc/hosts >/dev/null
fi
if [[ -n "$REPOS" ]] && ! grep -qF "$(head -1 <<<"$REPOS")" /etc/pacman.conf; then
    printf '\n%s\n' "$REPOS" | sudo tee -a /etc/pacman.conf >/dev/null
fi

sudo pacman -Syu --noconfirm
bash "$GUEST_TREE/setup.sh"
# Wayle is a private build that setup.sh does not install.
if pacman -Si wayle-agrahamlincoln &>/dev/null; then
    sudo pacman -S --noconfirm --needed wayle-agrahamlincoln
else
    echo "sandbox: wayle-agrahamlincoln is not in any configured repo; the bar will be missing." >&2
fi

# Environment of the running Hyprland session, for commands sent over SSH.
sudo tee /usr/local/bin/sandbox-env >/dev/null <<'EOF'
#!/usr/bin/env bash
export XDG_RUNTIME_DIR="/run/user/$(id -u)"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
for socket in "$XDG_RUNTIME_DIR"/wayland-*; do
    if [[ -S "$socket" ]]; then
        export WAYLAND_DISPLAY="${socket##*/}"
        break
    fi
done
signature="$(ls "$XDG_RUNTIME_DIR/hypr" 2>/dev/null | head -1)"
[[ -n "$signature" ]] && export HYPRLAND_INSTANCE_SIGNATURE="$signature"
exec "$@"
EOF
sudo chmod 755 /usr/local/bin/sandbox-env

# The session is started by logging in through ly, as on a real machine.
sudo systemctl enable ly@tty1.service
GUEST
}

# ── Commands ─────────────────────────────────────────────────────────

cmd_create() {
    require_qemu
    require_separate_tree
    running && die "the VM is running. Stop it first: sandbox.sh down"
    mkdir -p "$STATE" "$SHOTS"
    fetch_image
    make_keys
    make_seed

    rm -f "$BASE" "$DISK"
    qemu-img create -q -f qcow2 -b "$IMAGE" -F qcow2 "$BASE" "$DISK_SIZE"
    start_vm "$BASE" 1920 1080 egl-headless
    wait_for_ssh 300
    provision || die "provisioning failed. The VM is still running for inspection (sandbox.sh ssh).
Stop it with 'sandbox.sh down' and run 'sandbox.sh create' again after fixing the cause."
    stop_vm

    qemu-img create -q -f qcow2 -b "$BASE" -F qcow2 "$DISK"
    info "base VM ready. Start it with: sandbox.sh up"
}

# Log in at the ly greeter by typing the password. Until ly has saved a
# previous login its focus starts on the login field, one row above.
login() {
    local attempt deadline
    for attempt in 1 2 3; do
        sleep 3
        if gssh systemctl is-active --quiet greetd.service; then
            # ReGreet (system/greeter): the password field has focus once the
            # greeter's compositor is up.
            sleep 5
        else
            gssh sudo test -e /etc/ly/save.txt || send_keys down
        fi
        cmd_type "$GUEST_PASSWORD"
        send_keys ret
        deadline=$((SECONDS + 20))
        while (( SECONDS < deadline )); do
            grun hyprctl version >/dev/null 2>&1 && return 0
            sleep 2
        done
        info "login attempt $attempt did not start Hyprland; retrying."
    done
    die "could not log in at the greeter. Look at the greeter with: sandbox.sh console"
}

cmd_login() {
    require_running
    login
    # Hyprland's first-run dialogs (update news, donation request) would sit
    # on top of every screenshot.
    sleep 3
    gssh 'pkill -x hyprland-update; pkill -x hyprland-donate; true'
}

cmd_up() {
    local profile=desktop kb=qwerty display=egl-headless do_login=1
    while (( $# )); do
        case "$1" in
            --profile) profile="${2:-}"; shift 2 ;;
            --kb) kb="${2:-}"; shift 2 ;;
            --gui) display="gtk,gl=on"; shift ;;
            --no-login) do_login=0; shift ;;
            *) die "unknown option for up: $1" ;;
        esac
    done

    local width height scale
    case "$profile" in
        desktop) width=3440 height=1440 scale=1 ;;
        laptop) width=2256 height=1504 scale=1.3333 ;;
        *) die "unknown profile '$profile' (desktop or laptop)" ;;
    esac
    [[ "$kb" == qwerty || "$kb" == dvorak ]] || die "unknown keyboard layout '$kb' (qwerty or dvorak)"

    require_qemu
    require_separate_tree
    [[ -f "$BASE" ]] || die "no base VM. Build it with: sandbox.sh create"
    [[ -f "$DISK" ]] || qemu-img create -q -f qcow2 -b "$BASE" -F qcow2 "$DISK"

    echo "$profile" > "$HYPR_DIR/host-type"
    echo "$kb" > "$HYPR_DIR/kb-layout"
    echo "$scale" > "$HYPR_DIR/monitor-scale"

    echo "$width $height" > "$STATE/resolution"
    start_vm "$DISK" "$width" "$height" "$display"
    wait_for_ssh 180
    gssh 'until systemctl is-active --quiet ly@tty1.service || systemctl is-active --quiet greetd.service; do sleep 1; done'
    if (( do_login )); then
        cmd_login
    fi
    info "up: $profile profile, ${width}x${height} at scale $scale, $kb keyboard."
}

cmd_reset() {
    running && die "the VM is running. Stop it first: sandbox.sh down"
    [[ -f "$BASE" ]] || die "no base VM. Build it with: sandbox.sh create"
    rm -f "$DISK"
    qemu-img create -q -f qcow2 -b "$BASE" -F qcow2 "$DISK"
    info "disk reset to the provisioned base."
}

cmd_destroy() {
    stop_vm
    rm -rf "$STATE"
    info "removed $STATE"
}

cmd_status() {
    if running; then
        echo "running (pid $(cat "$PIDFILE"), ssh port $SSH_PORT, tree $TREE)"
    else
        echo "stopped"
    fi
}

shot_path() {
    mkdir -p "$SHOTS"
    echo "${1:-$SHOTS/$(date +%Y%m%d-%H%M%S)-$2.png}"
}

cmd_shot() {
    require_running
    local out
    out="$(shot_path "${1:-}" shot)"
    grun grim - > "$out"
    echo "$out"
}

# The guest's text console (greeter, boot messages), read from its
# framebuffer. QEMU's own screendump has no surface to read with a GL display.
cmd_console() {
    require_running
    local out
    out="$(shot_path "${1:-}" console)"
    gssh sudo python3 - > "$out" <<'PYTHON'
import sys
from PIL import Image

fb = "/sys/class/graphics/fb0/"
width, height = map(int, open(fb + "virtual_size").read().split(","))
stride = int(open(fb + "stride").read())
data = open("/dev/fb0", "rb").read(stride * height)
image = Image.frombuffer("RGBA", (width, height), data, "raw", "BGRA", stride, 1)
image.convert("RGB").save(sys.stdout.buffer, "PNG")
PYTHON
    echo "$out"
}

# The graphical greeter runs in its own Wayland session as the greeter user,
# which neither `shot` (the user's session) nor `console` (stale under GL) sees.
cmd_greeter() {
    require_running
    local out
    out="$(shot_path "${1:-}" greeter)"
    # shellcheck disable=SC2016  # expanded in the guest
    gssh 'uid=$(id -u greeter) && display=$(sudo ls /run/user/$uid | grep -E "^wayland-[0-9]+$" | head -1) \
        && sudo -u greeter env XDG_RUNTIME_DIR=/run/user/$uid WAYLAND_DISPLAY=$display grim -' > "$out" \
        || die "no graphical greeter is running"
    echo "$out"
}

cmd_key() {
    require_running
    [[ $# -eq 1 ]] || die "usage: sandbox.sh key <combo>, e.g. ret or ctrl-alt-f2"
    local codes
    IFS=- read -ra codes <<< "$1"
    send_keys "${codes[@]}"
}

# The tablet device takes absolute positions on a 0..32767 scale per axis.
cmd_click() {
    require_running
    [[ $# -eq 2 ]] || die "usage: sandbox.sh click <x> <y> (pixels in a shot screenshot)"
    local width height x y
    read -r width height < "$STATE/resolution"
    x=$(( $1 * 32767 / (width - 1) ))
    y=$(( $2 * 32767 / (height - 1) ))
    local move="{\"type\":\"abs\",\"data\":{\"axis\":\"x\",\"value\":$x}},{\"type\":\"abs\",\"data\":{\"axis\":\"y\",\"value\":$y}}"
    local button
    qmp "{\"execute\":\"input-send-event\",\"arguments\":{\"events\":[$move]}}" >/dev/null
    for button in true false; do
        qmp "{\"execute\":\"input-send-event\",\"arguments\":{\"events\":[{\"type\":\"btn\",\"data\":{\"button\":\"left\",\"down\":$button}}]}}" >/dev/null
        sleep 0.05
    done
}

cmd_type() {
    require_running
    local text="$*" i char
    for (( i = 0; i < ${#text}; i++ )); do
        char="${text:i:1}"
        case "$char" in
            [a-z0-9]) send_keys "$char" ;;
            " ") send_keys spc ;;
            *) die "type handles lowercase letters, digits and spaces; use key for '$char'" ;;
        esac
    done
}

main() {
    local command="${1:-}"
    shift || true
    case "$command" in
        create) cmd_create ;;
        up) cmd_up "$@" ;;
        login) cmd_login ;;
        down) stop_vm ;;
        reset) cmd_reset ;;
        destroy) cmd_destroy ;;
        status) cmd_status ;;
        ssh) require_running; gssh "$@" ;;
        exec) require_running; grun hyprctl eval "hl.exec_cmd([==[$*]==])" ;;
        run) require_running; grun "$@" ;;
        hypr) require_running; grun hyprctl "$@" ;;
        shot) cmd_shot "$@" ;;
        console) cmd_console "$@" ;;
        greeter) cmd_greeter "$@" ;;
        key) cmd_key "$@" ;;
        click) cmd_click "$@" ;;
        type) cmd_type "$@" ;;
        vt) require_running; gssh sudo chvt "${1:?usage: sandbox.sh vt <n>}" ;;
        setup) require_running; gssh bash "$GUEST_TREE/setup.sh" ;;
        log) cat "$SERIAL_LOG" ;;
        *) sed -n '2,/^$/p; /^# Usage/,/^$/p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
    esac
}

main "$@"
