// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 qQueproHD. Exact RetroArch flat/arcade (landscape-6) geometry & hit-testing model.

import CoreGraphics
import Foundation

/// Exact cps3recomp::Button bit positions (matching fork/remote_pad.h).
struct ArcadeButton: OptionSet {
    let rawValue: UInt16

    static let right  = ArcadeButton(rawValue: 1 << 0)
    static let left   = ArcadeButton(rawValue: 1 << 1)
    static let down   = ArcadeButton(rawValue: 1 << 2)
    static let up     = ArcadeButton(rawValue: 1 << 3)
    static let lp     = ArcadeButton(rawValue: 1 << 4) // Y
    static let mp     = ArcadeButton(rawValue: 1 << 5) // X
    static let hp     = ArcadeButton(rawValue: 1 << 6) // L
    static let lk     = ArcadeButton(rawValue: 1 << 7) // B
    static let mk     = ArcadeButton(rawValue: 1 << 8) // A
    static let hk     = ArcadeButton(rawValue: 1 << 9) // R
    static let start  = ArcadeButton(rawValue: 1 << 10)
    static let coin   = ArcadeButton(rawValue: 1 << 11)
}

enum HitboxShape {
    case radial
    case rect
}

enum OverlayVisualKind {
    case none // Invisible diagonal or combo hitbox
    case dpadLeft
    case dpadRight
    case dpadUp
    case dpadDown
    case face(retroLabel: String, arcadeLabel: String)
    case start
    case coin
    case topSlot
    case topMenu
    case topSettings
}

enum TopBarAction: Equatable {
    case none
    case toggleSlot
    case toggleMenu
    case openSettings
}

struct OverlayDescriptor {
    let id: Int
    let x: CGFloat
    let y: CGFloat
    let shape: HitboxShape
    let rangeX: CGFloat
    let rangeY: CGFloat
    let buttons: ArcadeButton
    let visual: OverlayVisualKind
    let topAction: TopBarAction
    let rangeMod: CGFloat
    let alphaMod: CGFloat
}

enum LabelStyle: String, CaseIterable, Identifiable {
    case retro = "Y X L / B A R"
    case arcade = "LP MP HP / LK MK HK"
    var id: String { rawValue }
}

enum HapticLevel: String, CaseIterable, Identifiable {
    case off = "Off"
    case light = "Light"
    case medium = "Medium"
    var id: String { rawValue }
}

/// Persistent user preferences for the gamepad UI.
final class PadPreferences: ObservableObject {
    @Published var labelStyle: LabelStyle {
        didSet { UserDefaults.standard.set(labelStyle.rawValue, forKey: Keys.labelStyle) }
    }
    @Published var hapticLevel: HapticLevel {
        didSet { UserDefaults.standard.set(hapticLevel.rawValue, forKey: Keys.hapticLevel) }
    }
    @Published var overlayScale: Double {
        didSet { UserDefaults.standard.set(overlayScale, forKey: Keys.overlayScale) }
    }
    @Published var baseOpacity: Double {
        didSet { UserDefaults.standard.set(baseOpacity, forKey: Keys.baseOpacity) }
    }
    @Published var respectSafeArea: Bool {
        didSet { UserDefaults.standard.set(respectSafeArea, forKey: Keys.respectSafeArea) }
    }
    @Published var showHitboxes: Bool {
        didSet { UserDefaults.standard.set(showHitboxes, forKey: Keys.showHitboxes) }
    }
    @Published var manualHost: String {
        didSet { UserDefaults.standard.set(manualHost, forKey: Keys.manualHost) }
    }
    @Published var manualPort: Int {
        didSet { UserDefaults.standard.set(manualPort, forKey: Keys.manualPort) }
    }
    @Published var playerSlot: UInt8 {
        didSet { UserDefaults.standard.set(Int(playerSlot), forKey: Keys.playerSlot) }
    }

    private enum Keys {
        static let labelStyle = "sf3pad.labelStyle"
        static let hapticLevel = "sf3pad.hapticLevel"
        static let overlayScale = "sf3pad.overlayScale"
        static let baseOpacity = "sf3pad.baseOpacity"
        static let respectSafeArea = "sf3pad.respectSafeArea"
        static let showHitboxes = "sf3pad.showHitboxes"
        static let manualHost = "sf3pad.manualHost"
        static let manualPort = "sf3pad.manualPort"
        static let playerSlot = "sf3pad.playerSlot"
    }

