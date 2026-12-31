// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 qQueproHD. Deterministic unit tests for fork/ios/SF3Pad/OverlayModel.swift.

import CoreGraphics
import Foundation

final class TouchToken {}

@main
struct OverlayModelTests {
    static var failures = 0

    static func expect(_ cond: Bool, _ msg: String, line: Int = #line) {
        if !cond {
            FileHandle.standardError.write(Data("FAIL test_overlay_model.swift:\(line): \(msg)\n".utf8))
            failures += 1
        }
    }

    static func pointOnDpad(_ dpad: DpadGeometry, degrees: CGFloat, radiusFrac: CGFloat) -> CGPoint {
        let rad = degrees * .pi / 180.0
        return CGPoint(
            x: dpad.center.x + cos(rad) * dpad.radiusX * radiusFrac,
            y: dpad.center.y + sin(rad) * dpad.radiusY * radiusFrac
        )
    }

    static func testBitmaskParity() {
        expect(ArcadeButton.right.rawValue == (1 << 0), "right bit")
        expect(ArcadeButton.left.rawValue == (1 << 1), "left bit")
        expect(ArcadeButton.down.rawValue == (1 << 2), "down bit")
        expect(ArcadeButton.up.rawValue == (1 << 3), "up bit")
        expect(ArcadeButton.lp.rawValue == (1 << 4), "lp bit")
        expect(ArcadeButton.mp.rawValue == (1 << 5), "mp bit")
        expect(ArcadeButton.hp.rawValue == (1 << 6), "hp bit")
        expect(ArcadeButton.lk.rawValue == (1 << 7), "lk bit")
        expect(ArcadeButton.mk.rawValue == (1 << 8), "mk bit")
        expect(ArcadeButton.hk.rawValue == (1 << 9), "hk bit")
        expect(ArcadeButton.start.rawValue == (1 << 10), "start bit")
        expect(ArcadeButton.coin.rawValue == (1 << 11), "coin bit")
    }

    static func testLayoutResolutionAcrossViewports() {
        let viewports = [
            CGRect(x: 0, y: 0, width: 844, height: 390), // iPhone 12 landscape
            CGRect(x: 0, y: 0, width: 874, height: 402), // iPhone 17 landscape
            CGRect(x: 0, y: 0, width: 800, height: 450), // 16:9
        ]
        for rect in viewports {
            let resolved = RetroArchFlatArcade.resolve(in: rect, userScale: 1.0)
            expect(resolved.count == RetroArchFlatArcade.descriptors.count, "descriptor count for \(rect.size)")
            for item in resolved {
                expect(item.center.x.isFinite && item.center.y.isFinite, "finite center")
                expect(item.radiusX > 0 && item.radiusY > 0, "positive radius")
            }
            expect(DpadGeometry(resolved: resolved) != nil, "dpad geometry resolved for \(rect.size)")
        }
    }

    static func testDpadZeroDeadZonesAndNoConflicts() {
        let engine = OverlayTouchEngine()
        engine.updateLayout(rect: CGRect(x: 0, y: 0, width: 844, height: 390), userScale: 1.0)
        guard let dpad = engine.dpadGeometry else {
            expect(false, "missing dpadGeometry")
            return
        }

        var seenDirs = Set<DpadDirection>()
        for r in [CGFloat(0.25), 0.60, 1.00, 1.35] {
            for degInt in 0..<360 {
                let pt = pointOnDpad(dpad, degrees: CGFloat(degInt), radiusFrac: r)
                expect(dpad.containsForActivation(pt), "activation at r=\(r), deg=\(degInt)")
                guard let dir = dpad.direction(for: pt, previous: nil) else {
                    expect(false, "dead zone at r=\(r), deg=\(degInt)")
                    continue
                }
                seenDirs.insert(dir)
                let b = dir.buttons
                expect(!b.isEmpty, "non-empty buttons")
                expect(!b.contains([.left, .right]), "never left+right")
                expect(!b.contains([.up, .down]), "never up+down")
            }
        }
        expect(seenDirs.count == 8, "all 8 directions reachable (got \(seenDirs.count))")
    }

