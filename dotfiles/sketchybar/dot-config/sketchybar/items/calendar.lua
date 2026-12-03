local settings = require("settings")
local colors = require("colors")

-- Clock item styled as a pill matching waybar
local clock = sbar.add("item", "widgets.clock", {
  position = "right",
  icon = {
    string = "􀐫",
    color = colors.label,
    font = { size = 14 },
    padding_left = 8,
    padding_right = 8,
  },
  label = {
    color = colors.label,
    padding_left = 8,
    padding_right = 8,
    font = {
      family = settings.font.numbers,
      size = 13,
      style = settings.font.style_map["Regular"]
    },
  },
  update_freq = 30,
  background = {
    color = colors.fill,
    corner_radius = 11,
    height = 22,
  },
})

-- Add spacing after the clock pill
sbar.add("item", "widgets.clock.padding", {
  position = "right",
  width = 1,
})

-- Date popup - unified dropdown style
local popup_width = 200
local date_popup = sbar.add("item", {
  position = "popup." .. clock.name,
  width = popup_width,
  align = "center",
  icon = { drawing = false },
  label = {
    string = "Today",
    font = { size = 14, style = settings.font.style_map["Bold"] },
    color = colors.label,
  },
  background = { drawing = false }
})

-- Full date display in popup
local full_date = sbar.add("item", {
  position = "popup." .. clock.name,
  width = popup_width,
  icon = {
    drawing = false,
  },
  label = {
    string = "Loading...",
    align = "center",
    font = { size = 12 },
    color = colors.label,
  },
  background = { drawing = false }
})

-- Update clock and date
clock:subscribe({ "forced", "routine", "system_woke" }, function(env)
  local time = os.date("%H:%M")
  local date_str = os.date("%A, %B %d, %Y")

  clock:set({
    label = time
  })

  full_date:set({
    label = date_str
  })
end)

-- Mouse interactions
clock:subscribe("mouse.clicked", function(env)
  if env.BUTTON == "right" then
    -- Right click opens Date & Time preferences
    sbar.exec("open /System/Library/PreferencePanes/DateAndTime.prefpane")
  else
    -- Left click toggles popup
    local should_draw = clock:query().popup.drawing == "off"
    clock:set({ popup = { drawing = should_draw } })
  end
end)

clock:subscribe("mouse.exited.global", function()
  clock:set({ popup = { drawing = false } })
end)

-- Hover effects with smooth animations
clock:subscribe("mouse.entered", function()
  sbar.animate("tanh", 10, function()
    clock:set({
      background = {
        color = colors.fill_hover,
        border_width = 0,
        corner_radius = 11,
        height = 22,
      }
    })
  end)
end)

clock:subscribe("mouse.exited", function()
  sbar.animate("tanh", 10, function()
    clock:set({
      background = {
        color = colors.fill,
        border_width = 0,
        corner_radius = 11,
        height = 22,
      }
    })
  end)
end)

-- Initialize
clock:set({
  icon = "􀐫",
  label = os.date("%H:%M")
})
