#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 qQueproHD.
# Fork-only. Builds build/collection/SF3comp.app from your ROM set and copies it to /Applications, with the fork's icon: your own picture if
# fork/icon/custom.png (or .jpg) is there (git-ignored: it stays on this machine), else fork/icon/icon.svg.
#   fork/build.sh [ROM]      ROM: path to sfiii3nr1.zip (default: $SF3_ROM, else sfiii3nr1.zip beside the repository)
set -eu
REPO=$(cd "$(dirname "$0")/.." && pwd -P)
MAIN_REPO=$REPO
if COMMON=$(git -C "$REPO" rev-parse --git-common-dir 2>/dev/null); then
    COMMON=$(cd "$REPO" && cd "$COMMON" && pwd -P)
    [ "$(basename "$COMMON")" = ".git" ] && MAIN_REPO=$(dirname "$COMMON")
fi
if [ -n "${1:-}" ]; then
    ROM=$1
elif [ -n "${SF3_ROM:-}" ]; then
    ROM=$SF3_ROM
elif [ -f "$(dirname "$REPO")/sfiii3nr1.zip" ]; then
    ROM=$(dirname "$REPO")/sfiii3nr1.zip
else
    ROM=$(dirname "$MAIN_REPO")/sfiii3nr1.zip
fi
[ -f "$ROM" ] || { echo "fork/build.sh: ROM set not found: $ROM (pass its path, or set SF3_ROM)" >&2; exit 1; }
ROM=$(cd "$(dirname "$ROM")" && pwd)/$(basename "$ROM")
cd "$REPO"

# In a worktree, fail fast before translating if a custom icon exists in main but isn't linked here.
if [ "$MAIN_REPO" != "$REPO" ]; then
    has_custom=0
    for custom in fork/icon/custom.png fork/icon/custom.jpg fork/icon/custom.jpeg; do
        [ -f "$custom" ] && has_custom=1 && break
    done
    if [ "$has_custom" = 0 ]; then
        for custom in fork/icon/custom.png fork/icon/custom.jpg fork/icon/custom.jpeg; do
            if [ -f "$MAIN_REPO/$custom" ]; then
                echo "fork/build.sh: $custom exists in main checkout but is missing in this worktree." >&2
                echo "Run fork/worktree-link.sh first." >&2
                exit 1
            fi
        done
    fi
fi

bash cps3recomp/tools/translate.sh "$ROM" 0
sh cps3recomp/tools/collection.sh
FORCE=1 sh cps3recomp/tools/make_app.sh --collection

APP=build/collection/SF3comp.app
PLIST=$APP/Contents/Info.plist
mkdir -p "$APP/Contents/Resources"
ICON=fork/icon/icon.svg
for custom in fork/icon/custom.png fork/icon/custom.jpg fork/icon/custom.jpeg; do
    [ -f "$custom" ] && ICON=$custom && break
done
swift fork/icon/make_icns.swift "$ICON" "$APP/Contents/Resources/AppIcon.icns"
[ -s "$APP/Contents/Resources/AppIcon.icns" ] || { echo "fork/build.sh: AppIcon.icns missing or empty" >&2; exit 1; }
/usr/libexec/PlistBuddy -c "Delete :CFBundleIconFile" "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$PLIST"
/usr/libexec/PlistBuddy -c "Delete :NSLocalNetworkUsageDescription" "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :NSLocalNetworkUsageDescription string 'SF3comp listens on your local network for the SF3Pad iOS gamepad.'" "$PLIST"
/usr/libexec/PlistBuddy -c "Delete :NSBonjourServices" "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :NSBonjourServices array" "$PLIST"
/usr/libexec/PlistBuddy -c "Add :NSBonjourServices:0 string _sf3pad._udp" "$PLIST"
# Prefer a stable Apple Development identity if one is installed so macOS Local Network privacy persists across rebuilds.
SIGN_ID="${SF3_CODESIGN_IDENTITY:-}"
if [ -z "$SIGN_ID" ]; then
    SIGN_ID=$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -n 1 || true)
fi
codesign --force --deep -s "${SIGN_ID:--}" "$APP"
touch "$APP" # (Finder re-reads the icon)
echo "fork/build.sh: built $APP"

# (the app is self-contained: settings and ROM paths live in ~/Library/Application Support/SF3comp)
if [ -z "${NO_INSTALL:-}" ]; then
    rm -rf /Applications/SF3comp.app
    ditto "$APP" /Applications/SF3comp.app
    [ -s /Applications/SF3comp.app/Contents/Resources/AppIcon.icns ] || {
        echo "fork/build.sh: installed app is missing AppIcon.icns" >&2
        exit 1
    }
    LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    [ -x "$LSREG" ] && "$LSREG" -f /Applications/SF3comp.app >/dev/null 2>&1 || true
    echo "fork/build.sh: installed /Applications/SF3comp.app (NO_INSTALL=1 skips this)"
fi
