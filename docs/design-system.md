# Design System

Canonical reference for colors, semantic roles, and visual tokens shared across every config. The always-on invariants (Arch Blue is the only accent, normal states invisible, amber-not-yellow for warnings) live in `CLAUDE.md` under UX Cohesion; this file holds the full tables you need when doing color or visual work.

## Color Palette

All configs share a unified palette derived from Tailwind CSS colors. The canonical source is `theme/tokens.toml`, which `theme/render.py` renders into each config (see Design Tokens in `CLAUDE.md`). Use a token in a template; do not introduce one-off hex values. The tables below describe the roles; the token file holds the values.

| Role     | Normal  | Bright  |
|----------|---------|---------|
| Black    | #292524 | #525252 |
| Red      | #f43f5e | #fb7185 |
| Green    | #22c55e | #4ade80 |
| Yellow   | #fcd34d | #fde68a |
| Blue     | #3b82f6 | #60a5fa |
| Magenta  | #e879f9 | #f0abfc |
| Cyan     | #06b6d4 | #22d3ee |
| White    | #d4d4d8 | #e7e5e4 |

The terminal palette above is the `[ansi]` table. The `[color]` table holds the UI roles:

| Token | Value | Use |
|---|---|---|
| `color.bg` | `#0a0a0a` | Window and panel background |
| `color.surface_low` | `#292524` | Input fields and secondary boxes (Zen) |
| `color.elevated` | `#2a2a2a` | Raised panels (Wayle) |
| `color.surface` | `#333333` | Containers, inactive borders |
| `color.surface_alt` | `#444444` | Hover, selection |
| `color.border` | `#525252` | Quiet borders |
| `color.fg` | `#d6d3d1` | Text |
| `color.fg_muted` | `#a8a29e` | Secondary text |
| `color.fg_strong` | `#ffffff` | Lock screen text, power menu labels |
| `color.accent` | `#1793d1` | Active, selected, focus. Replaced at runtime by the wallpaper accent (below) |
| `color.on_accent` | `#0a0a0a` | Text on an accent background |
| `color.critical` / `warning` / `success` / `info` | `#f43f5e` / `#d97706` / `#22c55e` / `#3b82f6` | State colors |
| `color.lock_indicator` | `#fcd34d` | Caps lock and num lock on the lock screen |

## Wallpaper Accent

wpaperd runs `~/.config/hypr/wallpaper-accent.py <display> <image>` on every wallpaper change. The script derives one accent from the image, writes `color.accent`, `accent_hover` and `accent_active` to `~/.local/state/enchiridion/tokens.toml`, runs `theme/render.py`, and pushes the result to Hyprland, kitty and Wayle. `wallpaper-accent.py --reset` returns to the base accent.

- **Hue** is the image's most prevalent colour family: a chroma-weighted histogram of OKLCH hue in 10° bins, ignoring near-grey pixels. The pixels within 20° of the winning bin give the exact hue and the chroma.
- **Lightness** starts at Arch Blue's and is raised until the accent has 4.5:1 contrast on `color.bg`, so every accent is readable as text and `color.on_accent` is readable on it.
- **An image with under 5% colourful pixels gets a neutral grey accent**, not a default hue.
- No hue is reserved. A red or amber wallpaper gives a red or amber accent; state colours stay distinguishable by context, not by hue.
- Results are cached per image in `~/.local/state/enchiridion/wallpaper-accents.json`. Analysis costs about 50 ms per new image.

## Semantic Color Roles

| Color | Role |
|---|---|
| Accent (base Arch Blue `#1793d1`) | Active/selected states, interactive borders, focus rings |
| Red `#f43f5e` | Errors, critical alerts, muted/disconnected |
| Green `#22c55e` | Transient success confirmations (auth passed, connected). Never for "normal/good" steady states — normal should be invisible (default text color) |
| Amber `#d97706` | Warnings in persistent UI (battery mid, high resource use). Lower luminance than yellow to avoid outshining red alerts |
| Yellow `#fcd34d` | High-visibility lock indicators (caps lock, num lock on lock screen) |
| Surface `#333333` | Container backgrounds, inactive borders, default notification borders |
| Alt Surface `#444444` | Hover states, secondary surfaces |

## Attention Hierarchy Principles

Saturated color on dark backgrounds triggers involuntary pre-attentive orienting (pop-out effect). Use it sparingly:

- **Normal/good states should be invisible.** Don't color the battery green when it's fine. Use the default text color. Color only appears when attention is needed.
- **Warning (amber) must not outshine critical (red).** Yellow #fcd34d has 3x the perceived luminance of red #f43f5e (Helmholtz-Kohlrausch effect). Use the lower-luminance amber #d97706 for warnings so red remains the most urgent signal.
- **Notification borders reflect urgency.** Low → #525252 (invisible), Normal → #525252 (quiet), Critical → #f43f5e (demands attention). Don't use the accent color for routine notifications.

## Visual Design Tokens

Defined in `theme/tokens.toml` and used through templates.

| Token | Value | Use |
|---|---|---|
| `radius.sm` / `md` / `lg` / `xl` | `6` / `8` / `10` / `16` | List rows / inputs / windows, menus and buttons / lock screen |
| `border.width` / `border.emphasis` | `2` / `3` | Borders / lock screen password field |
| `opacity.overlay` / `bar` | `0.8` / `0.85` | Power menu and lock hint / Wayle bar |
| `motion.duration`, `motion.easing` | `0.3s`, `ease` | CSS transitions |
| `font.ui` / `mono` / `icons` | `Inter` / `Fira Code` / `FiraCode Nerd Font` | UI text / terminal / icon fallback |
| `host.desktop`, `host.laptop` | see file | Window gaps, rounding, shadow, blur and glow per host type |

Not token-driven yet (set by hand):

| Value | Setting |
|---|---|
| Font (GTK apps) | `Inter 11` |
| Cursor size | `32` |
| Icon theme | `Papirus-Dark` |

## System Behavior

- **Dark mode** reaches every app three ways: the `GTK_THEME=Adwaita:dark` env var, the `prefer-dark` gsettings key, and the GTK3/GTK4 `settings.ini`.
- **Boot is quiet** (`quiet loglevel=3 systemd.show_status=auto`). Errors and LUKS prompts still show; normal startup prints nothing.
- **TPM2 auto-unlocks** the LUKS root when the machine has a TPM, so the user types a password once, at login. The passphrase stays as a fallback.
