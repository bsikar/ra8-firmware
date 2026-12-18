//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RTC bounded register wait and enter/exit stop (RA8FW-853, was part of
//! ra8_rtc.c, now deleted). Exports live in src/rtc_stop_abi.zig. `hw` supplies
//! eval(reg, iter, cond), the host fake-MMIO seam on hosted builds.

/// `k_ra8_rtc_wait_iters`. Bounded per NASA Rule 2; a timeout returns
/// silently, as the C did.
const wait_iters: u32 = 10000;
/// RCR2.START, bit 0 (HUM Ch 26.2.21 p 1232): 0 = stop, 1 = run.
pub const rcr2_start: u8 = 0x01;

pub fn waitBit(hw: anytype, reg: *volatile u8, mask: u8, expect: u8) void {
    var i: u32 = 0;
    while (i < wait_iters) : (i += 1) {
        if (hw.eval(reg, i, (reg.* & mask) == expect)) return;
    }
}

/// Clear START to halt the counter and wait for it to read back.
pub fn enterStop(hw: anytype, rcr2: *volatile u8) void {
    rcr2.* &= ~rcr2_start;
    waitBit(hw, rcr2, rcr2_start, 0);
}

/// Set START to resume the counter and wait for it to read back.
pub fn exitStop(hw: anytype, rcr2: *volatile u8) void {
    rcr2.* |= rcr2_start;
    waitBit(hw, rcr2, rcr2_start, rcr2_start);
}

// --- tests ---

const std = @import("std");
const s = @This();

/// Real condition unless `stuck`; counts polls.
const Hw = struct {
    polls: *u32,
    stuck: bool = false,
    pub fn eval(self: Hw, _: *volatile u8, _: u32, cond: bool) bool {
        self.polls.* += 1;
        return cond and !self.stuck;
    }
};

test "enterStop clears only START and stops polling once it reads back" {
    var polls: u32 = 0;
    var r: u8 = 0x41;
    s.enterStop(Hw{ .polls = &polls }, &r);
    try std.testing.expectEqual(@as(u8, 0x40), r);
    try std.testing.expectEqual(@as(u32, 1), polls);
}

test "exitStop sets START and keeps the other bits" {
    var polls: u32 = 0;
    var r: u8 = 0x40;
    s.exitStop(Hw{ .polls = &polls }, &r);
    try std.testing.expectEqual(@as(u8, 0x41), r);
    try std.testing.expectEqual(@as(u32, 1), polls);
}

test "waitBit gives up after wait_iters polls" {
    var polls: u32 = 0;
    var r: u8 = 0x00;
    s.waitBit(Hw{ .polls = &polls, .stuck = true }, &r, 0x80, 0x80);
    try std.testing.expectEqual(s.wait_iters, polls);
}
