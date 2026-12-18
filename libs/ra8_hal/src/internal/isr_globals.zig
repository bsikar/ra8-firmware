//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Global maskable-IRQ gate for ra8_isr (RA8FW-706). `Hw` supplies the
//! PRIMASK clear/set pair: inline cpsie/cpsid on target, the host stubs in
//! tests/mocks/src/ra8_host_asm_stub.c otherwise.

/// Clear PRIMASK so maskable IRQs may dispatch.
pub fn enable(comptime Hw: type) void {
    Hw.irqEnable();
}

/// Set PRIMASK so later maskable IRQs pend until re-enabled.
pub fn disable(comptime Hw: type) void {
    Hw.irqDisable();
}

// --- tests ---

const std = @import("std");
const test_sut = @This();

var enables: u32 = 0;
var disables: u32 = 0;

const FakeHw = struct {
    pub fn irqEnable() void {
        enables += 1;
    }
    pub fn irqDisable() void {
        disables += 1;
    }
};

test "enable clears PRIMASK through the seam once" {
    enables = 0;
    disables = 0;
    test_sut.enable(FakeHw);
    try std.testing.expectEqual(@as(u32, 1), enables);
    try std.testing.expectEqual(@as(u32, 0), disables);
}

test "disable sets PRIMASK through the seam once" {
    enables = 0;
    disables = 0;
    test_sut.disable(FakeHw);
    try std.testing.expectEqual(@as(u32, 0), enables);
    try std.testing.expectEqual(@as(u32, 1), disables);
}

test "a critical section pairs disable then enable" {
    enables = 0;
    disables = 0;
    test_sut.disable(FakeHw);
    test_sut.enable(FakeHw);
    try std.testing.expectEqual(@as(u32, 1), enables);
    try std.testing.expectEqual(@as(u32, 1), disables);
}
