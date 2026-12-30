// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 qQueproHD. Zero-latency UIKit multi-touch canvas rendering RetroArch flat/arcade.

import UIKit

final class GamepadCanvasView: UIView {
    let engine = OverlayTouchEngine()
    var preferences: PadPreferences {
        didSet { updateLayoutAndRedraw() }
    }
    var connectionStatus: ConnectionStatus = .searching {
        didSet { setNeedsDisplay() }
    }

    var onButtonsChanged: ((ArcadeButton, ArcadeButton) -> Void)?
    var onTopAction: ((TopBarAction) -> Void)?

    private var trackedTouches: [ObjectIdentifier: UITouch] = [:]

    init(preferences: PadPreferences) {
        self.preferences = preferences
        super.init(frame: .zero)
        backgroundColor = .black
        isOpaque = true
        isMultipleTouchEnabled = true
        isExclusiveTouch = true
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateLayoutAndRedraw()
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        updateLayoutAndRedraw()
    }

    func updateLayoutAndRedraw() {
        let rect = computeOverlayRect()
        engine.updateLayout(rect: rect, userScale: CGFloat(preferences.overlayScale))
        setNeedsDisplay()
    }

    func resetAllTouches() {
        let previous = engine.currentButtons
        trackedTouches.removeAll()
        engine.resetAll()
        if previous != [] {
            onButtonsChanged?([], previous)
        }
        setNeedsDisplay()
    }

    /// Matches RetroArch iOS's default symmetric horizontal safe-area inset around the notch/Dynamic Island,
    /// keeping bottom = 0 (or full edge-to-edge when `respectSafeArea` is off).
    private func computeOverlayRect() -> CGRect {
        guard bounds.width > 1, bounds.height > 1 else { return bounds }
        if !preferences.respectSafeArea {
            return bounds
        }
        let sideInset = max(safeAreaInsets.left, safeAreaInsets.right)
        let topInset = safeAreaInsets.top
        return CGRect(
            x: bounds.minX + sideInset,
            y: bounds.minY + topInset,
            width: max(1, bounds.width - 2 * sideInset),
            height: max(1, bounds.height - topInset)
        )
    }

