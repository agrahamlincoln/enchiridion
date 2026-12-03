-- macOS dark-appearance system palette over a translucent bar
local function rgba(r, g, b, a)
  return (math.floor(a * 255 + 0.5) << 24) | (r << 16) | (g << 8) | b
end

return {
  -- System colors (dark appearance)
  accent = 0xff0a84ff,
  red = 0xffff453a,
  orange = 0xffff9f0a,
  yellow = 0xffffd60a,
  green = 0xff32d74b,
  blue = 0xff0a84ff,
  magenta = 0xffbf5af2,

  -- Label hierarchy
  label = rgba(255, 255, 255, 0.85),
  label_secondary = rgba(255, 255, 255, 0.55),
  on_accent = 0xffffffff,

  -- Translucent fills for capsules and hover states
  fill = rgba(255, 255, 255, 0.10),
  fill_hover = rgba(255, 255, 255, 0.20),
  separator = rgba(255, 255, 255, 0.12),

  black = 0xff1c1c1e,
  white = rgba(255, 255, 255, 0.85),
  grey = rgba(255, 255, 255, 0.55),
  transparent = 0x00000000,

  bar = {
    bg = rgba(30, 30, 30, 0.35),
    border = rgba(255, 255, 255, 0.12),
  },
  popup = {
    bg = rgba(40, 40, 42, 0.78),
    border = rgba(255, 255, 255, 0.14),
  },
  bg1 = rgba(255, 255, 255, 0.10),
  bg2 = rgba(255, 255, 255, 0.10),

  with_alpha = function(color, alpha)
    if alpha > 1.0 or alpha < 0.0 then return color end
    return (color & 0x00ffffff) | (math.floor(alpha * 255.0) << 24)
  end,
}
