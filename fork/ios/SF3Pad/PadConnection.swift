// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 qQueproHD. Low-latency UDP + Bonjour client talking to sf3comp (fork/remote_pad.h).

import Combine
import Foundation
import Network

struct DiscoveredHost: Identifiable, Equatable {
    let id: String
    let name: String
    let endpoint: NWEndpoint
}

enum ConnectionStatus: Equatable {
    case searching
    case connecting(String)
    case connected(host: String, rttMs: Int?)
}

final class PadConnection: ObservableObject {
    static let bonjourServiceType = "_sf3pad._udp"
    static let defaultPort: UInt16 = 38383

    @Published private(set) var status: ConnectionStatus = .searching
    @Published private(set) var discoveredHosts: [DiscoveredHost] = []
    @Published private(set) var selectedHostName: String?

    private let queue = DispatchQueue(label: "sf3pad.net", qos: .userInteractive)
    private var browser: NWBrowser?
    private var connection: NWConnection?
    private var heartbeatTimer: DispatchSourceTimer?

    private var seq: UInt32 = 0
    private var menuSeq: UInt16 = 0
    private var currentButtons: UInt16 = 0
    private var currentSlot: UInt8 = 0

    private var manualHost: String = ""
    private var manualPort: UInt16 = defaultPort
    private var selectedDiscoveredId: String?
    private var cachedDiscoveredHosts: [DiscoveredHost] = []

    private var lastSentTimes: [UInt32: UInt64] = [:]
    private var lastAckTimeNs: UInt64 = 0
    private var lastRttMs: Int?
    private var activeTargetLabel: String = ""

    init() {
        startHeartbeatTimer()
    }

    deinit {
        heartbeatTimer?.cancel()
        browser?.cancel()
        connection?.cancel()
    }

    func start(slot: UInt8, manualHost: String, manualPort: Int) {
        queue.async { [weak self] in
            guard let self else { return }
            self.currentSlot = slot == 1 ? 1 : 0
            self.manualHost = manualHost.trimmingCharacters(in: .whitespacesAndNewlines)
            self.manualPort = (manualPort > 0 && manualPort <= 65535) ? UInt16(manualPort) : Self.defaultPort
            self.startBrowserIfNeeded()
            self.reconnectIfNeeded(force: true)
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.heartbeatTimer?.cancel()
            self.heartbeatTimer = nil
            self.browser?.cancel()
            self.browser = nil
            self.connection?.cancel()
            self.connection = nil
        }
    }

    func updateManualTarget(host: String, port: Int) {
        queue.async { [weak self] in
            guard let self else { return }
            self.manualHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
            self.manualPort = (port > 0 && port <= 65535) ? UInt16(port) : Self.defaultPort
            self.reconnectIfNeeded(force: true)
        }
    }

    func selectDiscoveredHost(_ host: DiscoveredHost) {
        queue.async { [weak self] in
            guard let self else { return }
            self.manualHost = ""
            self.selectedDiscoveredId = host.id
            self.connect(to: host.endpoint, label: host.name)
        }
    }

    func reconnect() {
        queue.async { [weak self] in
            guard let self else { return }
            self.browser?.cancel()
            self.browser = nil
            self.startBrowserIfNeeded()
            self.reconnectIfNeeded(force: true)
        }
    }

    func setSlot(_ slot: UInt8) {
        queue.async { [weak self] in
            guard let self else { return }
            self.currentSlot = slot == 1 ? 1 : 0
            self.sendStatePacket(flags: 0, redundantRepeat: true)
        }
    }

    func sendButtons(_ buttons: UInt16) {
        queue.async { [weak self] in
            guard let self else { return }
            guard buttons != self.currentButtons else { return }
            self.currentButtons = buttons
            self.sendStatePacket(flags: 0, redundantRepeat: true)
        }
    }

    func sendMenuToggle() {
        queue.async { [weak self] in
            guard let self else { return }
            self.menuSeq &+= 1
            self.sendStatePacket(flags: 0, redundantRepeat: true)
        }
    }