    init() {
        let d = UserDefaults.standard
        labelStyle = LabelStyle(rawValue: d.string(forKey: Keys.labelStyle) ?? "") ?? .retro
        hapticLevel = HapticLevel(rawValue: d.string(forKey: Keys.hapticLevel) ?? "") ?? .light
        overlayScale = d.object(forKey: Keys.overlayScale) as? Double ?? 1.0
        baseOpacity = d.object(forKey: Keys.baseOpacity) as? Double ?? 0.70
        respectSafeArea = d.object(forKey: Keys.respectSafeArea) as? Bool ?? true
        showHitboxes = d.object(forKey: Keys.showHitboxes) as? Bool ?? false
        manualHost = d.string(forKey: Keys.manualHost) ?? ""
        let storedPort = d.integer(forKey: Keys.manualPort)
        manualPort = storedPort > 0 && storedPort <= 65535 ? storedPort : 38383
        let storedSlot = d.integer(forKey: Keys.playerSlot)
        playerSlot = storedSlot == 1 ? 1 : 0
    }

    func resetLayoutDefaults() {
        overlayScale = 1.0
        baseOpacity = 0.70
        respectSafeArea = true
    }
}

/// Resolved geometry for a single descriptor inside a concrete view coordinate space.
struct ResolvedDescriptor {
    let descriptor: OverlayDescriptor
    let center: CGPoint
    let radiusX: CGFloat
    let radiusY: CGFloat

    func contains(_ point: CGPoint, expanded: Bool) -> Bool {
        let mult: CGFloat = expanded ? descriptor.rangeMod : 1.0
        let rx = radiusX * mult
        let ry = radiusY * mult
        guard rx > 0, ry > 0 else { return false }
        let dx = point.x - center.x
        let dy = point.y - center.y
        switch descriptor.shape {
        case .radial:
            let nx = dx / rx
            let ny = dy / ry
            return (nx * nx + ny * ny) <= 1.0
        case .rect:
            return abs(dx) <= rx && abs(dy) <= ry
        }
    }
}

/// Exact implementation of RetroArch's flat/arcade (overlay6 / landscape-6) layout and touch engine.
enum RetroArchFlatArcade {
    static let authoredAspect: CGFloat = 16.0 / 9.0
    static let defaultRangeMod: CGFloat = 1.5
    static let defaultAlphaMod: CGFloat = 2.0

