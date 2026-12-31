#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 qQueproHD. Single fast check runner for the sf3comp fork.
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "==> C++ remote_pad tests"
# Omit -I. so libc++ <version> cannot collide with ./VERSION on case-insensitive APFS.
clang++ -std=c++20 -Wall -Wextra -Werror \
    -Icps3recomp/machine -Icps3recomp/video -Icps3recomp/sound -Icps3recomp/runtime -Icps3recomp/port \
    fork/tests/test_remote_pad.cpp -o "$TMP/test_remote_pad"
"$TMP/test_remote_pad"

echo "==> Swift OverlayModel tests"
swiftc -parse-as-library \
    fork/ios/SF3Pad/OverlayModel.swift \
    fork/tests/test_overlay_model.swift \
    -o "$TMP/test_overlay_model"
"$TMP/test_overlay_model"

echo "==> Fork docs checks"
sh fork/tests/test_docs.sh

echo "==> Upstream safety audit"
sh tools/audit.sh

echo "==> recomp-common sync check"
bash cps3recomp/tools/sync-common.sh --check

echo "fork/check.sh: all checks passed"
