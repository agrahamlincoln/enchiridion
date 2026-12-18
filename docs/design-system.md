# Design System

Canonical reference for colors, semantic roles, and visual tokens shared across every config. The always-on invariants (Arch Blue is the only accent, normal states invisible, amber-not-yellow for warnings) live in `CLAUDE.md` under UX Cohesion; this file holds the full tables you need when doing color or visual work.

## Color Palette

All configs share one palette: Tailwind-derived state and terminal colours on a neutral grey ramp. The canonical source is `theme/tokens.toml`, which `theme/render.py` renders into each config (see Design Tokens in `CLAUDE.md`). Use a token in a template; do not introduce one-off hex values. The tables below describe the roles; the token file holds the values.

| Role     | Normal  | Bright  |
|----------|---------|---------|
| Black    | #1f1f1f | #7a7a7a |
| Red      | #f43f5e | #fb7185 |
| Green    | #22c55e | #4ade80 |
| Yellow   | #fcd34d | #fde68a |
| Blue     | #3b82f6 | #60a5fa |
| Magenta  | #e879f9 | #f0abfc |
| Cyan     | #06b6d4 | #22d3ee |
| White    | #d4d4d4 | #f5f5f5 |

The terminal palette above is the `[ansi]` table. Its neutrals come from the surface ramp, and bright black is `#7a7a7a` so comments and autosuggestions reach 4.5:1 on the background.

The `[color]` table holds the UI roles:

| Token | Value | Use |
|---|---|---|
| `color.bg` | `#0a0a0a` | Windows, the bar, the terminal |
| `color.surface_1` | `#141414` | Panels and menus that float over windows (launcher, dropdowns) |
| `color.surface_2` | `#1f1f1f` | Inputs, cards, buttons at rest |
| `color.surface_3` | `#2a2a2a` | Hover |
| `color.surface_4` | `#363636` | Pressed, neutral selection (terminal selection) |
| `color.stroke` | `#2e2e2e` | 1px hairline around a surface; inactive window border |
| `color.stroke_strong` | `#525252` | Edge of a control that must be visible |
| `color.fg` | `#d4d4d4` | Text |
| `color.fg_muted` | `#a3a3a3` | Secondary text |
| `color.fg_strong` | `#ffffff` | Lock screen text, power menu labels |
| `color.accent` | `#1793d1` | Active, selected, focus. Replaced at runtime by the wallpaper accent (below) |
| `color.on_accent` | `#0a0a0a` | Text on an accent background |
| `color.critical` / `warning` / `success` / `info` | `#f43f5e` / `#d97706` / `#22c55e` / `#3b82f6` | State colors |
| `color.lock_indicator` | `#fcd34d` | Caps lock and num lock on the lock screen |

## Style: Quiet Layered Dark

The desktop is neutral, dark and flat. One accent, taken from the wallpaper, is the only colour that is not a state.

- **Depth is a step up the surface ramp.** A thing that sits on top of another is one step lighter and has a 1px `color.stroke` hairline. No drop shadows or gradients inside a surface; only windows cast a shadow.
- **Neutrals are true grey.** No warm or cool tint, so any wallpaper accent sits on them.
- **The accent marks one thing per surface**: the focused window's border, the selected row, the active workspace. Hover is `surface_3`, not the accent.
- **Accent fills carry `color.on_accent` text.** Where text or an icon must stay white (power menu), use an accent border on a neutral surface in place of a fill.
- **Text meets WCAG AA**: 4.5:1 for body text, 3:1 for large text and control edges. `fg` and `fg_muted` pass on every surface step.
- **Spacing is on a 4px grid** (`space.xs` 4, `sm` 8, `md` 12, `lg` 16, `xl` 24). No other padding or margin values.
- **Radius comes from one scale** (`radius.sm` 4, `md` 8, `lg` 12, `xl` 16). A nested corner is its parent's radius minus the padding between them: a 4px row in a 12px panel with 8px padding.
- **Two font weights**: regular, and semibold for the one element that leads (the clock, a button label). No bold, medium or light.
- **Motion is short.** `motion.fast` (0.12s) for hover and press, `motion.duration` (0.2s) for things that appear or move, both on `motion.easing`. Animate colour and opacity, not layout.

## Wallpaper Accent

wpaperd runs `~/.config/hypr/wallpaper-accent.py <display> <image>` on every wallpaper change. The script derives one accent from the image, writes `color.accent`, `accent_hover` and `accent_active` to `~/.local/state/enchiridion/tokens.toml`, runs `theme/render.py`, and pushes the result to Hyprland, kitty, Wayle and running GTK3 apps. `wallpaper-accent.py --reset` returns to the base accent.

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
| Surface ramp | See Style: steps mean depth, never state |

