// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 qQueproHD. Fork-only remote gamepad receiver for sf3comp.
//
// Receives low-latency UDP arcade bitmask packets from the iOS SF3Pad companion app and advertises the
// listener over Bonjour (_sf3pad._udp) on macOS. Keeps the upstream hook in frontend_sdl.cpp minimal:
//   - Poll(nowNs): drains queued UDP datagrams, applies 1-frame minimum tap latching, checks timeout.
//   - Read(slot):  returns the current frame's cps3recomp::Button bitmask for player slot (0 = P1, 1 = P2).
//   - Menu():      returns recomp::kMenuConfirm / kMenuBack from B (LK) / A (MK).
//   - TakeMenuPress() / TakeNewPress(): edge triggers for in-game menu toggle and input-lag telemetry.
#pragma once

#include "../cps3recomp/recomp-common/menu.h"
#include "../cps3recomp/runtime/system.h"

#include <array>
#include <cstdint>
#include <cstdlib>
#include <cstring>

#if defined(__APPLE__) || (defined(__linux__) && !defined(__ANDROID__))
#define SF3_REMOTE_PAD_POSIX 1
#include <arpa/inet.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>
#ifdef __APPLE__
#include <dns_sd.h>
#endif
#else
#define SF3_REMOTE_PAD_POSIX 0
#endif

namespace forkpad {

// Fixed-size 16-byte little-endian UDP input packet ("SF3P").
// Layout:
//   [0..3]   magic     = "SF3P"
//   [4]      version   = 1
//   [5]      slot      = 0 (P1) or 1 (P2)
//   [6..7]   flags     = bit 0: heartbeat, bit 1: disconnect (clear all)
//   [8..9]   buttons   = cps3recomp::Button bitmask (bits 0..11)
//   [10..11] menuSeq   = monotonically incremented counter on Menu button release-inside
//   [12..15] seq       = monotonically incremented packet sequence number
inline constexpr uint16_t kDefaultPort = 38383;
inline constexpr uint8_t kProtocolVersion = 1;
inline constexpr uint16_t kFlagHeartbeat = 1u << 0;
inline constexpr uint16_t kFlagDisconnect = 1u << 1;
inline constexpr uint16_t kAllowedButtonMask = 0x0FFFu; // Right..Coin (bits 0..11)
inline constexpr uint64_t kTimeoutNs = 750'000'000ull;  // 750 ms heartbeat timeout -> clear inputs
inline constexpr int kMaxSlots = 2;

struct Packet {
    uint8_t slot = 0;
    uint16_t flags = 0;
    uint16_t buttons = 0;
    uint16_t menuSeq = 0;
    uint32_t seq = 0;
};

struct SenderId {
    uint8_t family = 0; // 4 = IPv4, 6 = IPv6, 1 = synthetic test id
    uint16_t port = 0;
    std::array<uint8_t, 16> addr{};

    bool operator==(const SenderId &other) const {
        return family == other.family && port == other.port && addr == other.addr;
    }
    bool operator!=(const SenderId &other) const {
        return !(*this == other);
    }

    static SenderId FromTestId(uint64_t id) {
        SenderId s{};
        s.family = 1;
        std::memcpy(s.addr.data(), &id, sizeof(id));
        return s;
    }
};

inline uint16_t ReadLE16(const uint8_t *p) {
    return static_cast<uint16_t>(p[0]) | (static_cast<uint16_t>(p[1]) << 8);
}

inline uint32_t ReadLE32(const uint8_t *p) {
    return static_cast<uint32_t>(p[0]) | (static_cast<uint32_t>(p[1]) << 8) |
           (static_cast<uint32_t>(p[2]) << 16) | (static_cast<uint32_t>(p[3]) << 24);
}

inline bool DecodePacket(const uint8_t *buf, size_t len, Packet &out) {
    if (len < 16) {
        return false;
    }
    if (buf[0] != 'S' || buf[1] != 'F' || buf[2] != '3' || buf[3] != 'P') {
        return false;
    }
    if (buf[4] != kProtocolVersion) {
        return false;
    }
    if (buf[5] >= kMaxSlots) {
        return false;
    }
    out.slot = buf[5];
    out.flags = ReadLE16(buf + 6);
    out.buttons = static_cast<uint16_t>(ReadLE16(buf + 8) & kAllowedButtonMask);
    out.menuSeq = ReadLE16(buf + 10);
    out.seq = ReadLE32(buf + 12);
    return true;
}

class RemotePad {
public:
    // Allows unit tests to exercise packet/latch logic without opening sockets or Bonjour.
    struct NoStart {};

