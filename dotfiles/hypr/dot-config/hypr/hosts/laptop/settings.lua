-- Laptop-specific Hyprland settings.
-- Optimized for portable devices with touchpad and smaller screens.

local host = require("hostenv")

-- monitor_scale is "auto" unless hypr-scale.sh has persisted a DPI-derived
-- scale for this display.
hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = host.monitor_scale,
})

hl.config({
    -- Laptop-specific input settings.
    input = {
        kb_layout  = "us",
        kb_variant = host.kb_variant,
        kb_model   = "",
        kb_options = "",
        kb_rules   = "",

        follow_mouse = 1,
        sensitivity  = 0,

        touchpad = {
            natural_scroll       = true,
            clickfinger_behavior = true,
            tap_to_click         = true,
            disable_while_typing = true,
            scroll_factor        = 1,
        },
    },

    general = {
        resize_on_border = false,
        allow_tearing    = false,
        layout           = "dwindle",
    },
})

-- Kitty scrolls too slowly on the touchpad at its default rate.
hl.window_rule({
    name  = "kitty-touchpad-scroll",
    match = { class = "^(kitty)$" },

    scroll_touchpad = 8,
})

-- Workspace swipe gesture for the laptop touchpad.
hl.gesture({
    fingers   = 3,
    direction = "horizontal",
    action    = "workspace",
})