    static func testBackHoldHysteresisAndBezelCapture() {
        let engine = OverlayTouchEngine()
        engine.updateLayout(rect: CGRect(x: 0, y: 0, width: 844, height: 390), userScale: 1.0)
        guard let dpad = engine.dpadGeometry else {
            expect(false, "missing dpadGeometry")
            return
        }

        let finger = TouchToken()
        let fid = ObjectIdentifier(finger)

        // Start holding Back (Left = 180°).
        _ = engine.updateTouches(active: [(fid, pointOnDpad(dpad, degrees: 180, radiusFrac: 0.9))], ended: [], cancelled: [])
        expect(engine.currentButtons == .left, "initial hold left")

        // Slight drift past nominal 24° cardinal edge (26° off 180° -> 154°) must stick via 5° angular hysteresis.
        _ = engine.updateTouches(active: [(fid, pointOnDpad(dpad, degrees: 154, radiusFrac: 0.9))], ended: [], cancelled: [])
        expect(engine.currentButtons == .left, "back-hold hysteresis resists diagonal jitter")

        // Dragging out onto the phone bezel (dist = 2.2 <= holdRadius 2.5) keeps Back held.
        _ = engine.updateTouches(active: [(fid, pointOnDpad(dpad, degrees: 180, radiusFrac: 2.2))], ended: [], cancelled: [])
        expect(engine.currentButtons == .left, "bezel hold keeps left active")

        // Dragging far beyond holdRadius (2.7 > 2.5) releases cleanly.
        _ = engine.updateTouches(active: [(fid, pointOnDpad(dpad, degrees: 180, radiusFrac: 2.7))], ended: [], cancelled: [])
        expect(engine.currentButtons.isEmpty, "drag beyond holdRadius releases")
    }

    static func testQuarterCircleForwardSweep() {
        let engine = OverlayTouchEngine()
        engine.updateLayout(rect: CGRect(x: 0, y: 0, width: 844, height: 390), userScale: 1.0)
        guard let dpad = engine.dpadGeometry else {
            expect(false, "missing dpadGeometry")
            return
        }

        let finger = TouchToken()
        let fid = ObjectIdentifier(finger)
        var stages: [ArcadeButton] = []

        // Sweep from Down (90°) through Down-Right (45°) to Right (0°).
        for deg in stride(from: 90, through: 0, by: -5) {
            let pt = pointOnDpad(dpad, degrees: CGFloat(deg), radiusFrac: 0.95)
            _ = engine.updateTouches(active: [(fid, pt)], ended: [], cancelled: [])
            expect(!engine.currentButtons.isEmpty, "no neutral drop during QCF at \(deg)°")
            expect(!engine.currentButtons.contains([.left, .right]), "no L+R during QCF")
            if stages.last != engine.currentButtons {
                stages.append(engine.currentButtons)
            }
        }
        expect(stages == [.down, [.down, .right], .right], "QCF sequence expected [down, down+right, right], got \(stages)")
    }

    static func testMultiTouchNeutralSOCD() {
        let engine = OverlayTouchEngine()
        engine.updateLayout(rect: CGRect(x: 0, y: 0, width: 844, height: 390), userScale: 1.0)
        guard let dpad = engine.dpadGeometry else {
            expect(false, "missing dpadGeometry")
            return
        }

        let f1 = TouchToken()
        let f2 = TouchToken()
        _ = engine.updateTouches(
            active: [
                (ObjectIdentifier(f1), pointOnDpad(dpad, degrees: 180, radiusFrac: 0.9)),
                (ObjectIdentifier(f2), pointOnDpad(dpad, degrees: 0, radiusFrac: 0.9)),
            ],
            ended: [],
            cancelled: []
        )
        expect(!engine.currentButtons.contains([.left, .right]), "SOCD blocks simultaneous left+right")
        expect(engine.currentButtons.isEmpty, "neutral SOCD cancels opposing left+right")
    }

