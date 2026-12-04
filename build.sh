#!/bin/zsh
# Builds "PMF Equity Risk.app" (Apple silicon + Intel, macOS 13 or later) into build/,
# and the zip to send teammates into dist/. With --install, also copies the app to /Applications.
# Assembles in a temp folder because codesign rejects the Finder metadata that
# iCloud-synced folders like the Desktop attach to files.
set -euo pipefail
cd "$(dirname "$0")"

NAME="PMF Equity Risk"
EXE=PMFEquityRisk
MIN=13.0
ZIP="PMF-Equity-Risk-Mac.zip"

STAGE=$(mktemp -d)
APP="$STAGE/$NAME.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

[[ -f Resources/AppIcon.icns ]] || swift Tools/make_icon.swift Resources

ARCHS=(arm64 x86_64)
for arch in $ARCHS; do
    swiftc -O -swift-version 5 -target "$arch-apple-macos$MIN" -module-name "$EXE" \
        Sources/*.swift -o "$STAGE/$EXE-$arch"
done
lipo -create "${ARCHS[@]/#/$STAGE/$EXE-}" -output "$APP/Contents/MacOS/$EXE"

cp Resources/Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
xattr -cr "$APP"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"

rm -rf build dist
mkdir -p build dist
ditto --norsrc "$APP" "build/$NAME.app"
ditto -c -k --norsrc --keepParent "build/$NAME.app" "dist/$ZIP"
echo "Built build/$NAME.app ($(lipo -archs "build/$NAME.app/Contents/MacOS/$EXE"))"
echo "Zip to share: dist/$ZIP"

if [[ "${1:-}" == "--install" ]]; then
    rm -rf "/Applications/$NAME.app"
    ditto --norsrc "build/$NAME.app" "/Applications/$NAME.app"
    echo "Installed /Applications/$NAME.app"
fi
rm -rf "$STAGE"
