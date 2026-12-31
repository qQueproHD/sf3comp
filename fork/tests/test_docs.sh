#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 qQueproHD. Fork governance doc size caps and path-integrity checks.
set -eu

ROOT=$(cd "$(dirname "$0")/../.." && pwd)

python3 - "$ROOT" <<'PY'
import os
import re
import subprocess
import sys

root = sys.argv[1]
errors = []

caps = [
    ("AGENTS.md", 2000),
    ("fork/owner.md", 8000),
]
for rel, limit in caps:
    p = os.path.join(root, rel)
    if not os.path.isfile(p):
        errors.append(f"missing required doc: {rel}")
    else:
        size = os.path.getsize(p)
        if size > limit:
            errors.append(f"{rel} is {size} bytes (cap {limit})")

claude_path = os.path.join(root, "CLAUDE.md")
if not os.path.isfile(claude_path):
    errors.append("missing CLAUDE.md")
else:
    with open(claude_path, "r", encoding="utf-8") as fh:
        if "AGENTS.md" not in fh.read():
            errors.append("CLAUDE.md must reference AGENTS.md")

fork_md = os.path.join(root, "FORK.md")
if not os.path.isfile(fork_md):
    errors.append("missing FORK.md")

# Check backtick-quoted repo paths in fork docs (skipping commands, flags, URLs, and git-ignored local files).
checked_docs = ["AGENTS.md", "FORK.md", "fork/owner.md"]
tick_re = re.compile(r"`([^`\n]+)`")
path_re = re.compile(r"^[A-Za-z0-9._-]+(?:/[A-Za-z0-9._-]+)+/?$|^(?:AGENTS|CLAUDE|FORK)\.md$")

missing = []
for rel in checked_docs:
    doc_path = os.path.join(root, rel)
    if not os.path.isfile(doc_path):
        continue
    with open(doc_path, "r", encoding="utf-8") as fh:
        text = fh.read()
    # Strip fenced code blocks so shell examples and paths like /path/to/... are ignored.
    text = re.sub(r"```.*?```", "", text, flags=re.S)
    for m in tick_re.finditer(text):
        tok = m.group(1).strip()
        if not path_re.match(tok):
            continue
        if tok.startswith(("tmcleroy/", "qQueproHD/", "flat/", "fork-backup/", "P1/", "upstream/", "origin/")):
            continue
        target = os.path.join(root, tok.rstrip("/"))
        if not os.path.exists(target):
            missing.append((rel, tok))

if missing:
    # Keep trailing slashes intact so directory-only .gitignore rules still match when absent on disk.
    proc = subprocess.run(
        ["git", "-C", root, "check-ignore", "--no-index", "--stdin"],
        input="\n".join(t for _, t in missing) + "\n",
        text=True,
        capture_output=True,
    )
    ignored = set(proc.stdout.splitlines())
    for doc, tok in missing:
        if tok not in ignored:
            errors.append(f"{doc}: broken path `{tok}`")

if errors:
    for e in errors:
        print(f"DOCS FAIL: {e}", file=sys.stderr)
    sys.exit(1)

print("ok: test_docs (caps and links passed)")
PY
