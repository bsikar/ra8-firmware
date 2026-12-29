//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Reset-cause decode, flag clearing and reset-source masks (RA8FW-752).
//! Register access goes through `hw`, which takes
//! byte offsets from the SYSC base, so tests can use a plain register file.
//! HUM Ch 6.2 "Register Descriptions" (RSTSR0..3, SYRSTMSK0..2, RSTSAR).

pub const codes = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const null_ptr: u16 = 0x504;
};

pub const sysc_base: usize = 0x4001_E000;
pub const aircr_addr: usize = 0xE000_ED0C;
/// AIRCR VECTKEY (0x05FA << 16) | SYSRESETREQ: the software-reset request.
pub const aircr_reset: u32 = (0x05FA << 16) | 0x4;

pub const off = struct {
    pub const rstsr1: usize = 0x0C0;
    pub const rstsar: usize = 0x3C4;
    pub const prcr: usize = 0x3FA;
    pub const rstsr0: usize = 0xA40;
    pub const rstsr2: usize = 0xA44;
    pub const rstsr3: usize = 0xA48;
    pub const syrstmsk0: usize = 0xAD0;
    pub const syrstmsk1: usize = 0xAD4;
    pub const syrstmsk2: usize = 0xAD8;
};

/// Mirror of ra8_reset_raw_t.
pub const Raw = extern struct {
    rstsr0: u8 = 0,
    rstsr1: u32 = 0,
    rstsr2: u8 = 0,
    rstsr3: u8 = 0,
};

comptime {
    if (@sizeOf(Raw) != 12 or @offsetOf(Raw, "rstsr1") != 4 or @offsetOf(Raw, "rstsr2") != 8 or @offsetOf(Raw, "rstsr3") != 9)
        @compileError("Raw no longer matches ra8_reset_raw_t");
}

/// ra8_reset_cause_t values.
pub const cause = struct {
    pub const unknown: u8 = 0;
    pub const warm_start: u8 = 22;
};

const Flag = struct { mask: u32, cause: u8 };

/// RSTSR0 flags in priority order: PORF, LVD0/1/2/4/5RF, DPSRSTF.
const rstsr0_flags = [_]Flag{
    .{ .mask = 0x01, .cause = 1 }, .{ .mask = 0x02, .cause = 2 }, .{ .mask = 0x04, .cause = 3 },
    .{ .mask = 0x08, .cause = 4 }, .{ .mask = 0x20, .cause = 5 }, .{ .mask = 0x40, .cause = 6 },
    .{ .mask = 0x80, .cause = 7 },
};
/// RSTSR3 flags in priority order: CVMRF, OCPRF, TEMPRF.
const rstsr3_flags = [_]Flag{ .{ .mask = 0x01, .cause = 8 }, .{ .mask = 0x10, .cause = 9 }, .{ .mask = 0x80, .cause = 10 } };
/// RSTSR1 flags in priority order: IWDT, WDT0, SW, CLU0, LM0, BUSS, CM,
/// WDT1, CLU1, LM1, NW.
const rstsr1_flags = [_]Flag{
    .{ .mask = 0x1, .cause = 11 },      .{ .mask = 0x2, .cause = 12 },      .{ .mask = 0x4, .cause = 13 },
    .{ .mask = 0x10, .cause = 14 },     .{ .mask = 0x20, .cause = 15 },     .{ .mask = 0x400, .cause = 16 },
    .{ .mask = 0x4000, .cause = 17 },   .{ .mask = 0x20000, .cause = 18 },  .{ .mask = 0x100000, .cause = 19 },
    .{ .mask = 0x200000, .cause = 20 }, .{ .mask = 0x400000, .cause = 21 },
};

fn first(flags: []const Flag, value: u32) u8 {
    for (flags) |f| if (value & f.mask != 0) return f.cause;
    return cause.unknown;
}