## Attention Hierarchy Principles

Saturated color on dark backgrounds triggers involuntary pre-attentive orienting (pop-out effect). Use it sparingly:

- **Normal/good states should be invisible.** Don't color the battery green when it's fine. Use the default text color. Color only appears when attention is needed.
- **Warning (amber) must not outshine critical (red).** Yellow #fcd34d has 3x the perceived luminance of red #f43f5e (Helmholtz-Kohlrausch effect). Use the lower-luminance amber #d97706 for warnings so red remains the most urgent signal.
- **Counts are not alerts.** An unread-notification or update count stays in the default text colour; amber and red belong to thresholds such as CPU, RAM, battery and temperature.
- **Notification borders reflect urgency.** Low and Normal → `color.stroke_strong` (quiet), Critical → #f43f5e (demands attention). Don't use the accent color for routine notifications; `styles/index.scss` overrides Wayle's accent bar and icon on them.

## Visual Design Tokens

Defined in `theme/tokens.toml` and used through templates.

| Token | Value | Use |
|---|---|---|
| `radius.sm` / `md` / `lg` / `xl` | `4` / `8` / `12` / `16` | Rows and inputs inside a panel / small menus, laptop windows / panels, desktop windows / lock screen field |
| `space.xs` / `sm` / `md` / `lg` / `xl` | `4` / `8` / `12` / `16` / `24` | Padding, margins and gaps |
| `border.hairline` / `width` / `emphasis` | `1` / `2` / `3` | Surface edges / focused window and focused control / lock screen password field |
| `opacity.overlay` / `bar` | `0.8` / `0.92` | Power menu and lock hint / Wayle bar (keeps bar text at 4.5:1 over a white wallpaper) |
| `motion.fast` / `duration`, `motion.easing` | `0.12s` / `0.2s`, `cubic-bezier(0.2, 0, 0, 1)` | CSS transitions |
| `motion.hypr_move` / `hypr_fade` | `3.0` / `1.5` | Hyprland animations, in tenths of a second: things that travel or appear / things that leave or cross-fade |
| `font.ui` / `mono` / `icons` | `Inter` / `Fira Code` / `FiraCode Nerd Font` | UI text / terminal / icon fallback |
| `font.weight_regular` / `weight_strong` | `400` / `600` | The two weights (`style_regular` / `style_strong` name them for fontconfig) |
| `host.desktop`, `host.laptop` | see file | Window gaps, rounding, shadow, blur and glow per host type |

Not token-driven yet (set by hand):

| Value | Setting |
|---|---|
| Cursor size | `32` |
| Icon theme | `Papirus-Dark` |

## System Behavior

- **Dark mode** reaches GTK apps through the `prefer-dark` gsettings key and the GTK3/GTK4 `settings.ini`. `GTK_THEME` stays unset: it overrides both and breaks libadwaita apps.
- **GTK apps use the tokens.** The theme is `adw-gtk3-dark`, and the generated `gtk-3.0/gtk.css` and `gtk-4.0/gtk.css` set libadwaita's named colours from the surface ramp and the accent. A running GTK3 app follows a wallpaper accent change at once; a GTK4 app picks it up when it next starts. Qt6 apps get the same palette through `qt6ct` (`QT_QPA_PLATFORMTHEME=qt6ct`, Fusion style, a generated colour scheme) and read it when they start.
- **The ly login screen** takes its text, border and error colours from the tokens; `setup.sh` writes them into `/etc/ly/config.ini`.
- **A graphical login screen is opt-in.** `sudo bash system/greeter/install.sh` replaces ly with greetd + ReGreet (`--revert` goes back); both take effect at the next boot. It mirrors the lock screen: wallpaper, large clock, one panel. Its stylesheet is rendered from the tokens, and `wallpaper-accent.py` copies the current wallpaper and stylesheet to `/var/lib/enchiridion-greeter`, so the greeter shows the last session's wallpaper and accent. The greeter runs ReGreet in its own minimal Hyprland (`/etc/greetd/hyprland.lua`) with the session's keyboard variant.
- **Boot is quiet** (`quiet loglevel=3 systemd.show_status=auto`). Errors and LUKS prompts still show; normal startup prints nothing.
- **TPM2 auto-unlocks** the LUKS root when the machine has a TPM, so the user types a password once, at login. The passphrase stays as a fallback.
