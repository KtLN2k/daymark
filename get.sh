#!/bin/bash
# One-line installer for Daymark. Downloads the latest release and runs install.sh.
#
#   curl -fsSL https://raw.githubusercontent.com/KtLN2k/daymark/main/get.sh | bash
#   curl -fsSL https://raw.githubusercontent.com/KtLN2k/daymark/main/get.sh | bash -s -- --theme dark
set -euo pipefail

REPO=KtLN2k/daymark
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "Downloading Daymark..."
curl -fsSL "https://github.com/$REPO/releases/latest/download/Daymark.zip" -o "$TMP/Daymark.zip"
ditto -x -k "$TMP/Daymark.zip" "$TMP"
bash "$TMP/Daymark/install.sh" "$@"