    /// Exact normalized descriptors from gamepads/flat/arcade.cfg overlay6 (landscape-6),
    /// with the top bar adapted to SF3comp's 3 controls (P1/P2, Menu, Settings).
    static let descriptors: [OverlayDescriptor] = {
        func d(
            _ id: Int,
            _ x: CGFloat, _ y: CGFloat,
            _ shape: HitboxShape,
            _ rx: CGFloat, _ ry: CGFloat,
            _ buttons: ArcadeButton = [],
            _ visual: OverlayVisualKind = .none,
            topAction: TopBarAction = .none,
            rangeMod: CGFloat = defaultRangeMod
        ) -> OverlayDescriptor {
            OverlayDescriptor(
                id: id,
                x: x, y: y,
                shape: shape,
                rangeX: rx, rangeY: ry,
                buttons: buttons,
                visual: visual,
                topAction: topAction,
                rangeMod: rangeMod,
                alphaMod: defaultAlphaMod
            )
        }

        return [
            // D-pad cardinals (desc0..3) — geometry anchors for rendering & unified 8-way polar D-pad hit-testing
            d(0, 0.07188, 0.77778, .radial, 0.05364, 0.08148, .left,  .dpadLeft),
            d(1, 0.19896, 0.77778, .radial, 0.05364, 0.08148, .right, .dpadRight),
            d(2, 0.13542, 0.66481, .radial, 0.04583, 0.09537, .up,    .dpadUp),
            d(3, 0.13542, 0.89074, .radial, 0.04583, 0.09537, .down,  .dpadDown),

            // 6-button arcade cluster (desc8..13)
            d(8,  0.69792, 0.70000, .radial, 0.05000, 0.08889, .lp, .face(retroLabel: "Y", arcadeLabel: "LP")),
            d(9,  0.78750, 0.60926, .radial, 0.05000, 0.08889, .mp, .face(retroLabel: "X", arcadeLabel: "MP")),
            d(10, 0.88542, 0.55926, .radial, 0.05000, 0.08889, .hp, .face(retroLabel: "L", arcadeLabel: "HP")),
            d(11, 0.75000, 0.89074, .radial, 0.05000, 0.08889, .lk, .face(retroLabel: "B", arcadeLabel: "LK")),
            d(12, 0.83958, 0.80000, .radial, 0.05000, 0.08889, .mk, .face(retroLabel: "A", arcadeLabel: "MK")),
            d(13, 0.93750, 0.75000, .radial, 0.05000, 0.08889, .hk, .face(retroLabel: "R", arcadeLabel: "HK")),

            // Start & Coin (desc14..15)
            d(14, 0.93958, 0.30741, .radial, 0.041666667, 0.074074074, .start, .start),
            d(15, 0.06250, 0.30741, .radial, 0.041666667, 0.074074074, .coin,  .coin),

            // Top bar adapted for SF3comp (release-inside triggers, rangeMod = 1.0)
            d(16, 0.359375, 0.08889, .radial, 0.02604, 0.046296, [], .topSlot,     topAction: .toggleSlot,   rangeMod: 1.0),
            d(17, 0.500000, 0.08889, .radial, 0.02604, 0.046296, [], .topMenu,     topAction: .toggleMenu,   rangeMod: 1.0),
            d(18, 0.640625, 0.08889, .radial, 0.02604, 0.046296, [], .topSettings, topAction: .openSettings, rangeMod: 1.0),

            // 14 invisible face-button combo hitboxes (desc20..33 in arcade.cfg)
            // LP + MP (EX punch)
            d(20, 0.73646, 0.63513, .radial, 0.01667, 0.02963, [.lp, .mp]),
            d(21, 0.74896, 0.67413, .radial, 0.01667, 0.02963, [.lp, .mp]),
            // MP + HP (EX punch)
            d(22, 0.83302, 0.56298, .radial, 0.01667, 0.02963, [.mp, .hp]),
            d(23, 0.83990, 0.60554, .radial, 0.01667, 0.02963, [.mp, .hp]),
            // LK + MK (EX kick)
            d(24, 0.78854, 0.82587, .radial, 0.01667, 0.02963, [.lk, .mk]),
            d(25, 0.80104, 0.86487, .radial, 0.01667, 0.02963, [.lk, .mk]),
            // MK + HK (EX kick)
            d(26, 0.88510, 0.75372, .radial, 0.01667, 0.02963, [.mk, .hk]),
            d(27, 0.89198, 0.79628, .radial, 0.01667, 0.02963, [.mk, .hk]),
            // LP + LK (Throw)
            d(28, 0.71459, 0.80346, .radial, 0.02083, 0.03704, [.lp, .lk]),
            d(29, 0.73334, 0.78728, .radial, 0.02083, 0.03704, [.lp, .lk]),
            // MP + MK (Universal Overhead)
            d(30, 0.80312, 0.71362, .radial, 0.02083, 0.03704, [.mp, .mk]),
            d(31, 0.82396, 0.69564, .radial, 0.02083, 0.03704, [.mp, .mk]),
            // HP + HK (Personal Action / Taunt)
            d(32, 0.90104, 0.66362, .radial, 0.02083, 0.03704, [.hp, .hk]),
            d(33, 0.92188, 0.64564, .radial, 0.02083, 0.03704, [.hp, .hk]),
        ]
    }()

