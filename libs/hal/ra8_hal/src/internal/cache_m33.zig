//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure CPU1 (Cortex-M33) 16 KB C-Cache + 16 KB S-Cache driver (`RA8FW-2469`).

const std = @import("std");
const r = @import("ra8_regs").cache_m33;
const mmio_bus = @import("mmio_bus.zig");

pub const base_addr: usize = r.ra8_cache_m33_base_addr;
pub const DefaultHw = mmio_bus.FixedMmio(base_addr);

pub fn defaultHw() DefaultHw {
    return .{};
}

pub const ok: u16 = 0;
pub const hw_timeout: u16 = 0x203;
pub const flush_poll_limit: u32 = 100_000;

fn flushReg(hw: anytype, off_fct: usize) u16 {
    hw.write32(off_fct, r.fct_fc);
    var i: u32 = 0;
    while (i < flush_poll_limit) : (i += 1) {
        if ((hw.read32(off_fct) & r.fct_fc) == 0) return ok;
    }
    return hw_timeout;
}

pub fn flushCCache(hw: anytype) u16 {
    return flushReg(hw, r.off_ccafct);
}

pub fn flushSCache(hw: anytype) u16 {
    return flushReg(hw, r.off_scafct);
}

pub fn enableCCache(hw: anytype) u16 {
    const e = flushCCache(hw);
    if (e != ok) return e;
    hw.write32(r.off_ccactl, r.ctl_enc);
    return ok;
}

pub fn disableCCache(hw: anytype) void {
    hw.write32(r.off_ccactl, 0);
}

pub fn enableSCache(hw: anytype) u16 {
    const e = flushSCache(hw);
    if (e != ok) return e;
    hw.write32(r.off_scactl, r.ctl_enc);
    return ok;
}

pub fn disableSCache(hw: anytype) void {
    hw.write32(r.off_scactl, 0);
}

pub fn enableAll(hw: anytype) u16 {
    const e1 = enableCCache(hw);
    if (e1 != ok) return e1;
    return enableSCache(hw);
}

pub fn flushAll(hw: anytype) u16 {
    const e1 = flushCCache(hw);
    if (e1 != ok) return e1;
    return flushSCache(hw);
}

pub fn flushCCacheHw() u16 {
    return flushCCache(defaultHw());
}

pub fn flushSCacheHw() u16 {
    return flushSCache(defaultHw());
}

pub fn enableCCacheHw() u16 {
    return enableCCache(defaultHw());
}

pub fn disableCCacheHw() void {
    disableCCache(defaultHw());
}

pub fn enableSCacheHw() u16 {
    return enableSCache(defaultHw());
}

pub fn disableSCacheHw() void {
    disableSCache(defaultHw());
}

pub fn enableAllHw() u16 {
    return enableAll(defaultHw());
}

pub fn flushAllHw() u16 {
    return flushAll(defaultHw());
}

const MockHw = struct {
    regs: [0x30]u32 = @splat(0),
    auto_clear_flush: bool = true,
    flush_count: u32 = 0,
    pub fn read32(self: *const MockHw, off: usize) u32 {
        return self.regs[off / 4];
    }
    pub fn write32(self: *MockHw, off: usize, v: u32) void {
        if (off == r.off_ccafct or off == r.off_scafct) {
            self.flush_count += 1;
            self.regs[off / 4] = if (self.auto_clear_flush) 0 else v;
            return;
        }
        self.regs[off / 4] = v;
    }
};

test "cache_m33 flushes before enabling C-Cache and S-Cache" {
    var hw = MockHw{};
    try std.testing.expectEqual(ok, enableAll(&hw));
    try std.testing.expectEqual(@as(u32, 2), hw.flush_count);
    try std.testing.expectEqual(r.ctl_enc, hw.read32(r.off_ccactl));
    try std.testing.expectEqual(r.ctl_enc, hw.read32(r.off_scactl));
    try std.testing.expectEqual(ok, flushAll(&hw));
    try std.testing.expectEqual(@as(u32, 4), hw.flush_count);
    disableCCache(&hw);
    disableSCache(&hw);
    try std.testing.expectEqual(@as(u32, 0), hw.read32(r.off_ccactl));
    try std.testing.expectEqual(@as(u32, 0), hw.read32(r.off_scactl));
}

test "cache_m33 default MMIO binder exposes canonical base and zero-size FixedMmio" {
    try std.testing.expectEqual(@as(usize, 0x4001_C000), base_addr);
    try std.testing.expectEqual(@as(usize, 0), @sizeOf(DefaultHw));
    _ = defaultHw();
    try std.testing.expect(@hasDecl(@This(), "enableAllHw"));
    try std.testing.expect(@hasDecl(@This(), "flushAllHw"));
}
