#!/bin/bash
# Builds bin/Daymark.app: a hidden background app (no Dock icon) holding a
# universal daymark binary (Apple silicon + Intel). macOS only lets an app,
# not a bare command-line tool, change the wallpaper.
# Needs the Xcode Command Line Tools (xcode-select --install).
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p bin build

SRC=Sources/main.swift
MIN_OS=12.0
APP=bin/Daymark.app
VERSION=$(cat VERSION 2>/dev/null || echo 1.0.0)

compile() {  # $1 = arch, $2 = optional SDK path
  local sdk_args=()
  [ -n "${2:-}" ] && sdk_args=(-sdk "$2")
  swiftc -O ${sdk_args[@]+"${sdk_args[@]}"} -target "$1-apple-macos$MIN_OS" "$SRC" -o "build/daymark-$1" 2>build/swiftc.log
}

# The newest SDK sometimes does not match the installed compiler, so fall back
# to older SDKs until one works.
SDKS=("")
for s in $(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX*.*.sdk 2>/dev/null | sort -rV); do SDKS+=("$s"); done

for sdk in "${SDKS[@]}"; do
  if compile arm64 "$sdk" && compile x86_64 "$sdk"; then
    rm -rf "$APP" bin/daymark
    mkdir -p "$APP/Contents/MacOS"
    lipo -create build/daymark-arm64 build/daymark-x86_64 -output "$APP/Contents/MacOS/daymark"
    cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.daymark</string>
  <key>CFBundleName</key><string>Daymark</string>
  <key>CFBundleExecutable</key><string>daymark</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_OS</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
EOF
    codesign --force --sign - "$APP" >/dev/null 2>&1 || true
    rm -rf build
    echo "built $APP${sdk:+ (SDK: $(basename "$sdk"))}"
    exit 0
  fi
done

echo "build failed:" >&2
cat build/swiftc.log >&2
exit 1
