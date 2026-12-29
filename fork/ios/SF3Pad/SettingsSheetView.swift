// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 qQueproHD. Compact Settings drawer for SF3Pad.

import SwiftUI

struct SettingsSheetView: View {
    @ObservedObject var preferences: PadPreferences
    @ObservedObject var connection: PadConnection
    var onLayoutChanged: () -> Void
    var onDismiss: () -> Void

    @State private var hostInput: String = ""
    @State private var portInput: String = "38383"

    var body: some View {
        NavigationStack {
            Form {
                // 1. Connection status + discovered Mac + manual fallback
                Section("Connection") {
                    HStack {
                        statusIndicator
                        Spacer()
                        Button("Reconnect") {
                            connection.reconnect()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    if !connection.discoveredHosts.isEmpty {
                        ForEach(connection.discoveredHosts) { host in
                            Button {
                                preferences.manualHost = ""
                                hostInput = ""
                                connection.selectDiscoveredHost(host)
                            } label: {
                                HStack {
                                    Text(host.name)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if preferences.manualHost.isEmpty && connection.selectedHostName == host.name {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(.green)
                                    }
                                }
                            }
                        }
                    }

                    HStack {
                        TextField("Manual host (e.g. my-mac.local)", text: $hostInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Port", text: $portInput)
                            .keyboardType(.numberPad)
                            .frame(width: 68)
                            .multilineTextAlignment(.trailing)
                    }

                    HStack {
                        Button("Use Manual Host") {
                            let port = Int(portInput) ?? 38383
                            preferences.manualHost = hostInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            preferences.manualPort = port
                            connection.updateManualTarget(host: preferences.manualHost, port: port)
                        }
                        .disabled(hostInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Spacer()

                        if !preferences.manualHost.isEmpty {
                            Button("Back to Auto") {
                                hostInput = ""
                                preferences.manualHost = ""
                                connection.updateManualTarget(host: "", port: preferences.manualPort)
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                }

                // 2. Haptics
                Section("Haptics") {
                    Picker("Button Press Haptics", selection: $preferences.hapticLevel) {
                        ForEach(HapticLevel.allCases) { level in
                            Text(level.rawValue).tag(level)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                // 3. Button labels
                Section("Button Labels") {
                    Picker("Face Labels", selection: $preferences.labelStyle) {
                        ForEach(LabelStyle.allCases) { style in
                            Text(style.rawValue).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: preferences.labelStyle) { _, _ in onLayoutChanged() }
                }

                // 4. Layout tweaks
                Section("Layout") {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Scale")
                            Spacer()
                            Text("\(Int(round(preferences.overlayScale * 100)))%")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $preferences.overlayScale, in: 0.75...1.05, step: 0.01)
                            .onChange(of: preferences.overlayScale) { _, _ in onLayoutChanged() }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Opacity")
                            Spacer()
                            Text("\(Int(round(preferences.baseOpacity * 100)))%")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $preferences.baseOpacity, in: 0.25...1.0, step: 0.05)
                            .onChange(of: preferences.baseOpacity) { _, _ in onLayoutChanged() }
                    }

                    Toggle("Notch Safe-Area Inset", isOn: $preferences.respectSafeArea)
                        .onChange(of: preferences.respectSafeArea) { _, _ in onLayoutChanged() }

                    Button("Reset to RetroArch Defaults") {
                        preferences.resetLayoutDefaults()
                        onLayoutChanged()
                    }
                }

                // 5. Debug hitboxes
                Section("Diagnostics") {
                    Toggle("Show Hitboxes & Combo Zones", isOn: $preferences.showHitboxes)
                        .onChange(of: preferences.showHitboxes) { _, _ in onLayoutChanged() }
                }
            }
            .navigationTitle("SF3Pad Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { onDismiss() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear {
                hostInput = preferences.manualHost
                portInput = String(preferences.manualPort)
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var statusIndicator: some View {
        switch connection.status {
        case .searching:
            Label("Waiting for Mac…", systemImage: "dot.radiowaves.left.and.right")
                .foregroundStyle(.orange)
        case let .connecting(host):
            Label("Connecting to \(host)…", systemImage: "network")
                .foregroundStyle(.yellow)
        case let .connected(host, rtt):
            let suffix = rtt.map { " (\($0) ms)" } ?? ""
            Label("\(host)\(suffix)", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        }
    }
}
