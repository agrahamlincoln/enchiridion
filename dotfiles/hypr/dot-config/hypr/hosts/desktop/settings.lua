-- Desktop-specific Hyprland settings.
-- Optimized for desktop systems with larger screens and more power.

local host = require("hostenv")

-- Auto scaling for desktop monitors; monitor_scale is "auto" unless
-- hypr-scale.sh has persisted a computed scale.
hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = host.monitor_scale,
})

-- Desktop animations are inherited from hyprland.lua -- the defaults work well
-- here, so there is nothing to override.

hl.config({
    -- Desktop input settings (no touchpad configuration).
    input = {
        kb_layout  = "us",
        kb_variant = host.kb_variant,
        kb_model   = "",
        kb_options = "",
        kb_rules   = "",

        follow_mouse = 1,
        sensitivity  = 0,
    },

    general = {
        resize_on_border = false,
        allow_tearing    = false,
        layout           = "dwindle",
    },
})
