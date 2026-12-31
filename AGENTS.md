# SF3comp fork

Personal fork of `tmcleroy/sf3comp` (`fork/remote_pad.h` + `fork/ios/SF3Pad/`). Read `FORK.md` before editing for fork-only paths, the Patches table, and rebase rules.

- **Owner:** Not an engineer. Explain real trade-offs in 1–2 plain sentences; ask only about looks, controls, words, or external/irreversible actions. Open a PR and merge only on the owner's word.
- **Checks & CI:** Run `fork/check.sh` before committing (`.githooks/pre-commit` runs it). **GitHub Actions CI is disabled on this fork** — never wait on remote CI or call `watch_pull_request` expecting CI.
- **Worktrees:** Run `fork/worktree-link.sh` first in any new git worktree.
- **Devices & UI quirks:** Prefer snappy native UIKit controls over custom SwiftUI ones in `SF3Pad`. Use the already-installed **iPhone 17** Simulator. On macOS 27, `killall "Siri AI"` refreshes the launcher icon cache after icon rebuilds.
- Comments explain *why* in one line, never history or narration.
