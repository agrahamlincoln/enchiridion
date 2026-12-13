-- Window borders, gaps, rounding and effects, from the design tokens.
-- tokens.lua is generated from theme/tokens.toml; change the values there.

local host = require("hostenv")
local tokens = require("tokens")

local color = tokens.color
local density = tokens.host[host.host_type]

--- Hyprland colour string for a "#rrggbb" token, with optional alpha (0..1).
local function rgba(hex, alpha)
    if alpha == nil then
        return "rgb(" .. hex:sub(2) .. ")"
    end

    return string.format("rgba(%s%02x)", hex:sub(2), math.floor(alpha * 255 + 0.5))
end

hl.config({
    general = {
        gaps_in     = density.gaps_in,
        gaps_out    = density.gaps_out,
        border_size = tokens.border.width,

        col = {
            active_border   = rgba(color.accent),
            inactive_border = rgba(color.surface),
        },
    },

    decoration = {
        rounding       = density.rounding,
        rounding_power = 2,

        active_opacity   = 1.0,
        inactive_opacity = 1.0,

        shadow = {
            enabled      = true,
            range        = density.shadow_range,
            render_power = density.shadow_power,
            color        = rgba(color.bg, tokens.opacity.shadow),
        },

        blur = {
            enabled  = true,
            size     = density.blur_size,
            passes   = 1,
            vibrancy = 0.1696,
        },

        -- A faint accent glow marks the active window; inactive windows have none.
        glow = {
            enabled        = true,
            range          = density.glow_range,
            render_power   = 3,
            color          = rgba(color.accent, tokens.opacity.glow),
            color_inactive = rgba(color.scrim, 0),
        },
    },
})
