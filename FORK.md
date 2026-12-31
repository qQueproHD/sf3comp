# This fork

A personal fork of [tmcleroy/sf3comp](https://github.com/tmcleroy/sf3comp). `main` is upstream's `main` with
a short stack of fork commits on top. The ROM set and everything derived from it (`work/`, `build/`) stay local.

## Patches

Every fork change to an upstream file, one commit each. Keep this table current: it is what a rebase conflict is
resolved against.

| Change | Files | Why |
|---|---|---|
| Pause and frame step on Cmd+P / Cmd+O; the keyboard is not read as game input while Cmd is held | `cps3recomp/port/frontend_sdl.cpp` | Plain P and O are free for a button layout; Cmd+O does not also press O's button |
| Always-on UDP + Bonjour remote gamepad receiver (`fork/remote_pad.h`) for the iOS SF3Pad companion app | `cps3recomp/port/frontend_sdl.cpp` | Use an iPhone as a low-latency 6-button arcade controller (P1 or P2, with menu toggle/navigation) |

Fork-only files (never conflict): `AGENTS.md`, `CLAUDE.md`, `FORK.md`, `.githooks/`, `fork/`.

## Rules

- **Small patches.** Touch upstream files as little as the change needs. A feature of your own goes in new files with
  a minimal hook into upstream code.
- **Upstream first** for anything generally useful (remappable shortcuts, say): send it as a PR to tmcleroy/sf3comp,
  then drop the fork's commit once it lands.
- **Keep out of `cps3recomp/recomp-common/`**: it is a copy synced from another repository
  (`cps3recomp/tools/sync-common.sh`), and a change there is overwritten.
- One commit per change, and a row in Patches for it.

## Build

```sh
fork/build.sh /path/to/sfiii3nr1.zip    # translate, build, bundle with the fork icon, install to /Applications
```

App icon: put your own picture at `fork/icon/custom.png` (or `.jpg`) and rebuild. It is git-ignored, so it never
reaches the public repository; without it the build uses `fork/icon/icon.svg`.

## iPhone gamepad (`fork/ios/`)

A native SwiftUI/UIKit iPhone controller replicating RetroArch's `flat/arcade` (`landscape-6`) layout, hitboxes,
combo zones, and `range_mod = 1.5` touch feel. It talks directly to `sf3comp` over local UDP (`_sf3pad._udp`,
port `38383`).

First-time setup:
1. Sign into `Xcode > Settings > Accounts` with your Apple ID (Free Personal Team works — no paid account needed).
2. Copy `fork/ios/Local.xcconfig.example` to `fork/ios/Local.xcconfig` (git-ignored) and fill in your Team ID and a
   unique bundle ID, or open `fork/ios/SF3Pad.xcodeproj` in Xcode and pick your Personal Team in Signing & Capabilities.
3. Plug your iPhone in once, enable Developer Mode (`Settings > Privacy & Security > Developer Mode`), turn on
   **Connect via network** in Xcode's Devices window, and run once (then tap **Trust** under
   `Settings > General > VPN & Device Management`).

Weekly 7-day profile refresh (over Wi-Fi, no cable needed):
```sh
fork/ios/install.sh                     # uses SF3PAD_DEVICE from fork/ios/Local.xcconfig
fork/ios/install.sh "<Your iPhone Name>" # or pass a device name/UDID explicitly
```

Needs Xcode's command-line tools and `brew install cmake ninja sdl3` (SDL 3.4.16+). Upstream's own steps are in
`docs/BUILDING.md`.

## Update from upstream

Upstream moves fast. Update when a release has something you want, not on every commit.

```sh
fork/update.sh                          # fetch, backup tag, rebase the fork commits onto upstream/main
fork/build.sh /path/to/sfiii3nr1.zip    # rebuild and play-test
git push --force-with-lease origin main
```

`main` is rewritten by each update, so it is force-pushed; `fork-backup/*` tags (local) are the undo.

## Checks

GitHub Actions CI is disabled on this fork, so checks run locally. Run `fork/check.sh` before pushing (it runs the
C++ `fork/remote_pad.h` tests, Swift `OverlayModel.swift` tests, fork doc checks, `tools/audit.sh`, and
`bash cps3recomp/tools/sync-common.sh --check`), and play-test the build after game or control changes. Set
`git config core.hooksPath .githooks` once per clone to run `fork/check.sh` on pre-commit. In a new git worktree,
run `fork/worktree-link.sh` first so local git-ignored icons and `fork/ios/Local.xcconfig` are linked.

## Remotes

`origin` is this fork (qQueproHD/sf3comp), `upstream` is tmcleroy/sf3comp. An upstream PR comes from a branch made off
`upstream/main` that carries only the change being sent, never the fork's own commits.
