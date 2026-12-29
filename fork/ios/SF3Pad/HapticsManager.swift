// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 qQueproHD. Low-latency Core Haptics feedback for SF3Pad.

import CoreHaptics
import UIKit

final class HapticsManager {
    private var engine: CHHapticEngine?
    private let lightFallback = UIImpactFeedbackGenerator(style: .light)
    private let mediumFallback = UIImpactFeedbackGenerator(style: .medium)
    private var supportsHaptics = false

    init() {
        supportsHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
        prepare()
    }

    func prepare() {
        lightFallback.prepare()
        mediumFallback.prepare()
        guard supportsHaptics else { return }
        if let existing = engine {
            try? existing.start()
            return
        }
        do {
            let eng = try CHHapticEngine()
            eng.isAutoShutdownEnabled = false
            eng.resetHandler = { [weak self] in
                try? self?.engine?.start()
            }
            eng.stoppedHandler = { [weak self] _ in
                try? self?.engine?.start()
            }
            try eng.start()
            engine = eng
        } catch {
            engine = nil
        }
    }

    func playPress(level: HapticLevel) {
        guard level != .off else { return }
        if supportsHaptics, let engine = engine {
            let intensityValue: Float = (level == .light) ? 0.42 : 0.78
            let sharpnessValue: Float = (level == .light) ? 0.72 : 0.85
            let intensity = CHHapticEventParameter(parameterID: .hapticIntensity, value: intensityValue)
            let sharpness = CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpnessValue)
            let event = CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [intensity, sharpness],
                relativeTime: 0
            )
            do {
                let pattern = try CHHapticPattern(events: [event], parameters: [])
                let player = try engine.makePlayer(with: pattern)
                try player.start(atTime: CHHapticTimeImmediate)
                return
            } catch {
                try? engine.start()
            }
        }
        if level == .light {
            lightFallback.impactOccurred(intensity: 0.65)
            lightFallback.prepare()
        } else {
            mediumFallback.impactOccurred(intensity: 0.9)
            mediumFallback.prepare()
        }
    }
}