    /// Resolves all descriptors into view coordinates using RetroArch's exact `input_overlay_auto_scale`
    /// math (`x_scale = ol_ar / disp_ar`, `auto_x_separation = ON`, `auto_y_separation = OFF`).
    static func resolve(in rect: CGRect, userScale: CGFloat = 1.0) -> [ResolvedDescriptor] {
        guard rect.width > 1, rect.height > 1 else { return [] }
        let dispAR = rect.width / rect.height
        let scale = max(0.5, min(1.05, userScale))

        let xScale: CGFloat
        let yScale: CGFloat
        if dispAR > authoredAspect {
            xScale = (authoredAspect / dispAR) * scale
            yScale = scale
        } else {
            xScale = scale
            yScale = (dispAR / authoredAspect) * scale
        }

        // Exact auto_x_separation formula from RetroArch input/input_driver.c:
        // Left half anchors to x=0, right half anchors to x=1, center stays at x=0.5.
        let xSeparation = ((1.0 / xScale) - 1.0) * 0.5
        let modW = xScale
        let modH = yScale
        let modX = (1.0 - modW) * 0.5
        let modY = (1.0 - modH) * 0.5

        return descriptors.map { desc in
            let xShift: CGFloat
            if desc.x < 0.4999 {
                xShift = desc.x - xSeparation
            } else if desc.x > 0.5001 {
                xShift = desc.x + xSeparation
            } else {
                xShift = desc.x
            }
            let normX = modX + xShift * modW
            let normY = modY + desc.y * modH
            let cx = rect.minX + normX * rect.width
            let cy = rect.minY + normY * rect.height
            let rx = desc.rangeX * modW * rect.width
            let ry = desc.rangeY * modH * rect.height
            return ResolvedDescriptor(
                descriptor: desc,
                center: CGPoint(x: cx, y: cy),
                radiusX: rx,
                radiusY: ry
            )
        }
    }
}

/// 8-way D-pad direction for polar hit-testing with angular hysteresis.
enum DpadDirection: Int, CaseIterable {
    case right = 0      // 0°
    case downRight = 1  // 45°
    case down = 2       // 90°
    case downLeft = 3   // 135°
    case left = 4       // 180°
    case upLeft = 5     // -135° (225°)
    case up = 6         // -90° (270°)
    case upRight = 7    // -45° (315°)

    var centerDegrees: CGFloat {
        CGFloat(rawValue) * 45.0
    }

    var isCardinal: Bool {
        rawValue % 2 == 0
    }

    var buttons: ArcadeButton {
        switch self {
        case .right:     return .right
        case .downRight: return [.right, .down]
        case .down:      return .down
        case .downLeft:  return [.left, .down]
        case .left:      return .left
        case .upLeft:    return [.left, .up]
        case .up:        return .up
        case .upRight:   return [.right, .up]
        }
    }
}

/// Unified polar 8-way D-pad zone derived from the resolved cardinal cross anchors.
/// Eliminates corner dead zones inside the drawn arms, opposite-direction bleed across the center,
/// and boundary jitter when holding a cardinal (e.g. Back to block) or diagonal (Down-Back).
struct DpadGeometry {
    let center: CGPoint
    let radiusX: CGFloat
    let radiusY: CGFloat

    static let activateRadius: CGFloat = 1.40
    static let holdRadius: CGFloat = 2.50
    static let engageDeadzone: CGFloat = 0.18
    static let releaseDeadzone: CGFloat = 0.12
    static let cardinalHalfDeg: CGFloat = 24.0
    static let diagonalHalfDeg: CGFloat = 21.0
    static let angularHysteresisDeg: CGFloat = 5.0

    init?(resolved: [ResolvedDescriptor]) {
        guard
            let left = resolved.first(where: { if case .dpadLeft = $0.descriptor.visual { return true }; return false }),
            let right = resolved.first(where: { if case .dpadRight = $0.descriptor.visual { return true }; return false }),
            let up = resolved.first(where: { if case .dpadUp = $0.descriptor.visual { return true }; return false }),
            let down = resolved.first(where: { if case .dpadDown = $0.descriptor.visual { return true }; return false })
        else { return nil }

        let cx = (left.center.x + right.center.x) * 0.5
        let cy = (up.center.y + down.center.y) * 0.5
        let rx = (right.center.x + right.radiusX) - cx
        let ry = (down.center.y + down.radiusY) - cy
        guard rx > 1, ry > 1 else { return nil }
        self.center = CGPoint(x: cx, y: cy)
        self.radiusX = rx
        self.radiusY = ry
    }

    func normalizedOffset(for point: CGPoint) -> (nx: CGFloat, ny: CGFloat, dist: CGFloat) {
        let nx = (point.x - center.x) / radiusX
        let ny = (point.y - center.y) / radiusY
        return (nx, ny, hypot(nx, ny))
    }

