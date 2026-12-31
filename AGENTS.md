# SF3comp fork

Personal fork of `tmcleroy/sf3comp` (`main` rebases onto `upstream/main` via `fork/update.sh`), adding a macOS UDP/Bonjour gamepad receiver (`fork/remote_pad.h`) and native iPhone controller (`fork/ios/SF3Pad/`). The owner is not an engineer: the owner decides controls, visuals, and copy; agents decide engineering.

## Governance

- **Working with the owner:** Explain real trade-offs in 1–2 plain user-facing sentences. Ask only about looks, controls, words, or external/irreversible actions. Read `fork/owner.md` before proposing UI, icon, or control changes; add one line there when the owner turns an idea down.
- **Fork-only discipline:** Read `FORK.md` before editing. Keep new code in fork-only paths (`AGENTS.md`, `CLAUDE.md`, `FORK.md`, `.githooks/`, `fork/`). Any upstream edit needs its own commit and a row in `FORK.md`'s Patches table. Never edit `cps3recomp/recomp-common/`.
- **Public repo hygiene:** `origin` (`qQueproHD/sf3comp`) is public. Never commit ROMs, personal icons, signing IDs, device names, or local paths (`tools/audit.sh` enforces this). New source/script files need GPL-3.0 SPDX and copyright headers.

## Workflow & devices

- **Worktrees:** Run `fork/worktree-link.sh` first in any new git worktree so git-ignored local icons and `fork/ios/Local.xcconfig` are linked.
- **Checks & CI:** Run `fork/check.sh` before committing (`.githooks/pre-commit` runs it). **GitHub Actions CI is disabled on this fork** — never wait on remote CI or call `watch_pull_request` expecting CI. Open a PR and merge only on the owner's word.
- **iOS & macOS:** `fork/ios/install.sh` reads `SF3PAD_DEVICE` from git-ignored `fork/ios/Local.xcconfig`. For Simulator work, use the already-installed **iPhone 17** Simulator. On macOS 27, launcher icons cache in `Siri AI` (`killall "Siri AI"` refreshes after icon rebuilds).
- Comments explain *why* in one line, never history or narration.
