#!/bin/bash

source "$HOME/.config/sketchybar/colors.lua" 2>/dev/null || {
  # Define colors directly if colors.lua doesn't work
  accent=0xff0a84ff
  label=0xd9ffffff
  fill=0x1affffff
  red=0xffff453a
}

PLUGIN_DIR="$HOME/.config/sketchybar/plugins"

brew_item=(
  icon=􀐚
  label="?"
  padding_left=2
  padding_right=2
  icon.color=$label
  icon.font="SF Pro:Bold:12"
  icon.padding_left=8
  icon.padding_right=4
  label.color=$label
  label.font="SF Mono:Bold:12"
  label.padding_left=4
  label.padding_right=8
  background.color=$fill
  background.corner_radius=11
  background.height=22
  background.drawing=on
  background.border_width=0
  script="$PLUGIN_DIR/brew.sh"
  update_freq=3600
)

sketchybar --add event brew_update \
           --add item brew right \
           --set brew "${brew_item[@]}" \
           --subscribe brew brew_update routine
