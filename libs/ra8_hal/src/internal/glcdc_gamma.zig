//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GLCDC gamma correction (inc/ra8_glcdc.h, RA8FW-545): the per-channel
//! LUT/AREA tables and the OUT_GAMSW switch. HUM Ch 63 "GLCDC" p 3789-3793.

pub const base: usize = 0x40342000;

/// GAM[0..2] block offsets (red, green, blue), 64 bytes each: LUT[8] then AREA[8].
pub const off_gam = [ch_count]usize{ 0x1300, 0x1340, 0x1380 };
pub const off_area: usize = 0x20;
pub const off_out_gamsw: usize = 0x13D8;

pub const ch_count: u8 = 3;
pub const lut_depth: u8 = 16;
pub const reg_count: usize = lut_depth / 2;

const gain_h_shift: u5 = 16;
const gain_l_mask: u32 = 0x7FF;
const area_h_shift: u5 = 16;
const area_l_mask: u32 = 0x3FF;
pub const gamsw_gamon: u32 = 1;

pub const Error = error{ ChannelOutOfRange, BadCount };

/// The GLCDC register window; host tests point `base` at a fake block.
pub const Window = struct {
    base: usize,

    fn reg(w: Window, offset: usize) *volatile u32 {
        return @ptrFromInt(w.base + offset);
    }
};

pub fn validate(channel: u8, count: u8) Error!void {
    if (channel >= ch_count) return error.ChannelOutOfRange;
    if (count != lut_depth) return error.BadCount;
}

/// Pack entries 2i and 2i+1: (hi << shift) | (lo & mask), as the C does.
pub fn pack(table: *const [lut_depth]u16, i: usize, shift: u5, mask: u32) u32 {
    return (@as(u32, table[2 * i]) << shift) | (@as(u32, table[2 * i + 1]) & mask);
}

/// HUM "GAMx_LUTn" p 3790 then "GAMx_AREAn" p 3793. `channel` is validated.
pub fn writeTables(w: Window, channel: u8, gain: *const [lut_depth]u16, threshold: *const [lut_depth]u16) void {
    const block = off_gam[channel];
    for (0..reg_count) |i| w.reg(block + 4 * i).* = pack(gain, i, gain_h_shift, gain_l_mask);
    for (0..reg_count) |i| w.reg(block + off_area + 4 * i).* = pack(threshold, i, area_h_shift, area_l_mask);
}

/// HUM "OUT_GAMSW Gamma Correction Block Switch Register" p 3789.
pub fn setEnable(w: Window, enable: bool) void {
    w.reg(off_out_gamsw).* = if (enable) gamsw_gamon else 0;
}

// --- tests ---

const std = @import("std");
const test_sut = @This();

var regs: [0x1400 / 4]u32 = undefined;

fn fake() test_sut.Window {
    @memset(&regs, 0xDEADBEEF);
    return .{ .base = @intFromPtr(&regs) };
}

fn at(offset: usize) u32 {
    return regs[offset / 4];
}

fn ramp(start: u16) [test_sut.lut_depth]u16 {
    var t: [test_sut.lut_depth]u16 = undefined;
    for (&t, 0..) |*v, i| v.* = start + @as(u16, @intCast(i));
    return t;
}

test "validate takes channels 0..2 and only a count of 16" {
    try test_sut.validate(0, 16);
    try test_sut.validate(2, 16);
    try std.testing.expectError(error.ChannelOutOfRange, test_sut.validate(3, 16));
    try std.testing.expectError(error.BadCount, test_sut.validate(1, 15));
    try std.testing.expectError(error.BadCount, test_sut.validate(1, 17));
}

test "pack puts entry 2i high and masks only entry 2i+1" {
    var t = ramp(0);
    t[0] = 0xFFFF;
    t[1] = 0xFFFF;
    try std.testing.expectEqual(@as(u32, 0xFFFF07FF), test_sut.pack(&t, 0, test_sut.gain_h_shift, test_sut.gain_l_mask));
    try std.testing.expectEqual(@as(u32, 0xFFFF03FF), test_sut.pack(&t, 0, test_sut.area_h_shift, test_sut.area_l_mask));
    try std.testing.expectEqual(@as(u32, 0x0002_0003), test_sut.pack(&t, 1, 16, 0x7FF));
}

test "writeTables fills the green block's LUT then AREA and nothing else" {
    const w = fake();
    const gain = ramp(0x100);
    const threshold = ramp(0x20);
    test_sut.writeTables(w, 1, &gain, &threshold);
    for (0..test_sut.reg_count) |i| {
        try std.testing.expectEqual(test_sut.pack(&gain, i, 16, 0x7FF), at(0x1340 + 4 * i));
        try std.testing.expectEqual(test_sut.pack(&threshold, i, 16, 0x3FF), at(0x1360 + 4 * i));
    }
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), at(0x1300));
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), at(0x133C));
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), at(0x1380));
}

test "writeTables addresses red and blue at 0x1300 and 0x1380" {
    const w = fake();
    const t = ramp(1);
    test_sut.writeTables(w, 0, &t, &t);
    try std.testing.expectEqual(@as(u32, 0x0001_0002), at(0x1300));
    test_sut.writeTables(w, 2, &t, &t);
    try std.testing.expectEqual(@as(u32, 0x000F_0010), at(0x13BC));
}

test "setEnable writes GAMON or zero to OUT_GAMSW" {
    const w = fake();
    test_sut.setEnable(w, true);
    try std.testing.expectEqual(@as(u32, 1), at(0x13D8));
    test_sut.setEnable(w, false);
    try std.testing.expectEqual(@as(u32, 0), at(0x13D8));
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), at(0x13D4));
}