    static func testFaceButtonRangeModAndComboZone() {
        let engine = OverlayTouchEngine()
        engine.updateLayout(rect: CGRect(x: 0, y: 0, width: 844, height: 390), userScale: 1.0)
        guard let lp = engine.resolvedDescriptors.first(where: { $0.descriptor.id == 8 }),
              let throwCombo = engine.resolvedDescriptors.first(where: { $0.descriptor.id == 28 }) else {
            expect(false, "missing LP or throw descriptor")
            return
        }

        let finger = TouchToken()
        let fid = ObjectIdentifier(finger)
        // Outer point at 1.35x radius (left of LP, away from MP/LK combo zones).
        let outerPt = CGPoint(x: lp.center.x - lp.radiusX * 1.35, y: lp.center.y)

        // Fresh tap outside 1.0x radius must not activate LP.
        _ = engine.updateTouches(active: [(fid, outerPt)], ended: [], cancelled: [])
        expect(!engine.currentButtons.contains(.lp), "fresh tap at 1.35x does not activate LP")
        _ = engine.updateTouches(active: [], ended: [(fid, outerPt)], cancelled: [])

        // Press inside LP, then slide out to 1.35x -> stays held via range_mod = 1.5.
        _ = engine.updateTouches(active: [(fid, lp.center)], ended: [], cancelled: [])
        expect(engine.currentButtons.contains(.lp), "center tap activates LP")
        _ = engine.updateTouches(active: [(fid, outerPt)], ended: [], cancelled: [])
        expect(engine.currentButtons.contains(.lp), "range_mod keeps LP held at 1.35x")
        _ = engine.updateTouches(active: [], ended: [(fid, outerPt)], cancelled: [])

        // Throw combo zone (id 28) emits LP + LK together.
        _ = engine.updateTouches(active: [(fid, throwCombo.center)], ended: [], cancelled: [])
        expect(engine.currentButtons.contains([.lp, .lk]), "throw combo zone emits LP+LK")
    }

    static func testTopBarReleaseInsideOnly() {
        let engine = OverlayTouchEngine()
        engine.updateLayout(rect: CGRect(x: 0, y: 0, width: 844, height: 390), userScale: 1.0)
        guard let menu = engine.resolvedDescriptors.first(where: { $0.descriptor.topAction == .toggleMenu }) else {
            expect(false, "missing topMenu descriptor")
            return
        }

        let f1 = TouchToken()
        let id1 = ObjectIdentifier(f1)
        _ = engine.updateTouches(active: [(id1, menu.center)], ended: [], cancelled: [])
        expect(engine.activeTopActions.contains(.toggleMenu), "topMenu highlighted while pressed")
        let fired = engine.updateTouches(active: [], ended: [(id1, menu.center)], cancelled: [])
        expect(fired == [.toggleMenu], "release inside triggers toggleMenu")

        // Slide outside before release -> must cancel.
        let f2 = TouchToken()
        let id2 = ObjectIdentifier(f2)
        let outside = CGPoint(x: menu.center.x, y: menu.center.y + menu.radiusY * 4.0)
        _ = engine.updateTouches(active: [(id2, menu.center)], ended: [], cancelled: [])
        _ = engine.updateTouches(active: [(id2, outside)], ended: [], cancelled: [])
        let cancelled = engine.updateTouches(active: [], ended: [(id2, outside)], cancelled: [])
        expect(cancelled.isEmpty, "slide outside cancels topMenu trigger")
    }

    static func main() {
        testBitmaskParity()
        testLayoutResolutionAcrossViewports()
        testDpadZeroDeadZonesAndNoConflicts()
        testBackHoldHysteresisAndBezelCapture()
        testQuarterCircleForwardSweep()
        testMultiTouchNeutralSOCD()
        testFaceButtonRangeModAndComboZone()
        testTopBarReleaseInsideOnly()

        if failures != 0 {
            FileHandle.standardError.write(Data("test_overlay_model: \(failures) failure(s)\n".utf8))
            exit(1)
        }
        print("ok: test_overlay_model (8 suites passed)")
    }
}
