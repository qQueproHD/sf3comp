# Owner preferences

Durable product, visual, and control decisions for this fork. Read before proposing UI, icon, or control changes; add one concise line when the owner rejects an idea.

## Controls & SF3Pad

- Keep RetroArch's `flat/arcade` (`landscape-6`) ergonomics: `range_mod = 1.5` face/combo hysteresis, 14 invisible combo zones, and release-inside top-bar triggers (`fork/ios/SF3Pad/OverlayModel.swift`).
- D-pad uses unified polar 8-way hit-testing with angular hysteresis, zero corner dead zones, bezel hold capture (`holdRadius = 2.5`), and guaranteed neutral SOCD cleanup (`LEFT+RIGHT` and `UP+DOWN` must never be emitted together).
- Prefer native UIKit controls (e.g., `UISegmentedControl` with snappy animation) over sluggish custom SwiftUI toggles when touch responsiveness matters.

## Icons & local assets

- Desktop `/Applications/SF3comp.app` uses the local git-ignored custom icon at `fork/icon/custom.png`; `fork/icon/icon.svg` is only the public fallback. Never ship a rebuild without verifying `AppIcon.icns` is present and non-empty.
- iOS `SF3Pad` uses its local git-ignored custom icon at `fork/ios/SF3Pad/Assets.xcassets/AppIcon.appiconset/AppIcon.png`; never overwrite an existing custom icon with the SVG fallback.

## Devices & workflow

- Weekly 7-day iOS refresh should work over Wi-Fi with zero arguments (`fork/ios/install.sh` reads `SF3PAD_DEVICE` from git-ignored `fork/ios/Local.xcconfig`).
- Use the already-installed `iPhone 17` Simulator for simulator checks instead of downloading or booting newer models.
- Keep all personal device names, Apple Team IDs, bundle IDs, local paths, and ROM files out of tracked files and PR descriptions.
