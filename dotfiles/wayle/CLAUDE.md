# Wayle Configuration

Linux-only desktop shell replacing both Waybar (statusbar) and mako (notification daemon).

## Host-Type Config Generation

`config.base.toml` is rendered by `theme/render.py` from `theme/templates/dotfiles/wayle/dot-config/wayle/config.base.toml`, which is the source of truth: edit the template, then run the renderer. `config.toml` is generated from `config.base.toml` by `generate-config.sh` (run by `wayle.sh` at launch and by `wallpaper-accent.py` on an accent change) and is neither stowed nor committed.

`generate-config.sh` reads `~/.config/hypr/host-type` (same file as Hyprland) and generates `config.toml` from `config.base.toml` with host-specific overrides:

| Setting | Laptop (base) | Desktop override |
|---|---|---|
| `bar.scale` | `0.8` | `1.0` |
| Battery module | enabled | removed |
| Brightness module | enabled | removed |

The base config represents laptop defaults. Desktop overrides are applied via `sed` in `generate-config.sh`. Edit the `config.base.toml` template for shared changes, edit the sed commands in `generate-config.sh` to change what differs per host type.

**Important:** `config.toml` is regenerated on every launch. Never edit it directly — changes will be lost.

Running any wayle binary also writes generated files into this directory (`schema.json`, `themes/schema.json`, `tombi.toml`, a `styles/index.scss` stub), so they show up as changes in this repo. They are not breakage. Add new generated files to `.gitignore` rather than commit them. `styles/` and `themes/*.toml` hold user content.

## Icons

Wayle uses GTK symbolic SVG icons, not Nerd Font glyphs. Icons are installed to `~/.local/share/wayle/icons/` on first launch via `wayle icons setup` (bundled icons from package) and `wayle icons install` (CDN icons from lucide, tabler, simple-icons).

The package (`wayle-agrahamlincoln`) installs bundled icons to `/usr/share/wayle/icons/`, which the runtime discovers automatically.

## Color Thresholds

Modules with numeric metrics support dynamic color thresholds via `[[modules.<name>.thresholds]]` TOML arrays. Each entry has `above` and/or `below` conditions with color overrides. Follow the attention hierarchy: normal states invisible, amber (`#d97706`) for warning, red (`#f43f5e`) for critical.

## Styles

`styles/index.scss` is rendered from its template too. Wayle gets only five palette colours and mixes the rest (hover, overlay, borders, `fg-subtle`) toward the text colour, which lands off the surface ramp and puts `fg-subtle` below AA. The stylesheet's `:root` block sets those variables from the tokens, along with the font weights and durations. Wayle appends this file after its own theme CSS, so a `:root` variable here wins. Map a Wayle variable here, not one module at a time.

## Logging

All output is routed to the systemd journal:

```bash
journalctl -t wayle -f
```

## Validation

- TOML: `wayle config get bar.scale` (parses the config and reports errors)
- Icons: `wayle icons list` to verify installed icons
