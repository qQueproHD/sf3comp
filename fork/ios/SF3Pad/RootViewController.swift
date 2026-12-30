// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 qQueproHD. Landscape root controller with edge-gesture deferral and auto-connect pill.

import Combine
import SwiftUI
import UIKit

final class RootViewController: UIViewController {
    private let preferences = PadPreferences()
    private let connection = PadConnection()
    private let haptics = HapticsManager()
    private lazy var canvasView = GamepadCanvasView(preferences: preferences)

    private let statusPill = UILabel()
    private var cancellables = Set<AnyCancellable>()
    private var wasBackgrounded = false

    override var prefersStatusBarHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
    override var prefersHomeIndicatorAutoHidden: Bool { false }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        canvasView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(canvasView)
        NSLayoutConstraint.activate([
            canvasView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            canvasView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            canvasView.topAnchor.constraint(equalTo: view.topAnchor),
            canvasView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        configureStatusPill()
        wireCallbacks()
        observeLifecycle()

        connection.start(
            slot: preferences.playerSlot,
            manualHost: preferences.manualHost,
            manualPort: preferences.manualPort
        )
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UIApplication.shared.isIdleTimerDisabled = true
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        setNeedsStatusBarAppearanceUpdate()
    }

    private func configureStatusPill() {
        statusPill.translatesAutoresizingMaskIntoConstraints = false
        statusPill.font = .systemFont(ofSize: 12, weight: .medium)
        statusPill.textColor = UIColor(white: 1.0, alpha: 0.72)
        statusPill.backgroundColor = UIColor(white: 0.14, alpha: 0.82)
        statusPill.textAlignment = .center
        statusPill.layer.cornerRadius = 11
        statusPill.layer.masksToBounds = true
        statusPill.isUserInteractionEnabled = false
        statusPill.text = "  Waiting for Mac…  "
        view.addSubview(statusPill)

        NSLayoutConstraint.activate([
            statusPill.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            statusPill.topAnchor.constraint(equalTo: view.topAnchor, constant: 62),
            statusPill.heightAnchor.constraint(equalToConstant: 22),
        ])
    }

    private func wireCallbacks() {
        canvasView.onButtonsChanged = { [weak self] next, previous in
            guard let self else { return }
            self.connection.sendButtons(next.rawValue)
            let newlyPressed = next.subtracting(previous)
            if !newlyPressed.isEmpty {
                self.haptics.playPress(level: self.preferences.hapticLevel)
            }
        }

        canvasView.onTopAction = { [weak self] action in
            guard let self else { return }
            self.haptics.playPress(level: self.preferences.hapticLevel)
            switch action {
            case .none:
                break
            case .toggleSlot:
                self.preferences.playerSlot = (self.preferences.playerSlot == 0) ? 1 : 0
                self.connection.setSlot(self.preferences.playerSlot)
                self.canvasView.setNeedsDisplay()
            case .toggleMenu:
                self.connection.sendMenuToggle()
            case .openSettings:
                self.presentSettings()
            }
        }

        connection.$status
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                let oldStatus = self.canvasView.connectionStatus
                let dotChanged: Bool
                switch (oldStatus, status) {
                case (.connected, .connected), (.connecting, .connecting), (.searching, .searching):
                    dotChanged = false
                default:
                    dotChanged = true
                }
                if dotChanged {
                    self.canvasView.connectionStatus = status
                }
                switch status {
                case .connected:
                    if self.statusPill.alpha != 0 {
                        UIView.animate(withDuration: 0.2) {
                            self.statusPill.alpha = 0
                        }
                    }
                case .searching:
                    self.statusPill.text = "  Waiting for Mac…  "
                    if self.statusPill.alpha != 1 {
                        UIView.animate(withDuration: 0.2) {
                            self.statusPill.alpha = 1
                        }
                    }
                case let .connecting(host):
                    self.statusPill.text = "  Connecting to \(host)…  "
                    if self.statusPill.alpha != 1 {
                        UIView.animate(withDuration: 0.2) {
                            self.statusPill.alpha = 1
                        }
                    }
                }
            }
            .store(in: &cancellables)
    }

    private func observeLifecycle() {
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(handleWillResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(handleDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    @objc private func handleWillResignActive() {
        wasBackgrounded = true
        canvasView.resetAllTouches()
        connection.sendDisconnectClear()
    }

    @objc private func handleDidBecomeActive() {
        UIApplication.shared.isIdleTimerDisabled = true
        if wasBackgrounded {
            wasBackgrounded = false
            haptics.prepare()
            connection.reconnect()
        }
    }

    private func presentSettings() {
        guard presentedViewController == nil else { return }
        canvasView.resetAllTouches()
        let sheet = SettingsSheetView(
            preferences: preferences,
            connection: connection,
            onLayoutChanged: { [weak self] in
                self?.canvasView.updateLayoutAndRedraw()
            },
            onDismiss: { [weak self] in
                self?.dismiss(animated: true)
            }
        )
        let host = UIHostingController(rootView: sheet)
        host.overrideUserInterfaceStyle = .dark
        host.modalPresentationStyle = .pageSheet
        if let detents = host.sheetPresentationController {
            detents.detents = [.medium(), .large()]
            detents.prefersGrabberVisible = true
        }
        present(host, animated: true)
    }
}