    func containsForActivation(_ point: CGPoint) -> Bool {
        normalizedOffset(for: point).dist <= Self.activateRadius
    }

    func containsWhileHeld(_ point: CGPoint) -> Bool {
        normalizedOffset(for: point).dist <= Self.holdRadius
    }

    func direction(for point: CGPoint, previous: DpadDirection?) -> DpadDirection? {
        let (nx, ny, dist) = normalizedOffset(for: point)
        let minDist = (previous != nil) ? Self.releaseDeadzone : Self.engageDeadzone
        guard dist >= minDist else { return nil }

        var deg = atan2(ny, nx) * (180.0 / .pi)
        if deg < 0 { deg += 360.0 }

        if let prev = previous {
            let halfWidth = prev.isCardinal ? Self.cardinalHalfDeg : Self.diagonalHalfDeg
            let diff = Self.shortestAngleDiff(deg, prev.centerDegrees)
            if abs(diff) <= halfWidth + Self.angularHysteresisDeg {
                return prev
            }
        }

        // Map angle into nominal 8-way sectors (48° cardinals, 42° diagonals).
        for dir in DpadDirection.allCases {
            let halfWidth = dir.isCardinal ? Self.cardinalHalfDeg : Self.diagonalHalfDeg
            if abs(Self.shortestAngleDiff(deg, dir.centerDegrees)) <= halfWidth {
                return dir
            }
        }
        return .right
    }

    private static func shortestAngleDiff(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
        var d = (a - b).truncatingRemainder(dividingBy: 360.0)
        if d > 180.0 { d -= 360.0 }
        if d < -180.0 { d += 360.0 }
        return d
    }
}

/// Tracks active multi-touch fingers with unified polar 8-way D-pad hit-testing (angular hysteresis,
/// zero corner dead zones, and guaranteed SOCD-safe output), per-finger `range_mod = 1.5` hysteresis
/// for face/combo buttons, and RetroArch-style release-inside-hitbox handling for top-bar controls.
final class OverlayTouchEngine {
    private var resolved: [ResolvedDescriptor] = []
    private(set) var dpadGeometry: DpadGeometry?
    private var activeTouchLocations: [ObjectIdentifier: CGPoint] = [:]
    private var fingerHitIds: [ObjectIdentifier: Set<Int>] = [:]
    private var dpadClaimedTouches = Set<ObjectIdentifier>()
    private var dpadTouchDirection: [ObjectIdentifier: DpadDirection] = [:]
    private var pendingTopAction: [ObjectIdentifier: TopBarAction] = [:]

    private(set) var currentButtons: ArcadeButton = []
    private(set) var activeTopActions: Set<TopBarAction> = []
    private(set) var activeHitDescriptorIds: Set<Int> = []

    var resolvedDescriptors: [ResolvedDescriptor] { resolved }

    func updateLayout(rect: CGRect, userScale: CGFloat) {
        resolved = RetroArchFlatArcade.resolve(in: rect, userScale: userScale)
        dpadGeometry = DpadGeometry(resolved: resolved)
        recomputeState()
    }

    func updateTouches(active: [(ObjectIdentifier, CGPoint)], ended: [(ObjectIdentifier, CGPoint)], cancelled: [ObjectIdentifier]) -> [TopBarAction] {
        var triggeredActions: [TopBarAction] = []

        for id in cancelled {
            activeTouchLocations.removeValue(forKey: id)
            fingerHitIds.removeValue(forKey: id)
            dpadClaimedTouches.remove(id)
            dpadTouchDirection.removeValue(forKey: id)
            pendingTopAction.removeValue(forKey: id)
        }

        for (id, point) in ended {
            if let pending = pendingTopAction.removeValue(forKey: id) {
                // RetroArch release-inside check: fire only if finger lifted while still inside the button.
                if topActionAt(point) == pending {
                    triggeredActions.append(pending)
                }
            }
            activeTouchLocations.removeValue(forKey: id)
            fingerHitIds.removeValue(forKey: id)
            dpadClaimedTouches.remove(id)
            dpadTouchDirection.removeValue(forKey: id)
        }

        // Update active fingers
        var seen = Set<ObjectIdentifier>()
        for (id, point) in active {
            seen.insert(id)
            let isNew = activeTouchLocations[id] == nil
            activeTouchLocations[id] = point
            if isNew {
                let top = topActionAt(point)
                if top != .none {
                    pendingTopAction[id] = top
                }
            } else if let pending = pendingTopAction[id] {
                // Cancel pending top action if finger slid outside (matching RetroArch menu_toggle behavior).
                if topActionAt(point) != pending {
                    pendingTopAction.removeValue(forKey: id)
                }
            }
        }

        // Prune any orphaned touches no longer in active set
        for id in Array(activeTouchLocations.keys) where !seen.contains(id) {
            activeTouchLocations.removeValue(forKey: id)
            fingerHitIds.removeValue(forKey: id)
            dpadClaimedTouches.remove(id)
            dpadTouchDirection.removeValue(forKey: id)
            pendingTopAction.removeValue(forKey: id)
        }

        recomputeState()
        return triggeredActions
    }

