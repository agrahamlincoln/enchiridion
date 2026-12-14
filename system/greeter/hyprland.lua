-- Compositor for the login screen only: it shows ReGreet and exits when
-- ReGreet does. install.sh copies this to /etc/greetd/hyprland.lua and fills in
-- the keyboard variant from the installing user's Hyprland settings, so the
-- password is typed on the same layout as in the session.

hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = "auto",
})

hl.config({
    input = {
        kb_layout  = "us",
        kb_variant = "@KB_VARIANT@",

        touchpad = {
            natural_scroll = true,
            tap_to_click   = true,
        },
    },

    general = {
        gaps_in     = 0,
        gaps_out    = 0,
        border_size = 0,
    },

    decoration = {
        rounding = 0,
        shadow = { enabled = false },
        blur   = { enabled = false },
    },

    animations = {
        enabled = false,
    },

    misc = {
        disable_hyprland_logo    = true,
        disable_splash_rendering = true,
        force_default_wallpaper  = 0,
    },

    ecosystem = {
        no_update_news  = true,
        no_donation_nag = true,
    },
})

hl.env("XCURSOR_SIZE", "32")
hl.env("HYPRCURSOR_SIZE", "32")

hl.on("hyprland.start", function()
    hl.exec_cmd([[hyprctl setcursor "Phinger Cursors (light)" 32]])
    -- The stylesheet lives outside /etc so wallpaper-accent.py can keep it and
    -- the wallpaper in step with the last session.
    hl.exec_cmd("regreet --style /var/lib/enchiridion-greeter/regreet.css; hyprctl dispatch 'hl.dsp.exit()'")
end)
