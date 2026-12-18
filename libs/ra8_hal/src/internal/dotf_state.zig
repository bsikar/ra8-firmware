//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! DOTF per-channel software state (RA8FW-835, was part of ra8_dotf.c). The
//! layout matches the old ra8_dotf_chan_state_t (the C tests still see it
//! only through the API); the table is exported from src/dotf_state_abi.zig.

pub const max_regions = 4;
pub const iv_words = 4;
pub const no_region: u8 = 0xFF;
pub const reg00_disable: u32 = 0;
/// k_ra8_dotf_key_size_128 (REG00 key-size field, FSP default).
pub const key_size_128: u32 = 0x0200_0000;
/// k_ra8_dotf_sca_standard.
pub const sca_standard: u8 = 1;

/// ra8_dotf_region_t.
pub const Region = extern struct {
    start_addr: u32 = 0,
    end_addr: u32 = 0,
    key_index: u8 = 0,
    region_id: u8 = 0,
};

/// ra8_dotf_key_handle_t; `size` is the u32-backed ra8_dotf_key_size_t.
pub const KeyHandle = extern struct {
    size: u32 = 0,
    key_index: u8 = 0,
    valid: u8 = 0,
    words: [8]u32 = @splat(0),
};

/// ra8_dotf_chan_state_t.
pub const ChanState = extern struct {
    regions: [max_regions]Region = @splat(.{}),
    region_valid: [max_regions]u8 = @splat(0),
    active_region_id: u8 = 0,
    key: KeyHandle = .{},
    iv_cache: [iv_words]u32 = @splat(0),
    iv_valid: u8 = 0,
    cached_key_size: u32 = 0,
    cached_sca: u8 = 0,
    enabled: u8 = 0,
};

comptime {
    // Measured from the C struct with offsetof (same on host and ARM).
    if (@sizeOf(Region) != 12 or @sizeOf(KeyHandle) != 40) @compileError("dotf leaf layout");
    if (@sizeOf(ChanState) != 124) @compileError("dotf state size");
    if (@offsetOf(ChanState, "region_valid") != 48 or @offsetOf(ChanState, "key") != 56 or
        @offsetOf(ChanState, "iv_valid") != 112 or @offsetOf(ChanState, "cached_key_size") != 116 or
        @offsetOf(ChanState, "enabled") != 121) @compileError("dotf state offsets");
}

/// Clearing REG00 wipes the AES enable and status bits, so the channel is
/// no longer armed. HUM Ch 45.3 "Register Descriptions" p 3049.
pub fn clearStatus(reg: anytype, st: *ChanState) void {
    reg.write(reg00_disable);
    st.enabled = 0;
}

/// internal_state_reset: every slot disarmed, no active region, a cleared
/// 128-bit key, no IV, standard side-channel level, channel disarmed.
pub fn reset(st: *ChanState) void {
    st.* = .{
        .active_region_id = no_region,
        .key = .{ .size = key_size_128 },
        .cached_key_size = key_size_128,
        .cached_sca = sca_standard,
    };
}

// --- tests ---

const std = @import("std");
const test_sut = @This();

const FakeReg = struct {
    value: u32 = 0xFFFF_FFFF,
    writes: u32 = 0,
    pub fn write(self: *FakeReg, v: u32) void {
        self.value = v;
        self.writes += 1;
    }
};

test "layout matches ra8_dotf_chan_state_t" {
    try std.testing.expectEqual(@as(usize, 124), @sizeOf(test_sut.ChanState));
    try std.testing.expectEqual(@as(usize, 52), @offsetOf(test_sut.ChanState, "active_region_id"));
    try std.testing.expectEqual(@as(usize, 96), @offsetOf(test_sut.ChanState, "iv_cache"));
    try std.testing.expectEqual(@as(usize, 120), @offsetOf(test_sut.ChanState, "cached_sca"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(test_sut.KeyHandle, "words"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(test_sut.Region, "key_index"));
}

test "default state is all zero, like the C static" {
    const st = test_sut.ChanState{};
    const bytes = std.mem.asBytes(&st);
    for (bytes, 0..) |b, i| {
        if (i >= 53 and i < 56) continue; // padding
        if (i >= 113 and i < 116) continue;
        if (i >= 122) continue;
        try std.testing.expectEqual(@as(u8, 0), b);
    }
}

test "clearStatus zeroes REG00 once and disarms only enabled" {
    var reg = FakeReg{};
    var st = test_sut.ChanState{};
    st.enabled = 1;
    st.iv_valid = 1;
    st.active_region_id = 2;
    test_sut.clearStatus(&reg, &st);
    try std.testing.expectEqual(@as(u32, 0), reg.value);
    try std.testing.expectEqual(@as(u32, 1), reg.writes);
    try std.testing.expectEqual(@as(u8, 0), st.enabled);
    try std.testing.expectEqual(@as(u8, 1), st.iv_valid);
    try std.testing.expectEqual(@as(u8, 2), st.active_region_id);
}

test "reset matches internal_state_reset" {
    var st = test_sut.ChanState{};
    st.enabled = 1;
    st.iv_valid = 1;
    st.region_valid[3] = 1;
    st.regions[3].end_addr = 0x1FFF;
    st.key.words[7] = 0xDEAD;
    st.key.valid = 1;
    test_sut.reset(&st);
    try std.testing.expectEqual(test_sut.no_region, st.active_region_id);
    try std.testing.expectEqual(test_sut.key_size_128, st.key.size);
    try std.testing.expectEqual(test_sut.key_size_128, st.cached_key_size);
    try std.testing.expectEqual(test_sut.sca_standard, st.cached_sca);
    try std.testing.expectEqual(@as(u8, 0), st.enabled);
    try std.testing.expectEqual(@as(u8, 0), st.iv_valid);
    try std.testing.expectEqual(@as(u8, 0), st.region_valid[3]);
    try std.testing.expectEqual(@as(u32, 0), st.regions[3].end_addr);
    try std.testing.expectEqual(@as(u32, 0), st.key.words[7]);
    try std.testing.expectEqual(@as(u8, 0), st.key.valid);
}