    RemotePad() {
        Start();
    }

    explicit RemotePad(NoStart) {}

    ~RemotePad() {
        Stop();
    }

    RemotePad(const RemotePad &) = delete;
    RemotePad &operator=(const RemotePad &) = delete;

    // Starts the non-blocking dual-stack UDP listener (IPv6 + IPv4-mapped, with IPv4 fallback)
    // and on macOS advertises _sf3pad._udp via Bonjour.
    void Start(uint16_t port = 0) {
#if SF3_REMOTE_PAD_POSIX
        if (m_fd >= 0) {
            return;
        }
        if (port == 0) {
            port = kDefaultPort;
            if (const char *env = std::getenv("SF3PAD_PORT")) {
                const long parsed = std::strtol(env, nullptr, 10);
                if (parsed > 0 && parsed <= 65535) {
                    port = static_cast<uint16_t>(parsed);
                }
            }
        }

        int fd = OpenDualStackSocket(port);
        if (fd < 0) {
            fd = OpenIPv4Socket(port);
        }
        if (fd < 0) {
            return;
        }

        sockaddr_storage bound{};
        socklen_t boundLen = sizeof(bound);
        if (::getsockname(fd, reinterpret_cast<sockaddr *>(&bound), &boundLen) == 0) {
            if (bound.ss_family == AF_INET6) {
                m_port = ntohs(reinterpret_cast<const sockaddr_in6 *>(&bound)->sin6_port);
            } else if (bound.ss_family == AF_INET) {
                m_port = ntohs(reinterpret_cast<const sockaddr_in *>(&bound)->sin_port);
            } else {
                m_port = port;
            }
        } else {
            m_port = port;
        }
        m_fd = fd;
#ifdef __APPLE__
        DNSServiceRef ref = nullptr;
        const DNSServiceErrorType err =
            DNSServiceRegister(&ref, 0, 0, nullptr, "_sf3pad._udp", nullptr, nullptr, htons(m_port), 0, nullptr, nullptr, nullptr);
        if (err == kDNSServiceErr_NoError) {
            m_bonjour = ref;
        }
#endif
#else
        (void)port;
#endif
    }

    void Stop() {
#if SF3_REMOTE_PAD_POSIX
#ifdef __APPLE__
        if (m_bonjour) {
            DNSServiceRefDeallocate(m_bonjour);
            m_bonjour = nullptr;
        }
#endif
        if (m_fd >= 0) {
            ::close(m_fd);
            m_fd = -1;
        }
#endif
        m_port = 0;
        ResetAll();
    }

    // Drains all queued UDP packets, applies 1-frame tap latching, and clears timed-out slots.
    void Poll(uint64_t nowNs) {
#if SF3_REMOTE_PAD_POSIX
        if (m_fd >= 0) {
            uint8_t buf[64];
            sockaddr_storage from{};
            for (int iter = 0; iter < 256; iter++) {
                socklen_t fromLen = sizeof(from);
                const ssize_t n = ::recvfrom(m_fd, buf, sizeof(buf), 0, reinterpret_cast<sockaddr *>(&from), &fromLen);
                if (n <= 0) {
                    break;
                }
                Packet pkt{};
                if (!DecodePacket(buf, static_cast<size_t>(n), pkt)) {
                    continue;
                }
                ApplyPacket(pkt, MakeSenderId(from), nowNs);
                SendAck(from, fromLen, pkt.seq);
            }
        }
#endif
        FinalizeFrame(nowNs);
    }

    // Exposed for deterministic unit testing without sockets.
    void IngestForTest(const Packet &pkt, uint64_t senderKey, uint64_t nowNs) {
        ApplyPacket(pkt, SenderId::FromTestId(senderKey), nowNs);
    }

    void FinalizeFrame(uint64_t nowNs) {
        for (int i = 0; i < kMaxSlots; i++) {
            SlotState &s = m_slots[i];
            if (s.active && nowNs > s.lastSeenNs && (nowNs - s.lastSeenNs) > kTimeoutNs) {
                ClearSlot(s);
            }
            const uint16_t out = static_cast<uint16_t>(s.held | s.latched);
            if ((out & ~s.frameBits) != 0) {
                m_newPress = true;
            }
            s.frameBits = out;
            s.latched = 0;
        }
    }

