// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 qQueproHD. Deterministic unit tests for fork/remote_pad.h.

#include "../remote_pad.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>

namespace {

int g_failures = 0;

void Expect(bool cond, const char *msg, int line) {
    if (!cond) {
        std::fprintf(stderr, "FAIL test_remote_pad.cpp:%d: %s\n", line, msg);
        g_failures++;
    }
}

#define EXPECT(cond) Expect((cond), #cond, __LINE__)

void WriteLE16(uint8_t *p, uint16_t v) {
    p[0] = static_cast<uint8_t>(v & 0xFFu);
    p[1] = static_cast<uint8_t>((v >> 8) & 0xFFu);
}

void WriteLE32(uint8_t *p, uint32_t v) {
    p[0] = static_cast<uint8_t>(v & 0xFFu);
    p[1] = static_cast<uint8_t>((v >> 8) & 0xFFu);
    p[2] = static_cast<uint8_t>((v >> 16) & 0xFFu);
    p[3] = static_cast<uint8_t>((v >> 24) & 0xFFu);
}

void TestDecodePacket() {
    uint8_t raw[16] = {'S', 'F', '3', 'P', forkpad::kProtocolVersion, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0};
    WriteLE16(raw + 6, forkpad::kFlagHeartbeat);
    WriteLE16(raw + 8, static_cast<uint16_t>(cps3recomp::kLeft | cps3recomp::kPunch1 | 0xF000u));
    WriteLE16(raw + 10, 42);
    WriteLE32(raw + 12, 0x12345678u);

    forkpad::Packet pkt{};
    EXPECT(forkpad::DecodePacket(raw, sizeof(raw), pkt));
    EXPECT(pkt.slot == 1);
    EXPECT(pkt.flags == forkpad::kFlagHeartbeat);
    EXPECT(pkt.buttons == (cps3recomp::kLeft | cps3recomp::kPunch1));
    EXPECT(pkt.menuSeq == 42);
    EXPECT(pkt.seq == 0x12345678u);

    // Reject truncated, bad magic, bad version, and invalid slot.
    EXPECT(!forkpad::DecodePacket(raw, 15, pkt));
    raw[0] = 'X';
    EXPECT(!forkpad::DecodePacket(raw, sizeof(raw), pkt));
    raw[0] = 'S';
    raw[4] = 99;
    EXPECT(!forkpad::DecodePacket(raw, sizeof(raw), pkt));
    raw[4] = forkpad::kProtocolVersion;
    raw[5] = forkpad::kMaxSlots;
    EXPECT(!forkpad::DecodePacket(raw, sizeof(raw), pkt));
}

void TestOneFrameTapLatch() {
    forkpad::RemotePad pad(forkpad::RemotePad::NoStart{});
    const uint64_t t0 = 1'000'000'000ull;

    pad.IngestForTest({0, 0, cps3recomp::kPunch1, 0, 1}, 100, t0);
    pad.IngestForTest({0, 0, 0, 0, 2}, 100, t0 + 2'000'000ull);
    pad.FinalizeFrame(t0 + 4'000'000ull);

    EXPECT(pad.Read(0) == cps3recomp::kPunch1);
    EXPECT(pad.TakeNewPress());
    EXPECT(!pad.TakeNewPress());

    pad.FinalizeFrame(t0 + 20'000'000ull);
    EXPECT(pad.Read(0) == 0);
}

void TestSameFrameOppositeDirectionNoConflict() {
    forkpad::RemotePad pad(forkpad::RemotePad::NoStart{});
    const uint64_t t0 = 1'000'000'000ull;

    // Rapid Right -> Left switch within one frame must never output Left+Right, while keeping latched LP.
    pad.IngestForTest({0, 0, static_cast<uint16_t>(cps3recomp::kRight | cps3recomp::kPunch1), 0, 1}, 100, t0);
    pad.IngestForTest({0, 0, cps3recomp::kLeft, 0, 2}, 100, t0 + 3'000'000ull);
    pad.FinalizeFrame(t0 + 5'000'000ull);

    const uint16_t outLR = pad.Read(0);
    EXPECT((outLR & cps3recomp::kLeft) != 0);
    EXPECT((outLR & cps3recomp::kRight) == 0);
    EXPECT((outLR & cps3recomp::kPunch1) != 0);

    // Same for Up -> Down within one frame.
    pad.IngestForTest({0, 0, cps3recomp::kUp, 0, 3}, 100, t0 + 20'000'000ull);
    pad.IngestForTest({0, 0, cps3recomp::kDown, 0, 4}, 100, t0 + 22'000'000ull);
    pad.FinalizeFrame(t0 + 25'000'000ull);

    const uint16_t outUD = pad.Read(0);
    EXPECT((outUD & cps3recomp::kDown) != 0);
    EXPECT((outUD & cps3recomp::kUp) == 0);
}

void TestSequenceOrderingAndWrap() {
    forkpad::RemotePad pad(forkpad::RemotePad::NoStart{});
    const uint64_t t0 = 1'000'000'000ull;

    pad.IngestForTest({0, 0, cps3recomp::kPunch1, 0, 0xFFFFFFFEu}, 100, t0);
    pad.FinalizeFrame(t0);
    EXPECT(pad.Read(0) == cps3recomp::kPunch1);

    // Wrap around uint32_t max -> 0 is newer and must be accepted.
    pad.IngestForTest({0, 0, cps3recomp::kKick1, 0, 0u}, 100, t0 + 10'000'000ull);
    // Stale packet from before wrap must be ignored.
    pad.IngestForTest({0, 0, cps3recomp::kPunch3, 0, 0xFFFFFFFFu}, 100, t0 + 11'000'000ull);
    pad.FinalizeFrame(t0 + 12'000'000ull);

    EXPECT(pad.Read(0) == cps3recomp::kKick1);
}

void TestSlotSwitchAndStalePacketProtection() {
    forkpad::RemotePad pad(forkpad::RemotePad::NoStart{});
    const uint64_t t0 = 1'000'000'000ull;

    pad.IngestForTest({0, 0, cps3recomp::kLeft, 1, 10}, 77, t0);
    pad.FinalizeFrame(t0);
    EXPECT(pad.Read(0) == cps3recomp::kLeft);
    EXPECT(pad.Read(1) == 0);

    // Same sender switches to slot 1 and increments menuSeq at the same time.
    pad.IngestForTest({1, 0, cps3recomp::kRight, 2, 11}, 77, t0 + 10'000'000ull);
    // Late/reordered repeat from slot 0 (seq 10) must not clear slot 1 or resurrect slot 0.
    pad.IngestForTest({0, 0, cps3recomp::kLeft, 1, 10}, 77, t0 + 12'000'000ull);
    pad.FinalizeFrame(t0 + 15'000'000ull);

    EXPECT(pad.Read(0) == 0);
    EXPECT(pad.Read(1) == cps3recomp::kRight);
    EXPECT(pad.TakeMenuPress());
    EXPECT(!pad.TakeMenuPress());
}

void TestDisconnectAndTimeoutAndMenu() {
    forkpad::RemotePad pad(forkpad::RemotePad::NoStart{});
    const uint64_t t0 = 1'000'000'000ull;

    pad.IngestForTest({0, 0, static_cast<uint16_t>(cps3recomp::kKick1 | cps3recomp::kKick2), 5, 1}, 10, t0);
    pad.FinalizeFrame(t0);
    EXPECT(pad.Menu() == (recomp::kMenuConfirm | recomp::kMenuBack));

    // Another sender sending disconnect for slot 0 must not clear sender 10.
    pad.IngestForTest({0, forkpad::kFlagDisconnect, 0, 5, 2}, 99, t0 + 5'000'000ull);
    pad.FinalizeFrame(t0 + 5'000'000ull);
    EXPECT(pad.Read(0) == (cps3recomp::kKick1 | cps3recomp::kKick2));

    // Heartbeat timeout clears stuck buttons.
    pad.FinalizeFrame(t0 + forkpad::kTimeoutNs + 1'000'000ull);
    EXPECT(pad.Read(0) == 0);
    EXPECT(pad.Menu() == 0);

    // Matching sender disconnect clears immediately.
    const uint64_t t1 = t0 + 2'000'000'000ull;
    pad.IngestForTest({0, 0, cps3recomp::kPunch2, 5, 3}, 10, t1);
    pad.FinalizeFrame(t1);
    EXPECT(pad.Read(0) == cps3recomp::kPunch2);

    pad.IngestForTest({0, forkpad::kFlagDisconnect, 0, 5, 4}, 10, t1 + 5'000'000ull);
    pad.FinalizeFrame(t1 + 5'000'000ull);
    EXPECT(pad.Read(0) == 0);
}

} // namespace

int main() {
    TestDecodePacket();
    TestOneFrameTapLatch();
    TestSameFrameOppositeDirectionNoConflict();
    TestSequenceOrderingAndWrap();
    TestSlotSwitchAndStalePacketProtection();
    TestDisconnectAndTimeoutAndMenu();

    if (g_failures != 0) {
        std::fprintf(stderr, "test_remote_pad: %d failure(s)\n", g_failures);
        return 1;
    }
    std::printf("ok: test_remote_pad (6 suites passed)\n");
    return 0;
}