    // MARK: - Direct UIKit Multi-Touch (0 ms gesture delay)

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            trackedTouches[ObjectIdentifier(t)] = t
        }
        processTouches(ended: [], cancelled: [])
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            trackedTouches[ObjectIdentifier(t)] = t
        }
        processTouches(ended: [], cancelled: [])
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        var ended: [(ObjectIdentifier, CGPoint)] = []
        for t in touches {
            let id = ObjectIdentifier(t)
            trackedTouches.removeValue(forKey: id)
            ended.append((id, t.location(in: self)))
        }
        processTouches(ended: ended, cancelled: [])
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        var cancelled: [ObjectIdentifier] = []
        for t in touches {
            let id = ObjectIdentifier(t)
            trackedTouches.removeValue(forKey: id)
            cancelled.append(id)
        }
        processTouches(ended: [], cancelled: cancelled)
    }

    private func processTouches(ended: [(ObjectIdentifier, CGPoint)], cancelled: [ObjectIdentifier]) {
        let previousButtons = engine.currentButtons
        let previousTop = engine.activeTopActions
        var active: [(ObjectIdentifier, CGPoint)] = []
        active.reserveCapacity(trackedTouches.count)
        for (id, t) in trackedTouches {
            if t.phase == .ended || t.phase == .cancelled {
                trackedTouches.removeValue(forKey: id)
            } else {
                active.append((id, t.location(in: self)))
            }
        }
        let actions = engine.updateTouches(active: active, ended: ended, cancelled: cancelled)
        let nextButtons = engine.currentButtons

        if nextButtons != previousButtons {
            onButtonsChanged?(nextButtons, previousButtons)
        }
        for action in actions {
            onTopAction?(action)
        }
        if nextButtons != previousButtons || engine.activeTopActions != previousTop || preferences.showHitboxes {
            setNeedsDisplay()
        }
    }

    // MARK: - Vector Rendering (Exact RetroArch flat/arcade aesthetic)

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.setFillColor(UIColor.black.cgColor)
        ctx.fill(bounds)

        let resolved = engine.resolvedDescriptors
        guard !resolved.isEmpty else { return }

        let baseAlpha = CGFloat(max(0.15, min(1.0, preferences.baseOpacity)))
        let activeButtons = engine.currentButtons
        let activeTop = engine.activeTopActions

        if preferences.showHitboxes {
            drawDebugHitboxes(ctx: ctx, resolved: resolved)
        }

        // Draw unified sharp-cornered D-pad cross matching RetroArch flat/arcade.
        drawDpadCross(ctx: ctx, resolved: resolved, baseAlpha: baseAlpha, activeButtons: activeButtons)

        // Draw circular buttons (6 face buttons, Start, Coin, and 3 dim top-bar buttons).
        for item in resolved {
            let desc = item.descriptor
            switch desc.visual {
            case .none, .dpadLeft, .dpadRight, .dpadUp, .dpadDown:
                continue
            case let .face(retroLabel, arcadeLabel):
                let pressed = !desc.buttons.isEmpty && activeButtons.isSuperset(of: desc.buttons)
                let alpha = pressed ? min(1.0, baseAlpha * desc.alphaMod) : baseAlpha
                let text = (preferences.labelStyle == .retro) ? retroLabel : arcadeLabel
                drawCircleButton(
                    ctx: ctx,
                    center: item.center,
                    radius: min(item.radiusX, item.radiusY),
                    label: text,
                    fontScale: preferences.labelStyle == .retro ? 1.05 : 0.64,
                    fontWeight: .regular,
                    alpha: alpha,
                    pressed: pressed
                )
            case .start:
                let pressed = activeButtons.contains(.start)
                let alpha = pressed ? min(1.0, baseAlpha * desc.alphaMod) : baseAlpha
                drawCircleButton(
                    ctx: ctx,
                    center: item.center,
                    radius: min(item.radiusX, item.radiusY),
                    label: "START",
                    fontScale: 0.44,
                    fontWeight: .medium,
                    alpha: alpha,
                    pressed: pressed
                )
            case .coin:
                let pressed = activeButtons.contains(.coin)
                let alpha = pressed ? min(1.0, baseAlpha * desc.alphaMod) : baseAlpha
                drawCircleButton(
                    ctx: ctx,
                    center: item.center,
                    radius: min(item.radiusX, item.radiusY),
                    label: "$",
                    fontScale: 1.15,
                    fontWeight: .regular,
                    alpha: alpha,
                    pressed: pressed
                )
            case .topSlot:
                let pressed = activeTop.contains(.toggleSlot)
                let alpha: CGFloat = pressed ? 0.95 : 0.36
                let slotLabel = preferences.playerSlot == 0 ? "P1" : "P2"
                drawCircleButton(
                    ctx: ctx,
                    center: item.center,
                    radius: min(item.radiusX, item.radiusY),
                    label: slotLabel,
                    fontScale: 0.68,
                    fontWeight: .semibold,
                    alpha: alpha,
                    pressed: pressed
                )
            case .topMenu:
                let pressed = activeTop.contains(.toggleMenu)
                let alpha: CGFloat = pressed ? 0.95 : 0.36
                drawMenuButton(ctx: ctx, center: item.center, radius: min(item.radiusX, item.radiusY), alpha: alpha, pressed: pressed)
            case .topSettings:
                let pressed = activeTop.contains(.openSettings)
                let alpha: CGFloat = pressed ? 0.95 : 0.36
                drawStatusSettingsButton(ctx: ctx, center: item.center, radius: min(item.radiusX, item.radiusY), alpha: alpha, pressed: pressed)
            }
        }
    }

    private func drawDpadCross(ctx: CGContext, resolved: [ResolvedDescriptor], baseAlpha: CGFloat, activeButtons: ArcadeButton) {
        guard
            let left = resolved.first(where: { if case .dpadLeft = $0.descriptor.visual { return true }; return false }),
            let right = resolved.first(where: { if case .dpadRight = $0.descriptor.visual { return true }; return false }),
            let up = resolved.first(where: { if case .dpadUp = $0.descriptor.visual { return true }; return false }),
            let down = resolved.first(where: { if case .dpadDown = $0.descriptor.visual { return true }; return false })
        else { return }

        let cx = (left.center.x + right.center.x) * 0.5
        let cy = (up.center.y + down.center.y) * 0.5

        // Exact cross silhouette aligned with RetroArch flat/arcade dpad-*.png bounds
        let leftOuter = left.center.x - left.radiusX
        let rightOuter = right.center.x + right.radiusX
        let topOuter = up.center.y - up.radiusY
        let bottomOuter = down.center.y + down.radiusY
        let armHalfW = up.radiusX * 0.86
        let armHalfH = left.radiusY * 0.86

        let strokeWidth: CGFloat = max(1.75, armHalfW * 0.075)
        let alphaMod = RetroArchFlatArcade.defaultAlphaMod

        let arms: [(ArcadeButton, [CGPoint], [CGPoint], CGRect)] = [
            // Left arm
            (
                .left,
                [
                    CGPoint(x: cx - armHalfW, y: cy - armHalfH),
                    CGPoint(x: leftOuter, y: cy - armHalfH),
                    CGPoint(x: leftOuter, y: cy + armHalfH),
                    CGPoint(x: cx - armHalfW, y: cy + armHalfH),
                ],
                trianglePoints(center: CGPoint(x: (leftOuter + (cx - armHalfW)) * 0.5, y: cy), size: armHalfH * 0.38, direction: .left),
                CGRect(x: leftOuter, y: cy - armHalfH, width: (cx - armHalfW) - leftOuter, height: armHalfH * 2)
            ),
            // Right arm
            (
                .right,
                [
                    CGPoint(x: cx + armHalfW, y: cy - armHalfH),
                    CGPoint(x: rightOuter, y: cy - armHalfH),
                    CGPoint(x: rightOuter, y: cy + armHalfH),
                    CGPoint(x: cx + armHalfW, y: cy + armHalfH),
                ],
                trianglePoints(center: CGPoint(x: (rightOuter + (cx + armHalfW)) * 0.5, y: cy), size: armHalfH * 0.38, direction: .right),
                CGRect(x: cx + armHalfW, y: cy - armHalfH, width: rightOuter - (cx + armHalfW), height: armHalfH * 2)
            ),
            // Up arm
            (
                .up,
                [
                    CGPoint(x: cx - armHalfW, y: cy - armHalfH),
                    CGPoint(x: cx - armHalfW, y: topOuter),
                    CGPoint(x: cx + armHalfW, y: topOuter),
                    CGPoint(x: cx + armHalfW, y: cy - armHalfH),
                ],
                trianglePoints(center: CGPoint(x: cx, y: (topOuter + (cy - armHalfH)) * 0.5), size: armHalfW * 0.38, direction: .up),
                CGRect(x: cx - armHalfW, y: topOuter, width: armHalfW * 2, height: (cy - armHalfH) - topOuter)
            ),
            // Down arm
            (
                .down,
                [
                    CGPoint(x: cx - armHalfW, y: cy + armHalfH),
                    CGPoint(x: cx - armHalfW, y: bottomOuter),
                    CGPoint(x: cx + armHalfW, y: bottomOuter),
                    CGPoint(x: cx + armHalfW, y: cy + armHalfH),
                ],
                trianglePoints(center: CGPoint(x: cx, y: (bottomOuter + (cy + armHalfH)) * 0.5), size: armHalfW * 0.38, direction: .down),
                CGRect(x: cx - armHalfW, y: cy + armHalfH, width: armHalfW * 2, height: bottomOuter - (cy + armHalfH))
            ),
        ]

        ctx.saveGState()
        ctx.setLineCap(.square)
        ctx.setLineJoin(.miter)

        for (button, outline, tri, fillRect) in arms {
            let pressed = activeButtons.contains(button)
            let alpha = pressed ? min(1.0, baseAlpha * alphaMod) : baseAlpha

            if pressed {
                ctx.setFillColor(UIColor(white: 1.0, alpha: 0.14).cgColor)
                ctx.fill(fillRect)
            }

            // Arm 3-sided crisp outline
            ctx.setStrokeColor(UIColor(white: 1.0, alpha: alpha).cgColor)
            ctx.setLineWidth(pressed ? strokeWidth * 1.25 : strokeWidth)
            ctx.beginPath()
            ctx.move(to: outline[0])
            for pt in outline.dropFirst() {
                ctx.addLine(to: pt)
            }
            ctx.strokePath()

            // Filled directional triangle
            ctx.setFillColor(UIColor(white: 1.0, alpha: alpha).cgColor)
            ctx.beginPath()
            ctx.move(to: tri[0])
            ctx.addLine(to: tri[1])
            ctx.addLine(to: tri[2])
            ctx.closePath()
            ctx.fillPath()
        }

        ctx.restoreGState()
    }

    private enum ArrowDir { case left, right, up, down }

    private func trianglePoints(center: CGPoint, size: CGFloat, direction: ArrowDir) -> [CGPoint] {
        switch direction {
        case .left:
            return [
                CGPoint(x: center.x - size, y: center.y),
                CGPoint(x: center.x + size * 0.75, y: center.y - size * 0.85),
                CGPoint(x: center.x + size * 0.75, y: center.y + size * 0.85),
            ]
        case .right:
            return [
                CGPoint(x: center.x + size, y: center.y),
                CGPoint(x: center.x - size * 0.75, y: center.y - size * 0.85),
                CGPoint(x: center.x - size * 0.75, y: center.y + size * 0.85),
            ]
        case .up:
            return [
                CGPoint(x: center.x, y: center.y - size),
                CGPoint(x: center.x - size * 0.85, y: center.y + size * 0.75),
                CGPoint(x: center.x + size * 0.85, y: center.y + size * 0.75),
            ]
        case .down:
            return [
                CGPoint(x: center.x, y: center.y + size),
                CGPoint(x: center.x - size * 0.85, y: center.y - size * 0.75),
                CGPoint(x: center.x + size * 0.85, y: center.y - size * 0.75),
            ]
        }
    }

    private func drawCircleButton(
        ctx: CGContext,
        center: CGPoint,
        radius: CGFloat,
        label: String,
        fontScale: CGFloat,
        fontWeight: UIFont.Weight,
        alpha: CGFloat,
        pressed: Bool
    ) {
        let visualRadius = radius * 0.86
        let strokeWidth: CGFloat = max(1.6, visualRadius * 0.065)
        let circleRect = CGRect(
            x: center.x - visualRadius,
            y: center.y - visualRadius,
            width: visualRadius * 2,
            height: visualRadius * 2
        )

        ctx.saveGState()
        if pressed {
            ctx.setFillColor(UIColor(white: 1.0, alpha: 0.14).cgColor)
            ctx.fillEllipse(in: circleRect)
        }
        ctx.setStrokeColor(UIColor(white: 1.0, alpha: alpha).cgColor)
        ctx.setLineWidth(pressed ? strokeWidth * 1.25 : strokeWidth)
        ctx.strokeEllipse(in: circleRect)

        let fontSize = max(9, visualRadius * fontScale)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize, weight: fontWeight),
            .foregroundColor: UIColor(white: 1.0, alpha: alpha),
        ]
        let str = NSString(string: label)
        let size = str.size(withAttributes: attrs)
        let textOrigin = CGPoint(x: center.x - size.width * 0.5, y: center.y - size.height * 0.5)
        str.draw(at: textOrigin, withAttributes: attrs)
        ctx.restoreGState()
    }

    private func drawMenuButton(ctx: CGContext, center: CGPoint, radius: CGFloat, alpha: CGFloat, pressed: Bool) {
        let r = radius * 0.86
        let strokeWidth = max(1.4, r * 0.085)
        let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)

        ctx.saveGState()
        if pressed {
            ctx.setFillColor(UIColor(white: 1.0, alpha: 0.16).cgColor)
            ctx.fillEllipse(in: rect)
        }
        ctx.setStrokeColor(UIColor(white: 1.0, alpha: alpha).cgColor)
        ctx.setLineWidth(strokeWidth)
        ctx.strokeEllipse(in: rect)

        // 3 clean horizontal menu bars
        let barHalfW = r * 0.44
        let barSpacing = r * 0.28
        ctx.setLineCap(.round)
        ctx.setLineWidth(max(1.5, r * 0.10))
        for offset in [-barSpacing, 0, barSpacing] {
            ctx.move(to: CGPoint(x: center.x - barHalfW, y: center.y + offset))
            ctx.addLine(to: CGPoint(x: center.x + barHalfW, y: center.y + offset))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawStatusSettingsButton(ctx: CGContext, center: CGPoint, radius: CGFloat, alpha: CGFloat, pressed: Bool) {
        let r = radius * 0.86
        let strokeWidth = max(1.4, r * 0.085)
        let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)

        ctx.saveGState()
        if pressed {
            ctx.setFillColor(UIColor(white: 1.0, alpha: 0.16).cgColor)
            ctx.fillEllipse(in: rect)
        }
        ctx.setStrokeColor(UIColor(white: 1.0, alpha: alpha).cgColor)
        ctx.setLineWidth(strokeWidth)
        ctx.strokeEllipse(in: rect)

        // Live connection dot inside the Settings circle
        let dotColor: UIColor
        switch connectionStatus {
        case .connected:
            dotColor = UIColor(red: 0.22, green: 0.88, blue: 0.42, alpha: 0.95)
        case .connecting:
            dotColor = UIColor(red: 1.0, green: 0.76, blue: 0.18, alpha: 0.90)
        case .searching:
            dotColor = UIColor(red: 1.0, green: 0.48, blue: 0.22, alpha: 0.85)
        }
        let dotR = r * 0.34
        let dotRect = CGRect(x: center.x - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2)
        ctx.setFillColor(dotColor.cgColor)
        ctx.fillEllipse(in: dotRect)
        ctx.restoreGState()
    }

    private func drawDebugHitboxes(ctx: CGContext, resolved: [ResolvedDescriptor]) {
        ctx.saveGState()

        // Draw unified polar 8-way D-pad activation zone, deadzone, and sector dividers
        if let dpad = engine.dpadGeometry {
            let actRx = dpad.radiusX * DpadGeometry.activateRadius
            let actRy = dpad.radiusY * DpadGeometry.activateRadius
            let actRect = CGRect(x: dpad.center.x - actRx, y: dpad.center.y - actRy, width: actRx * 2, height: actRy * 2)
            ctx.setStrokeColor(UIColor.systemCyan.withAlphaComponent(0.35).cgColor)
            ctx.setLineWidth(1.2)
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            ctx.strokeEllipse(in: actRect)

            let dzRx = dpad.radiusX * DpadGeometry.engageDeadzone
            let dzRy = dpad.radiusY * DpadGeometry.engageDeadzone
            let dzRect = CGRect(x: dpad.center.x - dzRx, y: dpad.center.y - dzRy, width: dzRx * 2, height: dzRy * 2)
            ctx.strokeEllipse(in: dzRect)

            let sectorAngles: [CGFloat] = [24, 66, 114, 156, 204, 246, 294, 336]
            ctx.setStrokeColor(UIColor.systemCyan.withAlphaComponent(0.25).cgColor)
            ctx.setLineDash(phase: 0, lengths: [])
            for deg in sectorAngles {
                let rad = deg * (.pi / 180.0)
                let start = CGPoint(x: dpad.center.x + cos(rad) * dzRx, y: dpad.center.y + sin(rad) * dzRy)
                let end = CGPoint(x: dpad.center.x + cos(rad) * actRx, y: dpad.center.y + sin(rad) * actRy)
                ctx.move(to: start)
                ctx.addLine(to: end)
            }
            ctx.strokePath()
        }

        let hitIds = engine.activeHitDescriptorIds
        for item in resolved {
            let desc = item.descriptor
            switch desc.visual {
            case .dpadLeft, .dpadRight, .dpadUp, .dpadDown:
                continue
            default:
                break
            }
            let isHit = hitIds.contains(desc.id)
            let isInvisible: Bool
            if case .none = desc.visual { isInvisible = true } else { isInvisible = false }

            let color: UIColor
            if isHit {
                color = UIColor.systemYellow.withAlphaComponent(0.65)
            } else if isInvisible {
                color = UIColor.systemCyan.withAlphaComponent(0.35)
            } else {
                color = UIColor.systemGreen.withAlphaComponent(0.22)
            }

            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(1.2)
            ctx.setLineDash(phase: 0, lengths: isInvisible ? [4, 3] : [])

            let mult: CGFloat = isHit ? desc.rangeMod : 1.0
            let rx = item.radiusX * mult
            let ry = item.radiusY * mult
            let box = CGRect(x: item.center.x - rx, y: item.center.y - ry, width: rx * 2, height: ry * 2)
            switch desc.shape {
            case .radial:
                ctx.strokeEllipse(in: box)
            case .rect:
                ctx.stroke(box)
            }
        }
        ctx.restoreGState()
    }
}
