//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Cortex-M85 L1 cache maintenance (RA8FW-612), behind ra8_cache.
//! `hw` provides read32/write32(addr) on the SCB cache registers,
//! dsb(), isb() and err(msg).

pub const ok: u16 = 0;
pub const null_ptr: u16 = 0x504;

pub const ccr: usize = 0xE000_ED14;
pub const ctr: usize = 0xE000_ED7C;
const ccsidr: usize = 0xE000_ED80;
const csselr: usize = 0xE000_ED84;
const iciallu: usize = 0xE000_EF50;
pub const dcimvac: usize = 0xE000_EF5C;
pub const dcisw: usize = 0xE000_EF60;
pub const dccmvac: usize = 0xE000_EF68;
pub const dccimvac: usize = 0xE000_EF70;
const dccisw: usize = 0xE000_EF74;

pub const word_bytes: u32 = 4;
pub const ccr_ic: u32 = 1 << 17;
pub const ccr_dc: u32 = 1 << 16;

pub fn lineBytes(hw: anytype) u32 {
    const dmin: u5 = @intCast((hw.read32(ctr) >> 16) & 0xF);
    return word_bytes << dmin;
}

pub const Span = struct { start: usize, lines: u32 };

/// Line-aligned start and line count covering [addr, addr + size), saturating
/// at the top of the address space so MVA maintenance never wraps to 0x0.
pub fn span(addr: usize, size: u32, line: u32) Span {
    if (size == 0 or line == 0) return .{ .start = addr, .lines = 0 };
    const mask: usize = @as(usize, line) -% 1;
    const start = addr & ~mask;
    const end_res = @addWithOverflow(addr, @as(usize, size - 1));
    const last_byte: usize = if (end_res[1] != 0) ~@as(usize, 0) else end_res[0];
    const last = last_byte & ~mask;
    return .{ .start = start, .lines = @as(u32, @truncate((last - start) / line)) + 1 };
}

pub fn maintainRange(hw: anytype, addr: usize, size: u32, reg: usize) u16 {
    if (addr == 0) {
        hw.err("maintain: addr");
        return null_ptr;
    }
    if (size == 0) return ok;
    const line = lineBytes(hw);
    const s = span(addr, size, line);
    hw.dsb();
    var i: u32 = 0;
    while (i < s.lines) : (i += 1) {
        hw.write32(reg, @truncate(s.start +% @as(usize, i) * line));
    }
    hw.dsb();
    hw.isb();
    return ok;
}

/// Apply a set/way op to every line of the L1 D-cache, as the C did:
/// both counters run down to 0 inclusive.
pub fn setwayAll(hw: anytype, op_reg: usize) void {
    hw.write32(csselr, 0);
    hw.dsb();
    hw.isb();
    const id = hw.read32(ccsidr);
    if (id == 0 or id == 0xFFFF_FFFF) return;
    const line_shift: u5 = @intCast((id & 0x7) + 4);
    const max_way: u32 = (id >> 3) & 0x3FF;
    const way_shift: u5 = if (max_way == 0) 0 else @intCast(@clz(max_way));
    var sets: u32 = (id >> 13) & 0x7FFF;
    while (true) {
        var ways: u32 = max_way;
        while (true) {
            hw.write32(op_reg, (sets << line_shift) | (ways << way_shift));
            if (ways == 0) break;
            ways -= 1;
        }
        if (sets == 0) break;
        sets -= 1;
    }
    hw.dsb();
    hw.isb();
}

pub fn icacheInvalidateAll(hw: anytype) void {
    hw.dsb();
    hw.isb();
    hw.write32(iciallu, 0);
    hw.dsb();
    hw.isb();
}

pub fn icacheEnable(hw: anytype) void {
    icacheInvalidateAll(hw);
    hw.write32(ccr, hw.read32(ccr) | ccr_ic);
    hw.dsb();
    hw.isb();
}

pub fn icacheDisable(hw: anytype) void {
    hw.dsb();
    hw.isb();
    hw.write32(ccr, hw.read32(ccr) & ~ccr_ic);
    hw.dsb();
    hw.isb();
    hw.write32(iciallu, 0);
    hw.dsb();
    hw.isb();
}

pub fn dcacheEnable(hw: anytype) void {
    // If CCR.DC is already set, running DCISW would silently discard live
    // dirty cache lines (RA8FW-2229). Return without invalidating.
    if ((hw.read32(ccr) & ccr_dc) != 0) return;
    hw.dsb();
    hw.isb();
    setwayAll(hw, dcisw);
    hw.write32(ccr, hw.read32(ccr) | ccr_dc);
    hw.dsb();
    hw.isb();
}

pub fn dcacheDisable(hw: anytype) void {
    hw.write32(ccr, hw.read32(ccr) & ~ccr_dc);
    hw.dsb();
    hw.isb();
    setwayAll(hw, dccisw);
}

const std = @import("std");
const test_sut = @This();

const Op = struct { kind: u8, addr: usize = 0, value: u32 = 0 };

const Fake = struct {
    ctr_val: u32 = 3 << 16,
    ccsidr_val: u32 = 0,
    ccr_val: u32 = 0,
    log: [256]Op = undefined,
    n: usize = 0,
    errors: usize = 0,
    last_err: []const u8 = "",

    fn push(self: *Fake, op: Op) void {
        if (self.n < self.log.len) self.log[self.n] = op;
        self.n += 1;
    }
    pub fn read32(self: *Fake, addr: usize) u32 {
        return switch (addr) {
            test_sut.ctr => self.ctr_val,
            test_sut.ccsidr => self.ccsidr_val,
            test_sut.ccr => self.ccr_val,
            else => 0,
        };
    }
    pub fn write32(self: *Fake, addr: usize, v: u32) void {
        if (addr == test_sut.ccr) self.ccr_val = v;
        self.push(.{ .kind = 'w', .addr = addr, .value = v });
    }
    pub fn dsb(self: *Fake) void {
        self.push(.{ .kind = 'd' });
    }
    pub fn isb(self: *Fake) void {
        self.push(.{ .kind = 'i' });
    }
    pub fn err(self: *Fake, msg: [:0]const u8) void {
        self.errors += 1;
        self.last_err = msg;
    }
    fn kinds(self: *Fake, buf: []u8) []const u8 {
        for (self.log[0..self.n], 0..) |op, i| buf[i] = op.kind;
        return buf[0..self.n];
    }
};

