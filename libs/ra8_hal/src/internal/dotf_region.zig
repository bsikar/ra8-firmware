//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! DOTF region staging (RA8FW-839, was part of ra8_dotf.c): validate a region
//! against its channel's XSPI window, refuse overlap with the other
//! channel's live region, arm a slot, and program the active one. Pure over
//! the state table and a register sink; the exports are in
//! src/dotf_region_abi.zig. HUM Ch 45.3.

const state = @import("dotf_state.zig");
/// Re-exported so host tests share the same Region and ChanState types.
pub const state_mod = state;
const power = @import("dotf_power.zig");

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const invalid_state: u16 = 0x104;
pub const conflict: u16 = 0x408;

/// CONVAREAST/CONVAREAD hold only bits [31:12] (HUM 45.3.1/45.3.2).
pub const addr_mask: u32 = 0xFFFF_F000;

/// k_ra8_dotf{0,1}_window_{lo,hi}: DOTF0 pairs with XSPI0, DOTF1 with XSPI1.
const window_lo = [power.channel_count]u32{ 0x8000_0000, 0x7000_0000 };
const window_hi = [power.channel_count]u32{ 0x9FFF_FFFF, 0x7FFF_FFFF };

fn windowLo(channel: u8) u32 {
    return window_lo[channel];
}

fn windowHi(channel: u8) u32 {
    return window_hi[channel];
}

/// internal_validate_region: 4 KiB aligned ends, start <= end ("Setting
/// CONVAREAST[31:12] > CONVAREAED[31:12] is prohibited", HUM 45.3.1), a
/// real slot, and inside the channel's window (HUM 45.3 p 3049).
pub fn validate(channel: u8, r: *const state.Region) u16 {
    if (r.start_addr & power.addr_low_mask != 0) return invalid_arg;
    if (r.end_addr & power.addr_low_mask != 0) return invalid_arg;
    if (r.start_addr > r.end_addr) return invalid_arg;
    if (r.region_id >= state.max_regions) return invalid_arg;
    if (r.start_addr < windowLo(channel) or r.end_addr > windowHi(channel)) return invalid_arg;
    return ok;
}

/// internal_check_overlap: true when `r` intersects another channel's
/// active region (start_a <= end_b and start_b <= end_a).
pub fn overlaps(states: []const state.ChanState, channel: u8, r: *const state.Region) bool {
    for (states, 0..) |*st, other| {
        if (other == channel or st.active_region_id == state.no_region) continue;
        const live = &st.regions[st.active_region_id];
        if (r.start_addr <= live.end_addr and live.start_addr <= r.end_addr) return true;
    }
    return false;
}

/// ra8_dotf_set_region after the null and channel checks: stage `r` into
/// its slot and mark the slot armed.
pub fn set(states: []state.ChanState, channel: u8, r: *const state.Region) u16 {
    const err = validate(channel, r);
    if (err != ok) return err;
    if (overlaps(states, channel, r)) return conflict;
    const st = &states[channel];
    st.regions[r.region_id] = r.*;
    st.region_valid[r.region_id] = 1;
    return ok;
}

/// ra8_dotf_select_region after the channel check. End is written before
/// start so the end never sits below the start (FSP r_ospi_b.c; HUM
/// 45.3.2 CONVAREAD, 45.3.1 CONVAREAST).
pub fn select(st: *state.ChanState, region_id: u8, regs: anytype) u16 {
    if (region_id >= state.max_regions) return invalid_arg;
    if (st.region_valid[region_id] == 0) return invalid_state;
    const r = &st.regions[region_id];
    regs.writeEnd(r.end_addr & addr_mask);
    regs.writeStart(r.start_addr & addr_mask);
    st.active_region_id = region_id;
    return ok;
}

/// ra8_dotf_get_active_region after the null and channel checks.
pub fn active(st: *const state.ChanState) ?state.Region {
    if (st.active_region_id == state.no_region) return null;
    return st.regions[st.active_region_id];
}

