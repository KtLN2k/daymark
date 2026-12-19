#!/bin/bash
# Installs Daymark: sets today's calendar wallpaper and redraws it every day.
#
#   bash install.sh                      # light, weeks start on Sunday
#   bash install.sh --theme dark         # or: auto (follows macOS light/dark)
#   bash install.sh --week-start mon
#   bash install.sh --no-iphone          # skip the iPhone lock screens in iCloud Drive
set -euo pipefail
cd "$(dirname "$0")"

THEME=light
WEEK=sun
EXTRA=()
while [ $# -gt 0 ]; do
  case "$1" in
    --theme) THEME="${2:-}"; shift 2 ;;
    --week-start) WEEK="${2:-}"; shift 2 ;;
    --no-iphone) EXTRA=(--no-iphone); shift ;;
    *) echo "unknown option: $1" >&2; exit 1 ;;
  esac
done
case "$THEME" in light|dark|auto) ;; *) echo "--theme must be light, dark or auto" >&2; exit 1 ;; esac
case "$WEEK" in sun|mon) ;; *) echo "--week-start must be sun or mon" >&2; exit 1 ;; esac

LABEL=local.daymark.wallpaper
APP="$HOME/Library/Application Support/Daymark"
AGENT="$HOME/Library/LaunchAgents/$LABEL.plist"

BIN="$APP/Daymark.app/Contents/MacOS/daymark"

# Use the bundled app; build it only if it is missing.
[ -x bin/Daymark.app/Contents/MacOS/daymark ] || ./build.sh
mkdir -p "$APP" "$HOME/Library/LaunchAgents"
rm -rf "$APP/Daymark.app" "$APP/daymark"
cp -R bin/Daymark.app "$APP/Daymark.app"
cp uninstall.sh "$APP/uninstall.sh"
xattr -dr com.apple.quarantine "$APP/Daymark.app" 2>/dev/null || true

# Stop an earlier install before changing anything.
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true

# Set today's wallpaper now (this also remembers the current one for uninstall).
"$BIN" apply --theme "$THEME" --week-start "$WEEK" ${EXTRA[@]+"${EXTRA[@]}"} --force

# Redraw at midnight, at login, and every 15 minutes in case a screen was
# plugged in, the Mac slept through midnight, or (with auto) the theme changed.
cat > "$AGENT" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>$BIN</string>
    <string>apply</string>
    <string>--theme</string><string>$THEME</string>
    <string>--week-start</string><string>$WEEK</string>
$( [ ${#EXTRA[@]} -gt 0 ] && echo "    <string>--no-iphone</string>" )
  </array>
  <key>RunAtLoad</key><true/>
  <key>StartCalendarInterval</key>
  <dict><key>Hour</key><integer>0</integer><key>Minute</key><integer>0</integer></dict>
  <key>StartInterval</key><integer>900</integer>
  <key>ProcessType</key><string>Background</string>
  <key>StandardOutPath</key><string>$APP/daymark.log</string>
  <key>StandardErrorPath</key><string>$APP/daymark.log</string>
</dict>
</plist>
EOF
launchctl bootstrap "gui/$(id -u)" "$AGENT"

echo
echo "Daymark is installed. The wallpaper will change by itself every day."
echo "To remove it: bash ~/Library/Application\\ Support/Daymark/uninstall.sh"