pub fn readRaw(hw: anytype) Raw {
    return .{
        .rstsr0 = hw.read8(off.rstsr0),
        .rstsr1 = hw.read32(off.rstsr1),
        .rstsr2 = hw.read8(off.rstsr2),
        .rstsr3 = hw.read8(off.rstsr3),
    };
}

/// Primary cause: RSTSR0, then RSTSR3, then RSTSR1, then RSTSR2.CWSF.
pub fn decode(raw: Raw) u8 {
    const c0 = first(&rstsr0_flags, raw.rstsr0);
    if (c0 != cause.unknown) return c0;
    const c3 = first(&rstsr3_flags, raw.rstsr3);
    if (c3 != cause.unknown) return c3;
    const c1 = first(&rstsr1_flags, raw.rstsr1);
    if (c1 != cause.unknown) return c1;
    return if (raw.rstsr2 & 0x01 != 0) cause.warm_start else cause.unknown;
}

/// Valid W0C flag masks in RSTSR0 and RSTSR1 (HUM Ch 6.2.2-6.2.3 pp 256-261).
pub const rstsr0_w0c_mask: u8 = 0xEF;
pub const rstsr1_w0c_mask: u32 = 0x0072_4437;

/// mask bits 0..7 select RSTSR0 flags, bits 8..30 select RSTSR1 flags
/// (shifted down by 8), bit 31 sets RSTSR2.CWSF. RSTSR0/1 flags are W0C
/// after read: read first, then write 0 only to targeted flags and 1 to
/// un-cleared W0C flags so concurrent flags are never wiped. CWSF is set by
/// writing 1.
pub fn clear(hw: anytype, mask: u32) void {
    const c0: u8 = @truncate(mask & 0xFF);
    if (c0 != 0) {
        _ = hw.read8(off.rstsr0);
        hw.write8(off.rstsr0, rstsr0_w0c_mask & ~c0);
    }
    const c1 = (mask & 0x7FFF_FF00) >> 8;
    if (c1 != 0) {
        _ = hw.read32(off.rstsr1);
        hw.write32(off.rstsr1, rstsr1_w0c_mask & ~c1);
    }
    if (mask & 0x8000_0000 != 0) hw.write8(off.rstsr2, 0x01);
}

const Loc = struct { reg: usize, mask: u8 };

/// ra8_reset_source_t -> SYRSTMSKn bit; null for count and beyond.
pub fn sourceLoc(source: u8) ?Loc {
    const table = [_]Loc{
        .{ .reg = off.syrstmsk0, .mask = 0x01 }, .{ .reg = off.syrstmsk0, .mask = 0x02 },
        .{ .reg = off.syrstmsk0, .mask = 0x04 }, .{ .reg = off.syrstmsk0, .mask = 0x10 },
        .{ .reg = off.syrstmsk0, .mask = 0x20 }, .{ .reg = off.syrstmsk0, .mask = 0x40 },
        .{ .reg = off.syrstmsk0, .mask = 0x80 }, .{ .reg = off.syrstmsk1, .mask = 0x02 },
        .{ .reg = off.syrstmsk1, .mask = 0x10 }, .{ .reg = off.syrstmsk1, .mask = 0x20 },
        .{ .reg = off.syrstmsk2, .mask = 0x01 }, .{ .reg = off.syrstmsk2, .mask = 0x02 },
    };
    return if (source < table.len) table[source] else null;
}

const prcr_key: u16 = 0xA500;
const prcr_prc5: u16 = 0x0020;

/// Unlock PRCR.PRC5 (HUM Ch 11.2.18), set (disable) or clear (enable) the
/// mask bit, then relock PRC5 keeping the other PR bits.
pub fn setSourceMask(hw: anytype, loc: Loc, disable: bool) void {
    hw.write16(off.prcr, prcr_key | (hw.read16(off.prcr) & 0xFF) | prcr_prc5);
    const before = hw.read8(loc.reg);
    hw.write8(loc.reg, if (disable) before | loc.mask else before & ~loc.mask);
    hw.write16(off.prcr, prcr_key | (hw.read16(off.prcr) & 0xFF & ~prcr_prc5));
}