// --- tests ---

const std = @import("std");
const test_sut = @This();

const FakeRegs = struct {
    log: [2]u32 = .{ 0, 0 },
    order: [2]u8 = .{ 0, 0 },
    n: usize = 0,
    pub fn writeEnd(self: *FakeRegs, v: u32) void {
        self.log[self.n] = v;
        self.order[self.n] = 'E';
        self.n += 1;
    }
    pub fn writeStart(self: *FakeRegs, v: u32) void {
        self.log[self.n] = v;
        self.order[self.n] = 'S';
        self.n += 1;
    }
};

fn fresh() [2]state.ChanState {
    var s: [2]state.ChanState = @splat(.{});
    for (&s) |*st| state.reset(st);
    return s;
}

const good0 = state.Region{ .start_addr = 0x8000_0000, .end_addr = 0x8000_F000, .region_id = 1 };

test "windows follow the XSPI pairing" {
    try std.testing.expectEqual(@as(u32, 0x8000_0000), test_sut.windowLo(0));
    try std.testing.expectEqual(@as(u32, 0x9FFF_FFFF), test_sut.windowHi(0));
    try std.testing.expectEqual(@as(u32, 0x7000_0000), test_sut.windowLo(1));
    try std.testing.expectEqual(@as(u32, 0x7FFF_FFFF), test_sut.windowHi(1));
}

test "validate rejects each bad field" {
    try std.testing.expectEqual(test_sut.ok, test_sut.validate(0, &good0));
    var r = good0;
    r.start_addr += 1;
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.validate(0, &r));
    r = good0;
    r.end_addr += 0x10;
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.validate(0, &r));
    r = good0;
    r.start_addr = 0x8001_0000;
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.validate(0, &r));
    r = good0;
    r.region_id = 4;
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.validate(0, &r));
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.validate(1, &good0));
}

test "set arms the slot; overlap with the other live region is a conflict" {
    var s = fresh();
    try std.testing.expectEqual(test_sut.ok, test_sut.set(&s, 0, &good0));
    try std.testing.expectEqual(@as(u8, 1), s[0].region_valid[1]);
    try std.testing.expectEqual(good0.end_addr, s[0].regions[1].end_addr);
    // Fabricated: channel 1 live over an address range that hits good0.
    s[1].regions[0] = .{ .start_addr = 0x8000_8000, .end_addr = 0x8001_0000 };
    s[1].active_region_id = 0;
    try std.testing.expect(test_sut.overlaps(&s, 0, &good0));
    s[0].region_valid[1] = 0;
    try std.testing.expectEqual(test_sut.conflict, test_sut.set(&s, 0, &good0));
    try std.testing.expectEqual(@as(u8, 0), s[0].region_valid[1]);
    // A channel never conflicts with itself.
    try std.testing.expect(!test_sut.overlaps(&s, 1, &s[1].regions[0]));
}

test "select writes end then start and records the active slot" {
    var s = fresh();
    var regs = FakeRegs{};
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.select(&s[0], 4, &regs));
    try std.testing.expectEqual(test_sut.invalid_state, test_sut.select(&s[0], 1, &regs));
    try std.testing.expectEqual(@as(?state.Region, null), test_sut.active(&s[0]));
    try std.testing.expectEqual(test_sut.ok, test_sut.set(&s, 0, &good0));
    try std.testing.expectEqual(test_sut.ok, test_sut.select(&s[0], 1, &regs));
    try std.testing.expectEqualSlices(u8, "ES", &regs.order);
    try std.testing.expectEqual([2]u32{ 0x8000_F000, 0x8000_0000 }, regs.log);
    try std.testing.expectEqual(@as(u8, 1), s[0].active_region_id);
    try std.testing.expectEqual(good0.start_addr, test_sut.active(&s[0]).?.start_addr);
}