    func sendDisconnectClear() {
        queue.async { [weak self] in
            guard let self else { return }
            self.currentButtons = 0
            self.sendStatePacket(flags: 1 << 1, redundantRepeat: true)
        }
    }

    // MARK: - Private

    private func startBrowserIfNeeded() {
        guard browser == nil else { return }
        let params = NWParameters()
        params.includePeerToPeer = true
        let descriptor = NWBrowser.Descriptor.bonjour(type: Self.bonjourServiceType, domain: "local.")
        let b = NWBrowser(for: descriptor, using: params)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self else { return }
            var found: [DiscoveredHost] = []
            for result in results {
                if case let .service(name, _, _, _) = result.endpoint {
                    found.append(DiscoveredHost(id: name, name: name, endpoint: result.endpoint))
                }
            }
            found.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            self.cachedDiscoveredHosts = found
            DispatchQueue.main.async {
                self.discoveredHosts = found
            }
            if self.manualHost.isEmpty {
                if let wanted = self.selectedDiscoveredId, let match = found.first(where: { $0.id == wanted }) {
                    if self.connection == nil {
                        self.connect(to: match.endpoint, label: match.name)
                    }
                } else if let first = found.first {
                    if self.connection == nil || self.activeTargetLabel != first.name {
                        self.selectedDiscoveredId = first.id
                        self.connect(to: first.endpoint, label: first.name)
                    }
                } else if self.connection != nil {
                    self.connection?.cancel()
                    self.connection = nil
                    self.lastAckTimeNs = 0
                    self.publishStatus(.searching)
                }
            }
        }
        b.start(queue: queue)
        browser = b
    }

    private func reconnectIfNeeded(force: Bool) {
        if !manualHost.isEmpty {
            guard force || connection == nil else { return }
            let endpoint = NWEndpoint.hostPort(
                host: NWEndpoint.Host(manualHost),
                port: NWEndpoint.Port(rawValue: manualPort) ?? NWEndpoint.Port(rawValue: Self.defaultPort)!
            )
            connect(to: endpoint, label: manualHost)
            return
        }
        if force {
            connection?.cancel()
            connection = nil
            lastAckTimeNs = 0
            if let match = cachedDiscoveredHosts.first(where: { $0.id == selectedDiscoveredId }) ?? cachedDiscoveredHosts.first {
                selectedDiscoveredId = match.id
                connect(to: match.endpoint, label: match.name)
            } else {
                publishStatus(.searching)
            }
        }
    }

    private func connect(to endpoint: NWEndpoint, label: String) {
        connection?.cancel()
        activeTargetLabel = label
        lastAckTimeNs = 0
        lastRttMs = nil

        let params = NWParameters.udp
        params.serviceClass = .interactiveVoice
        let conn = NWConnection(to: endpoint, using: params)
        conn.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.publishStatus(.connecting(label))
                self.receiveLoop(conn)
                self.sendStatePacket(flags: 1 << 0, redundantRepeat: false)
            case .failed, .cancelled:
                if self.connection === conn {
                    self.connection = nil
                    self.lastAckTimeNs = 0
                    self.publishStatus(.searching)
                }
            default:
                break
            }
        }
        connection = conn
        DispatchQueue.main.async {
            self.selectedHostName = label
        }
        publishStatus(.connecting(label))
        conn.start(queue: queue)
    }

    private func receiveLoop(_ conn: NWConnection) {
        conn.receiveMessage { [weak self] content, _, _, error in
            guard let self, self.connection === conn else { return }
            if let data = content, data.count >= 8 {
                let bytes = [UInt8](data)
                if bytes[0] == 0x53, bytes[1] == 0x46, bytes[2] == 0x33, bytes[3] == 0x41 { // "SF3A"
                    let ackSeq = UInt32(bytes[4])
                        | (UInt32(bytes[5]) << 8)
                        | (UInt32(bytes[6]) << 16)
                        | (UInt32(bytes[7]) << 24)
                    let now = DispatchTime.now().uptimeNanoseconds
                    self.lastAckTimeNs = now
                    if let sent = self.lastSentTimes.removeValue(forKey: ackSeq), now >= sent {
                        self.lastRttMs = Int((now - sent) / 1_000_000)
                    }
                    self.publishStatus(.connected(host: self.activeTargetLabel, rttMs: self.lastRttMs))
                }
            }
            if let error {
                if case .posix(.ECANCELED) = error {
                    return
                }
                if conn.state == .cancelled {
                    return
                }
                if case .failed = conn.state {
                    return
                }
                // Re-arm after transient ICMP Port Unreachable (e.g. host not listening yet or restarting).
                self.queue.asyncAfter(deadline: .now() + .milliseconds(200)) { [weak self, weak conn] in
                    guard let self, let conn, self.connection === conn, conn.state == .ready else { return }
                    self.receiveLoop(conn)
                }
            } else {
                self.receiveLoop(conn)
            }
        }
    }

    private func startHeartbeatTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .milliseconds(150), repeating: .milliseconds(150))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            if self.connection != nil {
                self.sendStatePacket(flags: 1 << 0, redundantRepeat: false)
                let now = DispatchTime.now().uptimeNanoseconds
                if self.lastAckTimeNs > 0 && now > self.lastAckTimeNs && (now - self.lastAckTimeNs) > 1_500_000_000 {
                    self.lastAckTimeNs = 0
                    self.publishStatus(.connecting(self.activeTargetLabel))
                }
            } else if !self.manualHost.isEmpty {
                self.reconnectIfNeeded(force: false)
            }
        }
        timer.resume()
        heartbeatTimer = timer
    }

    private func sendStatePacket(flags: UInt16, redundantRepeat: Bool) {
        guard let conn = connection, conn.state == .ready else { return }
        seq &+= 1
        let packetSeq = seq
        let data = encodePacket(
            slot: currentSlot,
            flags: flags,
            buttons: currentButtons,
            menuSeq: menuSeq,
            seq: packetSeq
        )
        let now = DispatchTime.now().uptimeNanoseconds
        if lastSentTimes.count > 64 {
            lastSentTimes.removeAll(keepingCapacity: true)
        }
        lastSentTimes[packetSeq] = now

        conn.send(content: data, completion: .idempotent)

        if redundantRepeat {
            // Send one duplicate 4 ms later with the same seq (deduplicated on Mac) to eliminate single-packet Wi-Fi drops.
            queue.asyncAfter(deadline: .now() + .milliseconds(4)) { [weak self, weak conn] in
                guard let self, let conn, self.connection === conn, conn.state == .ready else { return }
                if self.seq == packetSeq {
                    conn.send(content: data, completion: .idempotent)
                }
            }
        }
    }

    private func encodePacket(slot: UInt8, flags: UInt16, buttons: UInt16, menuSeq: UInt16, seq: UInt32) -> Data {
        var bytes = [UInt8](repeating: 0, count: 16)
        bytes[0] = 0x53 // 'S'
        bytes[1] = 0x46 // 'F'
        bytes[2] = 0x33 // '3'
        bytes[3] = 0x50 // 'P'
        bytes[4] = 1    // protocol version
        bytes[5] = slot
        bytes[6] = UInt8(flags & 0xFF)
        bytes[7] = UInt8((flags >> 8) & 0xFF)
        bytes[8] = UInt8(buttons & 0xFF)
        bytes[9] = UInt8((buttons >> 8) & 0xFF)
        bytes[10] = UInt8(menuSeq & 0xFF)
        bytes[11] = UInt8((menuSeq >> 8) & 0xFF)
        bytes[12] = UInt8(seq & 0xFF)
        bytes[13] = UInt8((seq >> 8) & 0xFF)
        bytes[14] = UInt8((seq >> 16) & 0xFF)
        bytes[15] = UInt8((seq >> 24) & 0xFF)
        return Data(bytes)
    }

    private func publishStatus(_ next: ConnectionStatus) {
        DispatchQueue.main.async {
            if self.status != next {
                self.status = next
            }
        }
    }
}