pub fn sourceMasked(hw: anytype, loc: Loc) bool {
    return hw.read8(loc.reg) & loc.mask != 0;
}

const std = @import("std");
const rs = @This();

const Regs = struct {
    bytes: [0xB00]u8 = @splat(0),
    prcr_writes: [4]u16 = undefined,
    nprcr: usize = 0,

    pub fn read8(self: *Regs, o: usize) u8 {
        return self.bytes[o];
    }
    pub fn write8(self: *Regs, o: usize, v: u8) void {
        self.bytes[o] = v;
    }
    pub fn read16(self: *Regs, o: usize) u16 {
        return std.mem.readInt(u16, self.bytes[o..][0..2], .little);
    }
    pub fn write16(self: *Regs, o: usize, v: u16) void {
        if (o == off.prcr) {
            self.prcr_writes[self.nprcr] = v;
            self.nprcr += 1;
        }
        std.mem.writeInt(u16, self.bytes[o..][0..2], v, .little);
    }
    pub fn read32(self: *Regs, o: usize) u32 {
        return std.mem.readInt(u32, self.bytes[o..][0..4], .little);
    }
    pub fn write32(self: *Regs, o: usize, v: u32) void {
        std.mem.writeInt(u32, self.bytes[o..][0..4], v, .little);
    }
};

test "Raw matches ra8_reset_raw_t and AIRCR carries VECTKEY plus SYSRESETREQ" {
    try std.testing.expectEqual(@as(usize, 12), @sizeOf(rs.Raw));
    try std.testing.expectEqual(@as(u32, 0x05FA_0004), rs.aircr_reset);
    try std.testing.expectEqual(@as(usize, 0xE000_ED0C), rs.aircr_addr);
}

test "readRaw reads RSTSR0..3 from their SYSC offsets" {
    var r = Regs{};
    r.write8(off.rstsr0, 0x11);
    r.write32(off.rstsr1, 0x0040_0004);
    r.write8(off.rstsr2, 0x01);
    r.write8(off.rstsr3, 0x80);
    const raw = rs.readRaw(&r);
    try std.testing.expectEqual(@as(u8, 0x11), raw.rstsr0);
    try std.testing.expectEqual(@as(u32, 0x0040_0004), raw.rstsr1);
    try std.testing.expectEqual(@as(u8, 0x01), raw.rstsr2);
    try std.testing.expectEqual(@as(u8, 0x80), raw.rstsr3);
}

test "decode priority: RSTSR0, then RSTSR3, then RSTSR1, then CWSF" {
    const all = rs.Raw{ .rstsr0 = 0x80, .rstsr1 = 0x1, .rstsr2 = 1, .rstsr3 = 0x10 };
    try std.testing.expectEqual(@as(u8, 7), rs.decode(all)); // DPSRSTF
    try std.testing.expectEqual(@as(u8, 1), rs.decode(.{ .rstsr0 = 0xFF })); // PORF first
    try std.testing.expectEqual(@as(u8, 5), rs.decode(.{ .rstsr0 = 0x20 })); // LVD4RF
    try std.testing.expectEqual(@as(u8, 9), rs.decode(.{ .rstsr1 = 0x1, .rstsr3 = 0x90 })); // OCPRF before TEMPRF
    try std.testing.expectEqual(@as(u8, 10), rs.decode(.{ .rstsr3 = 0x80 }));
    try std.testing.expectEqual(@as(u8, 11), rs.decode(.{ .rstsr1 = 0x7F_FFFF, .rstsr2 = 1 })); // IWDT
    try std.testing.expectEqual(@as(u8, 16), rs.decode(.{ .rstsr1 = 0x0040_0400 })); // BUSS before NW
    try std.testing.expectEqual(@as(u8, 21), rs.decode(.{ .rstsr1 = 0x0040_0000 }));
    try std.testing.expectEqual(rs.cause.warm_start, rs.decode(.{ .rstsr2 = 1 }));
    try std.testing.expectEqual(rs.cause.unknown, rs.decode(.{ .rstsr0 = 0x10, .rstsr1 = 0x8, .rstsr3 = 0x6E }));
}

