#!/bin/bash

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title Fader Volume
# @raycast.mode silent

# Optional parameters:
# @raycast.icon 🎚️
# @raycast.argument1 { "type": "text", "placeholder": "App (e.g. Spotify)" }
# @raycast.argument2 { "type": "text", "placeholder": "Volume 0-150 or mute" }

APP="$1"
VAL="$2"

if [ "$VAL" = "mute" ]; then
  open "fader://mute?app=${APP}"
else
  open "fader://set?app=${APP}&vol=${VAL}"
fi
