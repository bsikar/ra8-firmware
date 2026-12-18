//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Graphics power domain bring-up (HUM Ch 11.2.14 PDCTRGD, Ch 9.2.18
//! MOCOCR). The ABI file maps the errors below to diagnostic log lines.

const prcr = @import("prcr.zig");
/// Re-exported for the host tests (the test module sees only this root).
pub const prcr_mod = prcr;

/// SYSC base (`k_ra8_lpm_sysc_base_addr`).
pub const base: usize = 0x4001E000;
pub const off_mococr: usize = 0x038;
pub const off_pdctrgd: usize = 0x110;
pub const off_prcr: usize = prcr.addr - base;
/// Bytes a host test buffer must cover.
pub const window_len: usize = off_prcr + 2;

/// STOP @ bit 0 in every oscillator control register.
pub const clock_stop_mask: u8 = 0x01;
/// PDCSF @ bit 6: control sequence busy.
pub const pdcsf_mask: u8 = 0x40;
/// PDPGSF @ bit 7: 1 = domain gated off.
pub const pdpgsf_mask: u8 = 0x80;
/// `k_ra8_lpm_pd_timeout_default`.
pub const timeout_default: u32 = 100_000;

/// Each failure edge of the C sequence, in order.
pub const Error = error{
    /// timeout_iters == 0.
    ZeroTimeout,
    /// PDCSF never cleared before PDDE was cleared.
    BusyBeforeOn,
    /// PDPGSF never read as set before PDDE was cleared.
    NotReady,
    /// PDCSF never cleared after PDDE was cleared.
    StuckAfterOn,
    /// PDPGSF never cleared after PDDE was cleared.
    StillGated,
};

pub const Outcome = enum { already_on, powered_on };

/// The SYSC block, by base address so host tests can use a buffer.
pub const Block = struct {
    base: usize,

    fn reg(block: Block, comptime T: type, off: usize) *volatile T {
        return @ptrFromInt(block.base + off);
    }

    pub fn pdctrgd(block: Block) *volatile u8 {
        return block.reg(u8, off_pdctrgd);
    }

    pub fn mococr(block: Block) *volatile u8 {
        return block.reg(u8, off_mococr);
    }

    pub fn prcrReg(block: Block) *volatile u16 {
        return block.reg(u16, off_prcr);
    }
};

/// Poll PDCTRGD until `mask` reads as `want_set`, at most `limit` reads.
fn waitFlag(block: Block, mask: u8, want_set: bool, limit: u32) bool {
    var i: u32 = 0;
    while (i < limit) : (i += 1) {
        if (((block.pdctrgd().* & mask) != 0) == want_set) return true;
    }
    return false;
}

fn enableMoco(block: Block) void {
    const window = prcr.open(block.prcrReg(), prcr.unlock_cgc);
    defer window.close();
    const r = block.mococr();
    r.* = r.* & ~clock_stop_mask;
}

fn clearPdde(block: Block) void {
    const window = prcr.open(block.prcrReg(), prcr.unlock_lpm);
    defer window.close();
    block.pdctrgd().* = 0;
}

/// `ra8_lpm_graphics_power_on`: idempotent when PDPGSF is already clear.
pub fn powerOn(block: Block, timeout_iters: u32) Error!Outcome {
    if (timeout_iters == 0) return error.ZeroTimeout;
    if ((block.pdctrgd().* & pdpgsf_mask) == 0) return .already_on;
    enableMoco(block);
    if (!waitFlag(block, pdcsf_mask, false, timeout_iters)) return error.BusyBeforeOn;
    if (!waitFlag(block, pdpgsf_mask, true, timeout_iters)) return error.NotReady;
    clearPdde(block);
    if (!waitFlag(block, pdcsf_mask, false, timeout_iters)) return error.StuckAfterOn;
    if (!waitFlag(block, pdpgsf_mask, false, timeout_iters)) return error.StillGated;
    return .powered_on;
}

// --- tests ---

const std = @import("std");
const gfx = @This();

const Fake = struct {
    words: [gfx.window_len / 4 + 1]u32 align(4) = @splat(0),

    fn block(f: *Fake) gfx.Block {
        return .{ .base = @intFromPtr(&f.words) };
    }
};

test "an already powered domain is a no-op" {
    var f = Fake{};
    const b = f.block();
    b.mococr().* = 0x01;
    try std.testing.expectEqual(gfx.Outcome.already_on, try gfx.powerOn(b, 10));
    try std.testing.expectEqual(@as(u8, 0x01), b.mococr().*);
    try std.testing.expectEqual(@as(u16, 0), b.prcrReg().*);
}

test "a gated domain starts MOCO, clears PDDE and re-locks PRCR" {
    var f = Fake{};
    const b = f.block();
    b.mococr().* = 0x01;
    b.pdctrgd().* = 0x81;
    try std.testing.expectEqual(gfx.Outcome.powered_on, try gfx.powerOn(b, 10));
    try std.testing.expectEqual(@as(u8, 0x00), b.mococr().*);
    try std.testing.expectEqual(@as(u8, 0x00), b.pdctrgd().*);
    try std.testing.expectEqual(@as(u16, 0xA500), b.prcrReg().*);
}

test "PDCSF stuck busy before power-on times out and leaves PDDE set" {
    var f = Fake{};
    const b = f.block();
    b.pdctrgd().* = 0xC1;
    try std.testing.expectError(error.BusyBeforeOn, gfx.powerOn(b, 5));
    try std.testing.expectEqual(@as(u8, 0xC1), b.pdctrgd().*);
}

test "zero timeout is rejected before any register is touched" {
    var f = Fake{};
    const b = f.block();
    b.pdctrgd().* = 0x81;
    b.mococr().* = 0x01;
    try std.testing.expectError(error.ZeroTimeout, gfx.powerOn(b, 0));
    try std.testing.expectEqual(@as(u8, 0x01), b.mococr().*);
}

test "waitFlag polls at most limit times and the PRCR unlock values match the C" {
    var f = Fake{};
    const b = f.block();
    b.pdctrgd().* = 0x40;
    try std.testing.expect(!gfx.waitFlag(b, gfx.pdcsf_mask, false, 3));
    try std.testing.expect(gfx.waitFlag(b, gfx.pdcsf_mask, true, 1));
    try std.testing.expectEqual(@as(u16, 0xA501), prcr.unlock_cgc);
    try std.testing.expectEqual(@as(u16, 0xA502), prcr.unlock_lpm);
    try std.testing.expectEqual(@as(usize, 0x3FA), gfx.off_prcr);
}
