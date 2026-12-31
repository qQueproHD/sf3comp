#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 qQueproHD. Links git-ignored local assets from the main checkout into a git worktree.
set -eu

TOP=$(cd "$(dirname "$0")/.." && pwd -P)
COMMON=$(cd "$TOP" && cd "$(git -C "$TOP" rev-parse --git-common-dir)" && pwd -P)
if [ "$(basename "$COMMON")" != ".git" ]; then
    echo "fork/worktree-link.sh: cannot resolve main checkout from $COMMON" >&2
    exit 1
fi
MAIN=$(dirname "$COMMON")

if [ "$TOP" = "$MAIN" ]; then
    echo "fork/worktree-link.sh: already in main checkout; nothing to link"
    exit 0
fi

linked=0
for rel in \
    fork/icon/custom.png \
    fork/icon/custom.jpg \
    fork/icon/custom.jpeg \
    fork/ios/Local.xcconfig \
    fork/ios/SF3Pad/Assets.xcassets/AppIcon.appiconset/AppIcon.png
do
    src="$MAIN/$rel"
    dst="$TOP/$rel"
    [ -e "$src" ] || continue
    if [ -e "$dst" ] && [ ! -L "$dst" ]; then
        echo "skip (real file exists): $rel"
        continue
    fi
    mkdir -p "$(dirname "$dst")"
    ln -sfn "$src" "$dst"
    echo "linked: $rel"
    linked=$((linked + 1))
done

if [ -f "$(dirname "$MAIN")/sfiii3nr1.zip" ]; then
    echo "ok: sfiii3nr1.zip found beside main checkout (fork/build.sh uses it automatically)"
fi
echo "fork/worktree-link.sh: linked $linked file(s)"