    uint16_t Read(int slot) const {
        if (slot < 0 || slot >= kMaxSlots) {
            return 0;
        }
        return m_slots[slot].frameBits;
    }

    unsigned Menu() const {
        uint16_t combined = 0;
        for (const SlotState &s : m_slots) {
            combined |= s.frameBits;
        }
        unsigned bits = 0;
        if (combined & cps3recomp::kKick1) { // B (LK) = Confirm
            bits |= recomp::kMenuConfirm;
        }
        if (combined & cps3recomp::kKick2) { // A (MK) = Back
            bits |= recomp::kMenuBack;
        }
        return bits;
    }

    bool TakeMenuPress() {
        const bool pressed = m_menuPressed;
        m_menuPressed = false;
        return pressed;
    }

    bool TakeNewPress() {
        const bool pressed = m_newPress;
        m_newPress = false;
        return pressed;
    }

    uint16_t Port() const {
        return m_port;
    }

private:
    struct SlotState {
        bool active = false;
        SenderId sender{};
        uint64_t lastSeenNs = 0;
        uint32_t lastSeq = 0;
        uint16_t lastMenuSeq = 0;
        uint16_t lastButtons = 0;
        uint16_t held = 0;
        uint16_t latched = 0;
        uint16_t frameBits = 0;
    };

    static void ClearSlot(SlotState &s) {
        s.active = false;
        s.sender = SenderId{};
        s.lastSeenNs = 0;
        s.lastButtons = 0;
        s.held = 0;
        s.latched = 0;
        s.frameBits = 0;
    }

    void ResetAll() {
        for (SlotState &s : m_slots) {
            ClearSlot(s);
        }
        m_menuPressed = false;
        m_newPress = false;
    }

    void ApplyPacket(const Packet &pkt, const SenderId &sender, uint64_t nowNs) {
        // Check if this same sender is currently active on another slot.
        // Validate seq BEFORE clearing the other slot so a stale/reordered packet or 4 ms repeat
        // from the old slot can never clear the new slot or resurrect stale buttons.
        bool switchedFromOther = false;
        uint16_t carriedMenuSeq = 0;
        for (int other = 0; other < kMaxSlots; other++) {
            if (other != pkt.slot && m_slots[other].active && m_slots[other].sender == sender) {
                const int32_t delta = static_cast<int32_t>(pkt.seq - m_slots[other].lastSeq);
                if (delta <= 0) {
                    m_slots[other].lastSeenNs = nowNs;
                    return;
                }
                carriedMenuSeq = m_slots[other].lastMenuSeq;
                switchedFromOther = true;
                ClearSlot(m_slots[other]);
            }
        }

        SlotState &s = m_slots[pkt.slot];
        const bool newSession = !s.active || s.sender != sender;

        if (pkt.flags & kFlagDisconnect) {
            if (s.active && s.sender == sender) {
                ClearSlot(s);
            }
            return;
        }

        if (!newSession) {
            // Drop duplicate or out-of-order packets (signed 32-bit delta handles wrap-around).
            const int32_t delta = static_cast<int32_t>(pkt.seq - s.lastSeq);
            if (delta <= 0) {
                s.lastSeenNs = nowNs;
                return;
            }
            if (pkt.menuSeq != s.lastMenuSeq) {
                m_menuPressed = true;
            }
        } else {
            s.active = true;
            s.sender = sender;
            s.lastButtons = 0;
            s.held = 0;
            s.latched = 0;
            if (switchedFromOther && pkt.menuSeq != carriedMenuSeq) {
                m_menuPressed = true;
            }
        }

        s.lastSeenNs = nowNs;
        s.lastSeq = pkt.seq;
        s.lastMenuSeq = pkt.menuSeq;

        const uint16_t rising = static_cast<uint16_t>(pkt.buttons & ~s.lastButtons);
        s.latched |= rising;
        // Never let a latched direction from earlier in the same frame conflict with the latest held opposite direction.
        if (pkt.buttons & cps3recomp::kLeft) {
            s.latched &= static_cast<uint16_t>(~cps3recomp::kRight);
        }
        if (pkt.buttons & cps3recomp::kRight) {
            s.latched &= static_cast<uint16_t>(~cps3recomp::kLeft);
        }
        if (pkt.buttons & cps3recomp::kUp) {
            s.latched &= static_cast<uint16_t>(~cps3recomp::kDown);
        }
        if (pkt.buttons & cps3recomp::kDown) {
            s.latched &= static_cast<uint16_t>(~cps3recomp::kUp);
        }
        s.held = pkt.buttons;
        s.lastButtons = pkt.buttons;
    }

#if SF3_REMOTE_PAD_POSIX
    static bool SetNonBlocking(int fd) {
        const int flags = ::fcntl(fd, F_GETFL, 0);
        return flags >= 0 && ::fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0;
    }

