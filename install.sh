#!/bin/bash
# Installs (or updates) PMF Equity Risk into /Applications and opens it.
# Usage: curl -fsSL <url of this script> | bash
set -euo pipefail

ZIP_URL="${PMF_ZIP_URL:-https://github.com/williawesomey-commits/pmf-equity-risk/releases/latest/download/PMF-Equity-Risk-Mac.zip}"
APP="PMF Equity Risk.app"
DEST="/Applications"

if [[ "$(uname)" != "Darwin" ]]; then echo "This app is for macOS only." >&2; exit 1; fi
major=$(sw_vers -productVersion | cut -d. -f1)
if (( major < 13 )); then echo "PMF Equity Risk needs macOS 13 (Ventura) or later." >&2; exit 1; fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

echo "Downloading PMF Equity Risk…"
curl -fL --progress-bar "$ZIP_URL" -o "$tmp/app.zip"
ditto -x -k "$tmp/app.zip" "$tmp/x"
[[ -d "$tmp/x/$APP" ]] || { echo "Download did not contain $APP." >&2; exit 1; }
codesign --verify --deep --strict "$tmp/x/$APP" || { echo "App signature check failed." >&2; exit 1; }

# Quit a running copy before replacing it.
osascript -e 'tell application id "org.pmf.equityrisk" to quit' >/dev/null 2>&1 || true

SUDO=""
[[ -w "$DEST" ]] || SUDO="sudo"
$SUDO rm -rf "$DEST/$APP"
$SUDO ditto "$tmp/x/$APP" "$DEST/$APP"
$SUDO xattr -dr com.apple.quarantine "$DEST/$APP" 2>/dev/null || true

echo "Installed $DEST/$APP"
open "$DEST/$APP"
