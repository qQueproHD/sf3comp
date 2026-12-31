#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 qQueproHD. Builds and installs SF3Pad onto your iPhone over Wi-Fi or USB.
#
# Usage:
#   fork/ios/install.sh                          # uses SF3PAD_DEVICE from env or fork/ios/Local.xcconfig
#   fork/ios/install.sh "<Your iPhone Name or UDID>"
set -eu

DIR=$(cd "$(dirname "$0")" && pwd -P)
REPO=$(cd "$DIR/../.." && pwd -P)
MAIN_REPO=$REPO
if COMMON=$(git -C "$REPO" rev-parse --git-common-dir 2>/dev/null); then
    COMMON=$(cd "$REPO" && cd "$COMMON" && pwd -P)
    [ "$(basename "$COMMON")" = ".git" ] && MAIN_REPO=$(dirname "$COMMON")
fi

# In a worktree, fail before falling back if local signing or custom icon exists in the main checkout.
if [ "$MAIN_REPO" != "$REPO" ]; then
    for rel in fork/ios/Local.xcconfig fork/ios/SF3Pad/Assets.xcassets/AppIcon.appiconset/AppIcon.png; do
        if [ ! -e "$REPO/$rel" ] && [ -e "$MAIN_REPO/$rel" ]; then
            echo "fork/ios/install.sh: $rel exists in main checkout but is missing in this worktree." >&2
            echo "Run fork/worktree-link.sh first." >&2
            exit 1
        fi
    done
fi

DEVICE=${1:-${SF3PAD_DEVICE:-}}
if [ -z "$DEVICE" ] && [ -f "$DIR/Local.xcconfig" ]; then
    DEVICE=$(sed -n 's/^[[:space:]]*SF3PAD_DEVICE[[:space:]]*=[[:space:]]*//p' "$DIR/Local.xcconfig" | head -n 1 | sed 's|[[:space:]]*//.*$||; s/^[[:space:]]*//; s/[[:space:]]*$//; s/^"//; s/"$//')
fi

if [ -z "$DEVICE" ]; then
    echo "Usage: $0 \"<iPhone Name or UDID>\"" >&2
    echo "Or set SF3PAD_DEVICE in fork/ios/Local.xcconfig." >&2
    echo "" >&2
    echo "Available physical iOS devices:" >&2
    xcrun devicectl list devices 2>/dev/null || true
    exit 1
fi

if [ ! -f "$DIR/Local.xcconfig" ]; then
    echo "Note: $DIR/Local.xcconfig not found." >&2
    echo "Copy Local.xcconfig.example to Local.xcconfig and set DEVELOPMENT_TEAM + PRODUCT_BUNDLE_IDENTIFIER" >&2
    echo "(or set your Personal Team once inside Xcode)." >&2
fi

ICON_OUT="$DIR/SF3Pad/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
if [ ! -f "$ICON_OUT" ]; then
    echo "Note: $ICON_OUT missing (git-ignored); rendering fallback from fork/icon/icon.svg..." >&2
    swift - "$DIR/../icon/icon.svg" "$ICON_OUT" <<'SWIFT'
import AppKit
let args = CommandLine.arguments
guard let img = NSImage(contentsOfFile: args[1]) else { exit(1) }
let px = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor.black.setFill()
NSRect(x: 0, y: 0, width: px, height: px).fill()
img.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
NSGraphicsContext.restoreGraphicsState()
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
SWIFT
fi

DERIVED="$DIR/build/DerivedData"
echo "Building SF3Pad for $DEVICE..."
xcodebuild \
    -project "$DIR/SF3Pad.xcodeproj" \
    -scheme SF3Pad \
    -configuration Release \
    -sdk iphoneos \
    -derivedDataPath "$DERIVED" \
    -allowProvisioningUpdates \
    build

APP="$DERIVED/Build/Products/Release-iphoneos/SF3Pad.app"
echo "Installing $APP onto $DEVICE..."
xcrun devicectl device install app --device "$DEVICE" "$APP"
echo "Done! SF3Pad installed (7-day Free Personal Team profile refreshed)."