    static int OpenDualStackSocket(uint16_t port) {
        const int fd = ::socket(AF_INET6, SOCK_DGRAM, 0);
        if (fd < 0) {
            return -1;
        }
        int v6Only = 0;
        if (::setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &v6Only, sizeof(v6Only)) != 0) {
            ::close(fd);
            return -1;
        }
        int reuse = 1;
        ::setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, sizeof(reuse));
        SetNonBlocking(fd);

        sockaddr_in6 addr{};
        addr.sin6_family = AF_INET6;
        addr.sin6_addr = in6addr_any;
        addr.sin6_port = htons(port);
        if (::bind(fd, reinterpret_cast<const sockaddr *>(&addr), sizeof(addr)) != 0) {
            addr.sin6_port = 0;
            if (::bind(fd, reinterpret_cast<const sockaddr *>(&addr), sizeof(addr)) != 0) {
                ::close(fd);
                return -1;
            }
        }
        return fd;
    }

    static int OpenIPv4Socket(uint16_t port) {
        const int fd = ::socket(AF_INET, SOCK_DGRAM, 0);
        if (fd < 0) {
            return -1;
        }
        int reuse = 1;
        ::setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, sizeof(reuse));
        SetNonBlocking(fd);

        sockaddr_in addr{};
        addr.sin_family = AF_INET;
        addr.sin_addr.s_addr = htonl(INADDR_ANY);
        addr.sin_port = htons(port);
        if (::bind(fd, reinterpret_cast<const sockaddr *>(&addr), sizeof(addr)) != 0) {
            addr.sin_port = 0;
            if (::bind(fd, reinterpret_cast<const sockaddr *>(&addr), sizeof(addr)) != 0) {
                ::close(fd);
                return -1;
            }
        }
        return fd;
    }

    static SenderId MakeSenderId(const sockaddr_storage &from) {
        SenderId id{};
        if (from.ss_family == AF_INET6) {
            const auto *s6 = reinterpret_cast<const sockaddr_in6 *>(&from);
            id.family = 6;
            id.port = ntohs(s6->sin6_port);
            std::memcpy(id.addr.data(), &s6->sin6_addr, 16);
        } else if (from.ss_family == AF_INET) {
            const auto *s4 = reinterpret_cast<const sockaddr_in *>(&from);
            id.family = 4;
            id.port = ntohs(s4->sin_port);
            std::memcpy(id.addr.data(), &s4->sin_addr, 4);
        }
        return id;
    }

    void SendAck(const sockaddr_storage &to, socklen_t toLen, uint32_t seq) const {
        if (m_fd < 0) {
            return;
        }
        // Best-effort 8-byte ack ("SF3A" + LE seq). Ignored silently if macOS Local Network privacy blocks egress.
        uint8_t ack[8] = {
            'S',
            'F',
            '3',
            'A',
            static_cast<uint8_t>(seq & 0xFFu),
            static_cast<uint8_t>((seq >> 8) & 0xFFu),
            static_cast<uint8_t>((seq >> 16) & 0xFFu),
            static_cast<uint8_t>((seq >> 24) & 0xFFu),
        };
        (void)::sendto(m_fd, ack, sizeof(ack), MSG_DONTWAIT, reinterpret_cast<const sockaddr *>(&to), toLen);
    }

    int m_fd = -1;
#ifdef __APPLE__
    DNSServiceRef m_bonjour = nullptr;
#endif
#endif
    uint16_t m_port = 0;
    std::array<SlotState, kMaxSlots> m_slots{};
    bool m_menuPressed = false;
    bool m_newPress = false;
};

} // namespace forkpad
