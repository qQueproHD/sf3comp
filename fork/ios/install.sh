#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 qQueproHD. Builds and installs SF3Pad onto your iPhone over Wi-Fi or USB.
#
# Usage:
#   fork/ios/install.sh "<Your iPhone Name or UDID>"
#   SF3PAD_DEVICE="My iPhone" fork/ios/install.sh
set -eu

DIR=$(cd "$(dirname "$0")" && pwd)
DEVICE=${1:-${SF3PAD_DEVICE:-}}

if [ -z "$DEVICE" ]; then
    echo "Usage: $0 \"<iPhone Name or UDID>\"" >&2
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