test "line bytes come from CTR.DminLine" {
    var f = Fake{};
    try std.testing.expectEqual(@as(u32, 32), test_sut.lineBytes(&f));
    f.ctr_val = 0xFFFF_FFFF;
    try std.testing.expectEqual(@as(u32, 4 << 15), test_sut.lineBytes(&f));
}

test "span aligns both ends to the line" {
    const s = test_sut.span(0x2000_0010, 0x40, 32);
    try std.testing.expectEqual(@as(usize, 0x2000_0000), s.start);
    try std.testing.expectEqual(@as(u32, 3), s.lines);
    try std.testing.expectEqual(@as(u32, 1), test_sut.span(0x100, 1, 32).lines);
    try std.testing.expectEqual(@as(u32, 1), test_sut.span(0x100, 32, 32).lines);
}

test "range null logs and returns null_ptr, size 0 touches nothing" {
    var f = Fake{};
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.maintainRange(&f, 0, 4, test_sut.dccmvac));
    try std.testing.expectEqualStrings("maintain: addr", f.last_err);
    try std.testing.expectEqual(test_sut.ok, test_sut.maintainRange(&f, 0x2000_0000, 0, test_sut.dccmvac));
    try std.testing.expectEqual(@as(usize, 0), f.n);
}

test "range writes each line address between barriers" {
    var f = Fake{};
    try std.testing.expectEqual(test_sut.ok, test_sut.maintainRange(&f, 0x3000_0021, 0x40, test_sut.dcimvac));
    var buf: [16]u8 = undefined;
    try std.testing.expectEqualStrings("dwwwdi", f.kinds(&buf));
    try std.testing.expectEqual(test_sut.dcimvac, f.log[1].addr);
    try std.testing.expectEqual(@as(u32, 0x3000_0020), f.log[1].value);
    try std.testing.expectEqual(@as(u32, 0x3000_0060), f.log[3].value);
}

test "setway bails on missing geometry after CSSELR dsb+isb" {
    var f = Fake{};
    test_sut.setwayAll(&f, test_sut.dcisw);
    var buf: [8]u8 = undefined;
    try std.testing.expectEqualStrings("wdi", f.kinds(&buf));
    f = Fake{ .ccsidr_val = 0xFFFF_FFFF };
    test_sut.setwayAll(&f, test_sut.dcisw);
    try std.testing.expectEqual(@as(usize, 3), f.n);
}

test "setway walks sets and ways down to zero inclusive" {
    var f = Fake{ .ccsidr_val = (1 << 13) | (3 << 3) | 1 };
    test_sut.setwayAll(&f, test_sut.dccisw);
    try std.testing.expectEqual(@as(usize, 3 + 8 + 2), f.n);
    try std.testing.expectEqual(@as(u8, 'i'), f.log[2].kind);
    try std.testing.expectEqual(@as(u32, (1 << 5) | (3 << 30)), f.log[3].value);
    try std.testing.expectEqual(@as(u32, 0), f.log[10].value);
    try std.testing.expectEqual(test_sut.dccisw, f.log[10].addr);
}

test "icache enable and disable flip CCR.IC around ICIALLU with dsb+isb" {
    var f = Fake{};
    test_sut.icacheEnable(&f);
    try std.testing.expectEqual(test_sut.ccr_ic, f.ccr_val);
    var buf: [16]u8 = undefined;
    try std.testing.expectEqualStrings("diwdiwdi", f.kinds(&buf));
    f.n = 0;
    test_sut.icacheDisable(&f);
    try std.testing.expectEqual(@as(u32, 0), f.ccr_val);
    try std.testing.expectEqualStrings("diwdiwdi", f.kinds(&buf));
    try std.testing.expectEqual(test_sut.ccr, f.log[2].addr);
    try std.testing.expectEqual(test_sut.iciallu, f.log[5].addr);
}

test "dcache enable invalidates first, disable cleans after" {
    var f = Fake{ .ccsidr_val = 0, .ccr_val = 0x200 };
    test_sut.dcacheEnable(&f);
    try std.testing.expectEqual(@as(u32, 0x200) | test_sut.ccr_dc, f.ccr_val);
    try std.testing.expectEqual(test_sut.csselr, f.log[2].addr);
    test_sut.dcacheDisable(&f);
    try std.testing.expectEqual(@as(u32, 0x200), f.ccr_val);
}

test "span saturates at top of address space instead of wrapping to 0" {
    const top = ~@as(usize, 0);
    const s = test_sut.span(top - 31, 64, 32);
    try std.testing.expectEqual(top - 31, s.start);
    try std.testing.expectEqual(@as(u32, 1), s.lines);
}

test "dcacheEnable is a no-op when CCR.DC is already set (RA8FW-2229)" {
    var f = Fake{ .ccr_val = test_sut.ccr_dc };
    test_sut.dcacheEnable(&f);
    for (f.log[0..f.n]) |op| {
        try std.testing.expect(op.addr != test_sut.dcisw);
    }
    try std.testing.expectEqual(test_sut.ccr_dc, f.ccr_val);
}
