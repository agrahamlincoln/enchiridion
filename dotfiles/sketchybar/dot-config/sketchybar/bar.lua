local colors = require("colors")

-- Translucent bar in the style of the macOS 26+ menu bar
sbar.bar({
  topmost = "window",
  height = 28,
  color = colors.bar.bg,
  blur_radius = 30,
  border_width = 0,
  padding_right = 8,
  padding_left = 8,
  notch_width = 200,
})
