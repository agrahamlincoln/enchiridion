# wlogout Configuration

Linux-only power menu (lock, logout, suspend/hibernate, reboot, shutdown).

## Sleep Button Behavior

The sleep button runs `systemctl suspend-then-hibernate` — sleeps now, hands off to hibernate after `HibernateDelaySec` (set in `/etc/systemd/sleep.conf.d/` by `setup.sh`).

## Key Files

- `dot-config/wlogout/layout` - Button definitions
- `dot-config/wlogout/style.css` - Styling, rendered from `theme/templates/` (edit the template; see Design Tokens in root `CLAUDE.md`)
- `dot-config/wlogout/icons/` - Custom SVG icons themed to match the shared palette

## Custom Icons

The `icons/` directory contains hand-crafted SVG icons (lock, logout, suspend, reboot, shutdown) using `currentColor` for theming. The CSS `background-image` references these with a fallback to system icons at `/usr/share/wlogout/icons/`.

## Colors

Uses the shared palette: Arch Blue (`#1793d1`) for hover/active states, `#333333` for button backgrounds. See root `CLAUDE.md` for the full palette.