test "clear writes W0C mask with 0 only on targeted RSTSR0/RSTSR1 flags and 1 to CWSF" {
    var r = Regs{};
    r.write8(off.rstsr0, 0x81);
    r.write32(off.rstsr1, 0x0020_0002);
    rs.clear(&r, 0x8000_0000 | (0x0020_0002 << 8) | 0x81);
    try std.testing.expectEqual(rs.rstsr0_w0c_mask & ~@as(u8, 0x81), r.read8(off.rstsr0));
    try std.testing.expectEqual(rs.rstsr1_w0c_mask & ~@as(u32, 0x0020_0002), r.read32(off.rstsr1));
    try std.testing.expectEqual(@as(u8, 0x01), r.read8(off.rstsr2));
}

test "clear with an empty mask writes nothing" {
    var r = Regs{};
    r.write8(off.rstsr0, 0xFF);
    r.write32(off.rstsr1, 0xFFFF_FFFF);
    rs.clear(&r, 0);
    try std.testing.expectEqual(@as(u8, 0xFF), r.read8(off.rstsr0));
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), r.read32(off.rstsr1));
    try std.testing.expectEqual(@as(u8, 0), r.read8(off.rstsr2));
}

test "sourceLoc maps every ra8_reset_source_t and rejects count" {
    const want = [_]rs.Loc{
        .{ .reg = off.syrstmsk0, .mask = 0x01 }, .{ .reg = off.syrstmsk0, .mask = 0x02 },
        .{ .reg = off.syrstmsk0, .mask = 0x04 }, .{ .reg = off.syrstmsk0, .mask = 0x10 },
        .{ .reg = off.syrstmsk0, .mask = 0x20 }, .{ .reg = off.syrstmsk0, .mask = 0x40 },
        .{ .reg = off.syrstmsk0, .mask = 0x80 }, .{ .reg = off.syrstmsk1, .mask = 0x02 },
        .{ .reg = off.syrstmsk1, .mask = 0x10 }, .{ .reg = off.syrstmsk1, .mask = 0x20 },
        .{ .reg = off.syrstmsk2, .mask = 0x01 }, .{ .reg = off.syrstmsk2, .mask = 0x02 },
    };
    for (want, 0..) |w, i| try std.testing.expectEqual(w, rs.sourceLoc(@intCast(i)).?);
    try std.testing.expect(rs.sourceLoc(12) == null);
    try std.testing.expect(rs.sourceLoc(255) == null);
}

test "setSourceMask unlocks PRC5, flips only the bit, relocks keeping PR bits" {
    var r = Regs{};
    r.write16(off.prcr, 0x0003);
    r.nprcr = 0;
    r.write8(off.syrstmsk1, 0x41);
    const loc = rs.sourceLoc(8).?; // CLU1
    rs.setSourceMask(&r, loc, true);
    try std.testing.expectEqual(@as(u8, 0x51), r.read8(off.syrstmsk1));
    try std.testing.expect(rs.sourceMasked(&r, loc));
    try std.testing.expectEqual(@as(usize, 2), r.nprcr);
    try std.testing.expectEqual(@as(u16, 0xA523), r.prcr_writes[0]);
    try std.testing.expectEqual(@as(u16, 0xA503), r.prcr_writes[1]);
    rs.setSourceMask(&r, loc, false);
    try std.testing.expectEqual(@as(u8, 0x41), r.read8(off.syrstmsk1));
    try std.testing.expect(!rs.sourceMasked(&r, loc));
}