    func resetAll() {
        activeTouchLocations.removeAll()
        fingerHitIds.removeAll()
        dpadClaimedTouches.removeAll()
        dpadTouchDirection.removeAll()
        pendingTopAction.removeAll()
        currentButtons = []
        activeTopActions.removeAll()
        activeHitDescriptorIds.removeAll()
    }

    private static func isDpadDescriptor(_ desc: OverlayDescriptor) -> Bool {
        switch desc.visual {
        case .dpadLeft, .dpadRight, .dpadUp, .dpadDown:
            return true
        default:
            return false
        }
    }

    private func topActionAt(_ point: CGPoint) -> TopBarAction {
        for item in resolved where item.descriptor.topAction != .none {
            if item.contains(point, expanded: false) {
                return item.descriptor.topAction
            }
        }
        return .none
    }

    private func recomputeState() {
        var combinedButtons: ArcadeButton = []
        var hitIds = Set<Int>()
        var topPressed = Set<TopBarAction>()

        for (id, point) in activeTouchLocations {
            // 1. Touch claimed by the unified 8-way D-pad
            if dpadClaimedTouches.contains(id), let dpad = dpadGeometry {
                if dpad.containsWhileHeld(point) {
                    let nextDir = dpad.direction(for: point, previous: dpadTouchDirection[id])
                    if let dir = nextDir {
                        dpadTouchDirection[id] = dir
                        combinedButtons.formUnion(dir.buttons)
                    } else {
                        dpadTouchDirection.removeValue(forKey: id)
                    }
                    fingerHitIds[id] = []
                    continue
                } else {
                    dpadClaimedTouches.remove(id)
                    dpadTouchDirection.removeValue(forKey: id)
                }
            }

            let previousHits = fingerHitIds[id] ?? []
            var nextHits = Set<Int>()

            for item in resolved {
                let desc = item.descriptor
                if Self.isDpadDescriptor(desc) {
                    continue
                }
                if desc.topAction != .none {
                    if pendingTopAction[id] == desc.topAction && item.contains(point, expanded: false) {
                        topPressed.insert(desc.topAction)
                        nextHits.insert(desc.id)
                        hitIds.insert(desc.id)
                    }
                    continue
                }
                let wasHit = previousHits.contains(desc.id)
                if item.contains(point, expanded: wasHit) {
                    nextHits.insert(desc.id)
                    hitIds.insert(desc.id)
                    combinedButtons.formUnion(desc.buttons)
                }
            }

            // If an unclaimed touch is inside the D-pad (and isn't hitting any other button), claim it.
            if nextHits.isEmpty, pendingTopAction[id] == nil, let dpad = dpadGeometry, dpad.containsForActivation(point) {
                dpadClaimedTouches.insert(id)
                if let dir = dpad.direction(for: point, previous: nil) {
                    dpadTouchDirection[id] = dir
                    combinedButtons.formUnion(dir.buttons)
                }
            }

            fingerHitIds[id] = nextHits
        }

        // Neutral SOCD cleanup across all touches: never emit simultaneous opposite directions.
        if combinedButtons.contains([.left, .right]) {
            combinedButtons.subtract([.left, .right])
        }
        if combinedButtons.contains([.up, .down]) {
            combinedButtons.subtract([.up, .down])
        }

        currentButtons = combinedButtons
        activeTopActions = topPressed
        activeHitDescriptorIds = hitIds
    }
}
