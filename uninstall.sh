#!/bin/bash
# Removes Daymark and puts back the wallpaper you had before it.
set -uo pipefail

LABEL=local.daymark.wallpaper
APP="$HOME/Library/Application Support/Daymark"
AGENT="$HOME/Library/LaunchAgents/$LABEL.plist"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
rm -f "$AGENT"

if [ -x "$APP/Daymark.app/Contents/MacOS/daymark" ]; then
  "$APP/Daymark.app/Contents/MacOS/daymark" restore
fi
rm -rf "$APP"
rm -rf "$HOME/Library/Mobile Documents/com~apple~CloudDocs/Daymark"

echo "Daymark is removed."
