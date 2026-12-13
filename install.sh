#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ $(uname -s) == Darwin ]] || { echo 'This installer requires macOS.'; exit 1; }
SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
if [[ ! -d "$SDK" && -n "${WIDGET_PACKAGE_DIR:-}" ]]; then SDK=$(xcrun --sdk macosx --show-sdk-path); fi
[[ -d "$SDK" ]] || { echo 'macOS 26 SDK not found; no changes made.'; exit 1; }
ARCH=$(uname -m)
if [[ -n "${WIDGET_PACKAGE_DIR:-}" ]]; then ARCH=${WIDGET_ARCH:-$ARCH}; fi
[[ "$ARCH" == arm64 || "$ARCH" == x86_64 ]] || { echo 'Unsupported architecture'; exit 1; }
WORK=$(mktemp -d "${TMPDIR:-/tmp}/samstudio2.XXXXXXXX")
trap 'rm -rf "$WORK"' EXIT
APP="$HOME/Applications/Widget.app"
LEGACY="$HOME/Applications/SAM Widget Studio V2.app"
if [[ -z "${WIDGET_PACKAGE_DIR:-}" && -e "$APP" && -e "$LEGACY" ]]; then
    echo 'Both Widget.app and the old app exist. No changes made; resolve the duplicate first.'; exit 1
fi
OLD="$APP"
[[ ! -e "$LEGACY" ]] || OLD="$LEGACY"
CONFIG="$HOME/Library/Application Support/SAM Widget Studio V2"
A="$WORK/Widget.app"
mkdir -p "$A/Contents/MacOS"
echo "Building with $SDK"
"$(xcrun --find swiftc)" -swift-version 5 -O -sdk "$SDK" -target "$ARCH-apple-macos13.0" -framework AppKit -framework CoreGraphics -framework IOKit -framework ServiceManagement main.swift SkinStore.swift AirPlay.swift UniversalLyrics.swift AppleMusicLyrics/*.swift -o "$A/Contents/MacOS/SAMWidgetStudioV2"
cat > "$A/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.sam.widgetstudio.v2</string>
<key>CFBundleName</key><string>Widget</string>
<key>CFBundleDisplayName</key><string>Widget</string>
<key>CFBundleIconFile</key><string>Widget.icns</string>
<key>CFBundleExecutable</key><string>SAMWidgetStudioV2</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>402</string>
<key>CFBundleShortVersionString</key><string>4.0.0</string>
<key>WidgetReleaseChannel</key><string>rc.2</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Read Apple Music playback information and control music when you request it.</string>
</dict></plist>
PLIST
mkdir -p "$A/Contents/Resources"
cp Widget.icns "$A/Contents/Resources/Widget.icns"
/usr/bin/plutil -lint "$A/Contents/Info.plist"
/usr/bin/codesign --force --sign "${SAM_SIGN_IDENTITY:--}" "$A"
/usr/bin/codesign --verify --strict "$A"
if [[ -n "${WIDGET_PACKAGE_DIR:-}" ]]; then
    mkdir -p "$WIDGET_PACKAGE_DIR"
    output="$WIDGET_PACKAGE_DIR/Widget-macos-$ARCH.zip"
    [[ ! -e "$output" ]] || { echo 'Output already exists'; exit 1; }
    /usr/bin/ditto -c -k --sequesterRsrc --keepParent "$A" "$output"
    echo "Packaged: $output (ad-hoc signed unless a signing identity was provided; not notarized)"
    exit 0
fi
mkdir -p "$CONFIG/Lyrics" "$HOME/Applications"
for skin in desktop lock; do [[ -f "$CONFIG/$skin.json" ]] || cp "$skin.json" "$CONFIG/$skin.json"; done
/usr/bin/pkill -x SAMWidgetStudioV2 2>/dev/null || true
for i in {1..30}; do /usr/bin/pgrep -x SAMWidgetStudioV2 >/dev/null || break; sleep 0.2; done
if /usr/bin/pgrep -x SAMWidgetStudioV2 >/dev/null; then echo "Quit the old Widget and retry; app unchanged."; exit 1; fi
STAGE="$HOME/Applications/.SAM-Widget-Studio-V2-install-$$.app"
[[ ! -e "$STAGE" ]] || { echo "Staging path exists; no app changes made."; exit 1; }
/usr/bin/ditto "$A" "$STAGE"
/usr/bin/codesign --verify --strict "$STAGE"
PREVIOUS="$WORK/previous.app"
if [[ -e "$OLD" ]]; then mv "$OLD" "$PREVIOUS"; fi
if ! mv "$STAGE" "$APP"; then [[ ! -e "$PREVIOUS" ]] || mv "$PREVIOUS" "$OLD"; exit 1; fi
rollback() {
    echo "New app did not stay running; restoring previous app if available."
    /usr/bin/pkill -x SAMWidgetStudioV2 2>/dev/null || true
    if [[ -e "$PREVIOUS" ]]; then
        mv "$APP" "$WORK/failed.app"
        if mv "$PREVIOUS" "$OLD"; then
            /usr/bin/open -n "$OLD" || true
            echo "Previous app restored; saved layouts were not replaced."
        else
            echo "Rollback move failed. Retrieve the previous app from the recovery backup printed by upgrade.sh."
        fi
    else
        echo "No previous app exists. The new app remains installed for diagnosis."
    fi
    exit 1
}
# Launch Services can temporarily return -600 after replacement. Retry once.
sleep 2
/usr/bin/open -n "$APP" || { sleep 2; /usr/bin/open -n "$APP" || true; }
for i in {1..24}; do /usr/bin/pgrep -x SAMWidgetStudioV2 >/dev/null && break; sleep 0.5; done
/usr/bin/pgrep -x SAMWidgetStudioV2 >/dev/null || rollback
sleep 3
/usr/bin/pgrep -x SAMWidgetStudioV2 >/dev/null || rollback
echo "Installed and running: $APP"
echo 'Widget > Troubleshooting > System Health… displays live diagnostics. Startup check is not a functional test.'
