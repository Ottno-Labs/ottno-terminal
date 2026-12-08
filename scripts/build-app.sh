#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FINAL_APP="$ROOT/.build/OttnoTerminal.app"
STAGING="$ROOT/.build/app-staging"
APP="$STAGING/OttnoTerminal.app"
EXECUTABLE="$APP/Contents/MacOS/OttnoTerminal"
CHECKOUT_ID="$(printf '%s' "$ROOT" | shasum -a 256 | cut -c1-12)"
BUNDLE_ID="${OTTNO_BUNDLE_ID:-ai.ottno.terminal.dev.$CHECKOUT_ID}"
VERSION="${OTTNO_VERSION:-0.1.0}"

if [[ ! "$BUNDLE_ID" =~ ^[A-Za-z0-9.-]+$ ]]; then
    printf 'Invalid bundle identifier: %s\n' "$BUNDLE_ID" >&2
    exit 1
fi
if [[ ! "$VERSION" =~ ^[0-9]+([.][0-9]+){1,2}$ ]]; then
    printf 'Invalid version: %s\n' "$VERSION" >&2
    exit 1
fi

cd "$ROOT"
swift build --product OttnoTerminal
# Assemble in a staging bundle so an interrupted build never leaves a truncated, unsignable app.
rm -rf "$STAGING"
trap 'rm -rf "$STAGING"' EXIT
mkdir -p "$APP/Contents/MacOS"
cp "$ROOT/.build/debug/OttnoTerminal" "$EXECUTABLE"
cmp -s "$ROOT/.build/debug/OttnoTerminal" "$EXECUTABLE"
mkdir -p "$APP/Contents/Resources/ThirdPartyLicenses"
for notice in LICENSE NOTICE TRADEMARKS.md THIRD_PARTY_NOTICES.md; do
    cp -f "$ROOT/$notice" "$APP/Contents/Resources/$notice"
done
cp -f "$ROOT"/ThirdPartyLicenses/* "$APP/Contents/Resources/ThirdPartyLicenses/"
mkdir -p "$APP/Contents/Resources/Sounds"
cp -f "$ROOT"/Resources/Sounds/*.wav "$APP/Contents/Resources/Sounds/"
cp -f "$ROOT/Resources/Sounds/09-command-completed.wav" \
    "$APP/Contents/Resources/09-command-completed.wav"
swift "$ROOT/scripts/make-app-icon.swift" \
    "$ROOT/Resources/Brand/ottno.svg" "$ROOT/.build/OttnoTerminal.iconset"
iconutil -c icns "$ROOT/.build/OttnoTerminal.iconset" \
    -o "$APP/Contents/Resources/OttnoTerminal.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Terminal command file</string>
            <key>CFBundleTypeRole</key>
            <string>Shell</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array><string>com.apple.terminal.shell-script</string></array>
        </dict>
    </array>
    <key>CFBundleExecutable</key>
    <string>OttnoTerminal</string>
    <key>CFBundleIconFile</key>
    <string>OttnoTerminal</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Ottno Terminal (Dev)</string>
    <key>CFBundleDisplayName</key>
    <string>Ottno Terminal (Dev)</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>SSH URL</string>
            <key>CFBundleURLSchemes</key>
            <array><string>ssh</string></array>
        </dict>
    </array>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright 2026 OttnoAI Inc. Licensed under the Apache License 2.0.</string>
    <key>NSDesktopFolderUsageDescription</key>
    <string>Ottno Terminal opens shells and commands in Desktop folders you choose.</string>
    <key>NSDocumentsFolderUsageDescription</key>
    <string>Ottno Terminal opens shells and commands in Documents folders you choose.</string>
    <key>NSDownloadsFolderUsageDescription</key>
    <string>Ottno Terminal opens shells and commands in Downloads folders you choose.</string>
    <key>NSNetworkVolumesUsageDescription</key>
    <string>Ottno Terminal opens shells and commands on network volumes you choose.</string>
    <key>NSRemovableVolumesUsageDescription</key>
    <string>Ottno Terminal opens shells and commands on removable volumes you choose.</string>
    <key>NSServices</key>
    <array>
        <dict>
            <key>NSMenuItem</key>
            <dict><key>default</key><string>New Ottno Terminal at Folder</string></dict>
            <key>NSMessage</key>
            <string>openFolder</string>
            <key>NSPortName</key>
            <string>Ottno Terminal</string>
            <key>NSRequiredContext</key>
            <dict><key>NSApplicationIdentifier</key><string>com.apple.finder</string></dict>
            <key>NSRestricted</key>
            <true/>
            <key>NSSendFileTypes</key>
            <array><string>public.directory</string></array>
        </dict>
    </array>
</dict>
</plist>
PLIST

plutil -lint "$APP/Contents/Info.plist"
codesign --force --deep --options runtime --sign - "$APP"
codesign --verify --deep --strict "$APP"
rm -rf "$FINAL_APP"
mv "$APP" "$FINAL_APP"
trap - EXIT
rm -rf "$STAGING"
printf 'Built and ad-hoc signed %s\n' "$FINAL_APP"
