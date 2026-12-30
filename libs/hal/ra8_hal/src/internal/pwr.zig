//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Power-management glue: wake-source decode and the WUPEN0/WUPEN1
//! enables in the ICU block (0x4000_C000 + 0x1A0/0x1A4, HUM Ch 14.2.19-20,
//! RA8FW-570 / RA8FW-2455); HAL exports live in direct/pwr.zig.

const builtin = @import("builtin");

pub const icu_base: usize = 0x4000C000;
pub const system_base: usize = 0x4001E000;
pub const off_wupen0: usize = 0x1A0;
pub const off_wupen1: usize = 0x1A4;
pub const wupen_count: u8 = 2;
pub const wupen_bits: u8 = 32;

/// True in a freestanding image, false in a host test binary.
pub const on_target = builtin.os.tag == .freestanding;

/// A decoded `ra8_pwr_wake_t`: (register << 8) | bit.
pub const Wake = struct {
    reg: u1,
    bit: u5,

    pub fn decode(source: u16) ?Wake {
        const reg = source >> 8;
        const bit = source & 0xFF;
        if (reg >= wupen_count or bit >= wupen_bits) return null;
        return .{ .reg = @intCast(reg), .bit = @intCast(bit) };
    }

    pub fn mask(w: Wake) u32 {
        return @as(u32, 1) << w.bit;
    }
};

pub const Block = struct {
    base: usize = icu_base,

    fn wupen(b: Block, reg: u1) *volatile u32 {
        return @ptrFromInt(b.base + if (reg == 0) off_wupen0 else off_wupen1);
    }

    pub fn enable(b: Block, w: Wake) void {
        const p = b.wupen(w.reg);
        p.* = p.* | w.mask();
    }

    pub fn disable(b: Block, w: Wake) void {
        const p = b.wupen(w.reg);
        p.* = p.* & ~w.mask();
    }

    pub fn isEnabled(b: Block, w: Wake) bool {
        return (b.wupen(w.reg).* & w.mask()) != 0;
    }

    /// Software Standby needs at least one armed wake source.
    pub fn anyArmed(b: Block) bool {
        const w0 = b.wupen(0).*;
        const w1 = b.wupen(1).*;
        return w0 != 0 or w1 != 0;
    }

    /// Clear all wake-up interrupt enables (WUPEN0 and WUPEN1).
    pub fn clearAll(b: Block) void {
        b.wupen(0).* = 0;
        b.wupen(1).* = 0;
    }
};

/// Idle until the next interrupt; a no-op in a host test binary.
pub fn waitForInterrupt() void {
    if (!on_target) return;
    asm volatile ("wfi" ::: .{ .memory = true });
}

const std = @import("std");
const pwr = @This();

/// Host RAM standing in for the SYSTEM block up to WUPEN1.
const Fake = struct {
    words: [(pwr.off_wupen1 / 4) + 1]u32 = @splat(0),

    fn block(f: *Fake) pwr.Block {
        return .{ .base = @intFromPtr(&f.words) };
    }

    fn at(f: *Fake, off: usize) u32 {
        return f.words[off / 4];
    }
};

test "decode splits register and bit and rejects out-of-range sources" {
    const irq3 = pwr.Wake.decode(3).?;
    try std.testing.expectEqual(@as(u1, 0), irq3.reg);
    try std.testing.expectEqual(@as(u32, 1 << 3), irq3.mask());
    const agt1 = pwr.Wake.decode((1 << 8) | 1).?;
    try std.testing.expectEqual(@as(u1, 1), agt1.reg);
    try std.testing.expectEqual(@as(u5, 1), agt1.bit);
    try std.testing.expect(pwr.Wake.decode(2 << 8) == null);
    try std.testing.expect(pwr.Wake.decode(32) == null);
    try std.testing.expect(pwr.Wake.decode(0xFFFF) == null);
}

test "enable and disable touch only their bit in the right WUPEN" {
    var f = Fake{};
    f.words[pwr.off_wupen0 / 4] = 0x8000_0000;
    const b = f.block();
    b.enable(pwr.Wake.decode(24).?);
    try std.testing.expectEqual(@as(u32, 0x8100_0000), f.at(pwr.off_wupen0));
    b.enable(pwr.Wake.decode((1 << 8) | 2).?);
    try std.testing.expectEqual(@as(u32, 0x4), f.at(pwr.off_wupen1));
    b.disable(pwr.Wake.decode(24).?);
    try std.testing.expectEqual(@as(u32, 0x8000_0000), f.at(pwr.off_wupen0));
}

test "isEnabled reads back the bit" {
    var f = Fake{};
    const b = f.block();
    const w = pwr.Wake.decode(16).?;
    try std.testing.expect(!b.isEnabled(w));
    b.enable(w);
    try std.testing.expect(b.isEnabled(w));
}

test "anyArmed is false until either register has a bit" {
    var f = Fake{};
    const b = f.block();
    try std.testing.expect(!b.anyArmed());
    f.words[pwr.off_wupen1 / 4] = 1;
    try std.testing.expect(b.anyArmed());
}

test "waitForInterrupt is a no-op in a host test binary" {
    try std.testing.expect(!pwr.on_target);
    pwr.waitForInterrupt();
}
