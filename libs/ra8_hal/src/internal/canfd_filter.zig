//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ra8_canfd_filter_set: one acceptance-filter slot at a global index
//! (RA8FW-862, was part of ra8_canfd.c). Exports live in
//! src/canfd_filter_abi.zig.

const afl = @import("canfd_afl.zig");

/// 16 pages x 16 slots (`k_ra8_canfd_afl_total`, `k_ra8_canfd_afl_per_page`).
pub const per_page: u16 = 16;
pub const total: u16 = per_page * 16;
/// `k_ra8_canfd_dlc_max`.
pub const dlc_max: u8 = 15;
/// CFDGAFLM.GAFLLB, bit 29 (`k_ra8_gaflm_bit_gafllb`).
pub const gafllb: u32 = 1 << 29;
/// GAFLP1 DLC[31:28] (`k_ra8_canfd_ptr_shift_dlc`, `k_ra8_canfd_ptr_mask_dlc`).
pub const dlc_shift: u5 = 28;
pub const dlc_mask: u32 = 0xF;

/// `k_ra8_gctr_value_operation`, `k_ra8_gctr_value_reset`.
pub const GlobalMode = enum(u32) { operation = 0, reset = 1 };

pub const Error = error{InvalidArg};

pub fn validate(id: u16, accept_id: u32, dlc: u8) Error!void {
    if (id >= total or dlc > dlc_max) return error.InvalidArg;
    if (accept_id & ~afl.id_ext_mask != 0) return error.InvalidArg;
}

/// RNC0 raised to `id + 1` when `id` is on page 0 and above the current count.
fn rnc0With(cfg0: u32, id: u16) ?u32 {
    if (id >= per_page) return null;
    const cur = (cfg0 >> afl.cfg0_rnc0_shift) & afl.cfg0_rnc0_mask;
    const want = (@as(u32, id) + 1) & afl.cfg0_rnc0_mask;
    if (cur >= want) return null;
    return afl.cfg0With(cfg0, @intCast(want));
}

pub fn p1Word(dlc: u8) u32 {
    return ((@as(u32, dlc) & dlc_mask) << dlc_shift) | afl.gaflp1_fdp0;
}

/// Global reset, bump RNC0, write the slot through the unlocked AFL window,
/// back to global operation, re-enable RX FIFO0 (GL_RESET cleared RFE).
/// `hw` provides globalMode, read, write and enableRxFifo0.
pub fn set(hw: anytype, id: u16, accept_id: u32, mask: u32, dlc: u8) Error!u16 {
    try validate(id, accept_id, dlc);
    const reset_err = hw.globalMode(.reset);
    if (reset_err != 0) return reset_err;
    if (rnc0With(hw.read(afl.off_cfg0), id)) |cfg0| hw.write(afl.off_cfg0, cfg0);
    const page: u32 = id / per_page;
    const slot = afl.off_gafl + @as(usize, id % per_page) * afl.gafl_stride;
    hw.write(afl.off_ectr, (page & afl.ectr_aflpn_mask) | afl.ectr_afldae);
    hw.write(slot + 0x0, accept_id);
    hw.write(slot + 0x4, mask | gafllb);
    hw.write(slot + 0x8, 0);
    hw.write(slot + 0xC, p1Word(dlc));
    hw.write(afl.off_ectr, 0);
    const op_err = hw.globalMode(.operation);
    if (op_err != 0) return op_err;
    hw.enableRxFifo0();
    return 0;
}

// --- tests ---

const std = @import("std");
const test_sut = @This();

const Fake = struct {
    regs: [0x240 / 4]u32 = @splat(0),
    reset_err: u16 = 0,
    op_err: u16 = 0,
    trail: [32]u8 = undefined,
    n: usize = 0,

    fn mark(self: *Fake, c: u8) void {
        self.trail[self.n] = c;
        self.n += 1;
    }
    pub fn globalMode(self: *Fake, mode: test_sut.GlobalMode) u16 {
        self.mark(if (mode == .reset) 'R' else 'O');
        return if (mode == .reset) self.reset_err else self.op_err;
    }
    pub fn read(self: *Fake, off: usize) u32 {
        return self.regs[off / 4];
    }
    pub fn write(self: *Fake, off: usize, v: u32) void {
        self.mark('w');
        self.regs[off / 4] = v;
    }
    pub fn enableRxFifo0(self: *Fake) void {
        self.mark('F');
    }
};

test "validate rejects id, dlc and accept_id out of range" {
    try std.testing.expectError(error.InvalidArg, test_sut.validate(256, 0, 0));
    try std.testing.expectError(error.InvalidArg, test_sut.validate(0, 0, 16));
    try std.testing.expectError(error.InvalidArg, test_sut.validate(0, 0x2000_0000, 0));
    try test_sut.validate(255, 0x1FFF_FFFF, 15);
}

test "rnc0With only raises page-0 counts" {
    try std.testing.expectEqual(@as(?u32, 3 << 16), test_sut.rnc0With(0, 2));
    try std.testing.expectEqual(@as(?u32, null), test_sut.rnc0With(5 << 16, 2));
    try std.testing.expectEqual(@as(?u32, null), test_sut.rnc0With(0, 16));
    try std.testing.expectEqual(@as(?u32, (0xA0 & ~@as(u32, 0x1F << 16)) | (1 << 16)), test_sut.rnc0With(0xA0, 0));
}

test "set on page 0 writes RNC0, window, slot, then resumes and re-arms FIFO0" {
    var f = Fake{};
    try std.testing.expectEqual(@as(u16, 0), try test_sut.set(&f, 3, 0x123, 0x7FF, 8));
    try std.testing.expectEqualStrings("RwwwwwwwOF", f.trail[0..f.n]);
    try std.testing.expectEqual(@as(u32, 4 << 16), f.regs[0x2C / 4]);
    try std.testing.expectEqual(@as(u32, 0), f.regs[0x28 / 4]);
    const s = (0x120 + 3 * 16) / 4;
    try std.testing.expectEqual(@as(u32, 0x123), f.regs[s]);
    try std.testing.expectEqual(@as(u32, 0x7FF | (1 << 29)), f.regs[s + 1]);
    try std.testing.expectEqual(@as(u32, (8 << 28) | 1), f.regs[s + 3]);
}

test "set on a later page leaves RNC0 and selects the page" {
    var f = Fake{};
    _ = try test_sut.set(&f, 37, 1, 0, 0);
    try std.testing.expectEqualStrings("RwwwwwwOF", f.trail[0..f.n]);
    try std.testing.expectEqual(@as(u32, 0), f.regs[0x2C / 4]);
    try std.testing.expectEqual(@as(u32, 1), f.regs[(0x120 + 5 * 16) / 4]);
}

test "set reports global-mode failures and stops" {
    var f = Fake{ .reset_err = 0x203 };
    try std.testing.expectEqual(@as(u16, 0x203), try test_sut.set(&f, 0, 0, 0, 0));
    try std.testing.expectEqualStrings("R", f.trail[0..f.n]);
    var g = Fake{ .op_err = 0x203 };
    try std.testing.expectEqual(@as(u16, 0x203), try test_sut.set(&g, 0, 0, 0, 0));
    try std.testing.expectEqual(@as(u8, 'O'), g.trail[g.n - 1]);
}
