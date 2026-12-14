# CLAUDE.md

## Project Overview

The Enchiridion is a personal dotfiles repository for managing system configurations across multiple machines (laptops and desktops). It uses `stow` for symlink management and a single `setup.sh` script for automation.

## Common Commands

```bash
# Full environment setup (installs packages, dotfiles, and configures bash)
./setup.sh

# Manually stow a single dotfiles package
cd dotfiles && stow -t ~ --dotfiles --ignore='CLAUDE\.md' --ignore='README\.md' -S <app>
```

## Key Conventions

### Stow

Files in `dotfiles/<app>/dot-config/<app>/` become `~/.config/<app>/` when stowed. The `--dotfiles` flag converts `dot-` prefixes to `.` prefixes. `CLAUDE.md` and `README.md` are excluded from stowing.

**Stow creates symlinks, not copies.** Editing a source file in this repo directly modifies the live config — no re-stow needed. Only re-stow when files are added/removed from a package or its directory structure changes (symlinks must be created/deleted). Never re-stow just because you edited an existing file's contents.

### Adding a New Dotfiles Package

1. Create `dotfiles/<app>/dot-config/<app>/` with the config files
2. Add the system package to the appropriate file in `packages/` (one package per line, `#` comments)
3. Add `<app>` to the OS dotfiles list in `setup.sh`
4. Stow it with the command under Common Commands above.

### Host-Specific Configuration (Linux / Hyprland)

Two independent config axes, read at config load by `hostenv.lua` and pulled in
with `require`:
- **Host type** (`~/.config/hypr/host-type`): `desktop` or `laptop` — gaps, touchpad, visual effects
- **Keyboard layout** (`~/.config/hypr/kb-layout`): `dvorak` or `qwerty` — keybinds and `kb_variant`

Edit the source files in `hosts/<type>/` and `hosts/<layout>/`. Hyprland reads Lua only (`hyprland.lua`); it has no `.conf` format.

### Multi-Machine Portability

Configs work on every machine without hostname checks:

- Adapt to effective display width (`resolution / scale`), not monitor names: **compact** (< 2000px) is icon-only with tooltips, **full** (>= 2000px) adds text labels.
- Host type (`desktop`/`laptop`) controls gaps, blur and shadows, not machine identity.
- Pixel values (wlogout margins, hyprlock sizing) must work from 1080p to 4K.
- `setup.sh` auto-detects hardware (fingerprint, bluetooth, TPM, SOF audio) and configures only what is present.

Tool-specific details live in subdirectory `CLAUDE.md` files (e.g., `dotfiles/hypr/CLAUDE.md`, `dotfiles/wayle/CLAUDE.md`).

## UX Cohesion

Every change to the Enchiridion is a change to a complete desktop environment. A single config edit can break visual or behavioral consistency across the system.

### Cross-Cutting Change Checklist

Most changes touch multiple files. Before considering a change complete, check each affected layer:

| Change type | Files to check |
|---|---|
| **Color, font, border-radius or border width** | `theme/tokens.toml`, then `theme/render.py` (see Design Tokens). The bash prompt uses the terminal palette. Not token-driven yet: the macOS configs (sketchybar, borders), the ly greeter |
| **Spacing or padding** | `[space]` tokens in the templates; window gaps are `[host.*]` tokens. Values stay on the 4px grid (see Style in `docs/design-system.md`) |
| **Wlogout invocation** | hyprland.lua (keybind + XF86PowerOff), wayle config.base.toml (power module) |
| **Suspend/hibernate** | hypridle.conf, wlogout layout, setup.sh (swap/hibernate + lid sections), logind + sleep.conf.d drop-ins |
| **Screenshot workflow** | hyprland.lua keybinds (3 binds: Print, Super+Print, Super+Shift+Print) |
| **New dotfiles package** | See "Adding a New Dotfiles Package" above |
| **System config change** | `setup.sh` (for new installs), use drop-in files under `/etc/systemd/*.conf.d/` rather than editing main configs |

### Design Tokens

`theme/tokens.toml` is the single source of colors, fonts, spacing, radii, border widths, opacity, motion and per-host gaps. `theme/render.py` renders it into each tool's config:

- Files under `theme/templates/` mirror the repo tree and render to the same path. The rendered files are gitignored machine state and carry a "Generated from" header: **edit the template, never the rendered file.**
- Hyprland reads `tokens.lua` (see `appearance.lua`) and `lock.py` reads `tokens.json`; both are generated in full.
- After changing a token or template, run `theme/render.py`. `setup.sh` runs it before stowing, so a fresh checkout has no rendered configs until one of the two runs.
- `~/.local/state/enchiridion/tokens.toml` overrides tokens on one machine. `wallpaper-accent.py` (wpaperd's `exec` hook) writes the accent there from the current wallpaper and re-renders; see `docs/design-system.md`.
- A config that needs a shared value gets a template; do not hard-code a hex color, radius or font in a new file.

### Design System

Semantic roles, attention-hierarchy rationale, and the token reference live in `docs/design-system.md`. Read that doc before any color or visual change. The always-on invariants:

- **`color.accent` is the only interactive accent.** It is derived from the wallpaper at runtime; Arch Blue `#1793d1` is the base it starts from. Use token values only — never one-off hex or a literal accent.
- **Text on the accent is `color.on_accent` (dark).** White on the accent fails WCAG AA.
- **Normal/good states are invisible** (default text color); color appears only when attention is needed.
- **Warnings use amber `#d97706`, not yellow** — yellow outshines red (critical), breaking the urgency hierarchy.

### Behavioral UX Principles

- **Power button** opens a power menu (wlogout), never instant shutdown. A logind drop-in hands it to a Hyprland keybind.
- **Notifications** go through Wayle's built-in notification daemon. Any action that benefits from user feedback (screenshots, errors) sends `notify-send`.
- **Fingerprint auth** works reliably only through hyprlock's native D-Bus (parallel with password) and sudo PAM (with timeout fallback). Never add `pam_fprintd` to `system-auth` or display manager PAM: it blocks.
- Dark mode, quiet boot and TPM2 unlock: `docs/design-system.md`.

## Development Patterns

- `setup.sh` is idempotent: keep every change safe to run twice (`grep -q` before appending). It branches Linux/Darwin on `uname`.
- PAM changes go in per-service files (`/etc/pam.d/sudo`), not in global `system-auth`.

## Validation

- Sandbox VM: try a change in a throwaway Arch guest and screenshot it on both display profiles before it reaches a real machine. Use the `sandbox` skill (`sandbox/sandbox.sh`).
- Hyprland: `hyprctl reload` to test config changes live
- GTK theme: open `thunar` (GTK3) and `pavucontrol` (GTK4) to verify the palette, accent and icon theme
- Notifications: `notify-send "Test" "message"` to verify Wayle's notification daemon is running
- Screenshots: test all three Print key combos after any keybind changes
