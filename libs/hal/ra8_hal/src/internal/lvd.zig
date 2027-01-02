//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! PVD channel logic (RA8FW-797). PVD1/2 are the m
//! channels (IRQ/NMI capable), PVD4/5 the n channels (reset only). Addresses
//! are absolute, from ra8_lvd_regs (HUM Ch 8.2).

const ev = @import("lvd_events.zig");

const Map = ev.Map;

pub const codes = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const not_supported: u16 = 0x107;
    pub const null_ptr: u16 = 0x504;
};

pub const map = [4]Map{
    .{ .cmpcr = 0x4001_EA58, .cr0 = 0x4001_EA70, .cr1 = 0x4001_E0E0, .sr = 0x4001_E0E1, .fcr = 0x4001_EB20, .has_irq = true },
    .{ .cmpcr = 0x4001_EA5C, .cr0 = 0x4001_EA74, .cr1 = 0x4001_E0E2, .sr = 0x4001_E0E3, .fcr = 0x4001_EB24, .has_irq = true },
    .{ .cmpcr = 0x4001_EA64, .cr0 = 0x4001_EA7C, .cr1 = 0x4001_EA7C, .sr = 0x4001_EA7C, .fcr = 0x4001_EB2C, .has_irq = false },
    .{ .cmpcr = 0x4001_EA68, .cr0 = 0x4001_EA80, .cr1 = 0x4001_EA80, .sr = 0x4001_EA80, .fcr = 0x4001_EB30, .has_irq = false },
};

pub const cr0 = struct {
    pub const rie: u8 = 0x01;
    pub const dfdis: u8 = 0x02;
    pub const cmpe: u8 = 0x04;
    pub const bit3: u8 = 0x08;
    pub const fsamp: u8 = 0x30;
    pub const ri: u8 = 0x40;
    pub const n_bit6: u8 = 0x40;
    pub const rn: u8 = 0x80;
};

pub const pvdlvl_mask: u8 = 0x1F;
const pvde: u8 = 0x80;
pub const idtsel: u8 = 0x03;
pub const irqsel: u8 = 0x04;
pub const sr_det: u8 = 0x01;

pub const response = struct {
    pub const none: u8 = 0;
    pub const interrupt: u8 = 1;
    pub const nmi: u8 = 2;
    pub const reset: u8 = 3;
    pub const reset_on_rise: u8 = 4;
};

pub const irq_maskable: u8 = 1;
pub const negate_after_assert: u8 = 1;
pub const hysteresis_hvd: u8 = 1;

pub const Cfg = extern struct {
    threshold: u8 = 0,
    edge: u8 = 0,
    irq_type: u8 = 0,
    response: u8 = 0,
    negate: u8 = 0,
    hysteresis: u8 = 0,
    filter_div: u8 = 0,
    filter_en: bool = false,
    irq_enable: bool = false,
    clear_status: bool = false,
};

comptime {
    if (@sizeOf(Cfg) != 10 or @offsetOf(Cfg, "clear_status") != 9) @compileError("Cfg");
}

pub fn channelIdx(channel: u8) ?u8 {
    return switch (channel) {
        1 => 0,
        2 => 1,
        4 => 2,
        5 => 3,
        else => null,
    };
}

pub fn thresholdOk(t: u8) bool {
    return t >= 0x03 and t <= 0x0F;
}

pub fn divOk(d: u8) bool {
    return d <= 3;
}

pub fn edgeOk(e: u8) bool {
    return e <= 2;
}

pub fn rejectHvdAfter(hvd: u32, after_assert: u32, hysteresis: u32, negate: u32) bool {
    return hysteresis == hvd and negate == after_assert;
}

pub fn setRiBit(reset_val: u32, reset_on_rise_val: u32, resp: u32) bool {
    return resp == reset_val or resp == reset_on_rise_val;
}

pub fn validate(m: Map, c: Cfg) u16 {
    if (!thresholdOk(c.threshold) or !divOk(c.filter_div)) return codes.invalid_arg;
    if (m.has_irq) {
        if (!edgeOk(c.edge)) return codes.invalid_arg;
    } else if (c.response == response.interrupt or c.response == response.nmi) {
        return codes.not_supported;
    }
    if (rejectHvdAfter(hysteresis_hvd, negate_after_assert, c.hysteresis, c.negate)) return codes.invalid_arg;
    return codes.ok;
}

/// m channels write 1 to reserved bit3, n channels to reserved bit6.
fn withReserved(m: Map, v: u8) u8 {
    return v | (if (m.has_irq) cr0.bit3 else cr0.n_bit6);
}

fn composeCr0(m: Map, c: Cfg) u8 {
    var v: u8 = ((c.filter_div << 4) & cr0.fsamp) | cr0.dfdis;
    if (m.has_irq) {
        if (c.negate == negate_after_assert) v |= cr0.rn;
        if (setRiBit(response.reset, response.reset_on_rise, c.response)) v |= cr0.ri;
    }
    return v;
}

pub fn cr1Of(c: Cfg) u8 {
    return (c.edge & idtsel) | (if (c.irq_type == irq_maskable) irqsel else 0);
}

pub fn cr0Rmw(hw: anytype, m: Map, clear: u8, set: u8) void {
    const prev = hw.read8(m.cr0);
    hw.write8(m.cr0, withReserved(m, (prev & ~clear) | set));
}

pub fn programCmpcr(hw: anytype, m: Map, c: Cfg) void {
    // HUM Ch 8.2.4 "PVDmCR0" p 305: keep DFDIS=1 while stopping CMPE/RIE so
    // FSAMP updates in programCr0Chain are accepted by the digital filter.
    hw.write8(m.cr0, withReserved(m, cr0.dfdis));
    // HUM Ch 8.2.2 "PVDmCMPCR" p 303 & Table 8.4 step 1 p 312: clear PVDE
    // without writing a prohibited PVDLVL value or changing both fields at once.
    hw.write8(m.cmpcr, hw.read8(m.cmpcr) & ~pvde);
    const lvl = c.threshold & pvdlvl_mask;
    hw.write8(m.cmpcr, lvl);
    hw.write8(m.fcr, c.hysteresis & 0x01);
    hw.write8(m.cmpcr, lvl | pvde);
    // HUM Table 8.3 step 4 p 310, Table 8.4 step 5 p 312, Table 69.118 p 4248:
    // wait at least td(E-A) (20 us max) before enabling PVDmCR0.CMPE.
    hw.waitStabilize();
}

pub fn programCr0Chain(hw: anytype, m: Map, c: Cfg) void {
    var v = composeCr0(m, c);
    hw.write8(m.cr0, withReserved(m, v));
    if (c.filter_en) {
        v &= ~cr0.dfdis;
        hw.write8(m.cr0, withReserved(m, v));
    }
    if (m.has_irq) {
        hw.write8(m.cr1, cr1Of(c));
        // HUM Ch 8.2.7 "PVDmSR" p 307: clear only DET (bit 0), preserving MON.
        if (c.clear_status) hw.write8(m.sr, hw.read8(m.sr) & ~sr_det);
    }
    if (c.irq_enable and c.response != response.none) {
        v |= cr0.rie;
        hw.write8(m.cr0, withReserved(m, v));
    }
    v |= cr0.cmpe;
    hw.write8(m.cr0, withReserved(m, v));
}

/// HUM Table 8.5 / 8.7 stop order: CMPE, RIE/RE, DFDIS, PVDE, then the rest.
pub fn deinit(hw: anytype, m: Map) void {
    cr0Rmw(hw, m, cr0.cmpe, 0);
    cr0Rmw(hw, m, cr0.rie, 0);
    cr0Rmw(hw, m, 0, cr0.dfdis);
    hw.write8(m.cmpcr, 0);
    hw.write8(m.cr0, withReserved(m, 0));
    hw.write8(m.fcr, 0);
    if (m.has_irq) {
        hw.write8(m.cr1, 0);
        hw.write8(m.sr, 0);
    }
}

pub fn setThreshold(hw: anytype, m: Map, t: u8) void {
    // HUM Ch 8.2.2 "PVDmCMPCR" p 303: never change PVDLVL and PVDE together.
    const prev = hw.read8(m.cmpcr);
    const was = prev & pvde;
    hw.write8(m.cmpcr, prev & ~pvde);
    const lvl = t & pvdlvl_mask;
    hw.write8(m.cmpcr, lvl);
    if (was != 0) {
        hw.write8(m.cmpcr, lvl | pvde);
        hw.waitStabilize();
    }
}

pub fn setEdge(hw: anytype, m: Map, e: u8) void {
    hw.write8(m.cr1, (hw.read8(m.cr1) & ~idtsel) | (e & idtsel));
}

pub fn setKind(hw: anytype, m: Map, kind: u8) void {
    const v = hw.read8(m.cr1) & ~irqsel;
    hw.write8(m.cr1, v | (if (kind == irq_maskable) irqsel else 0));
}

const std = @import("std");
const lvd = @This();

const Fake = struct {
    regs: std.AutoHashMap(usize, u8),
    log: [32]struct { a: usize, v: u8 } = undefined,
    n: usize = 0,
    waits: u32 = 0,

    fn init() Fake {
        return .{ .regs = std.AutoHashMap(usize, u8).init(std.testing.allocator) };
    }
    fn deinit(self: *Fake) void {
        self.regs.deinit();
    }
    pub fn read8(self: *Fake, a: usize) u8 {
        return self.regs.get(a) orelse 0;
    }
    pub fn write8(self: *Fake, a: usize, v: u8) void {
        self.regs.put(a, v) catch unreachable;
        self.log[self.n] = .{ .a = a, .v = v };
        self.n += 1;
    }
    pub fn waitStabilize(self: *Fake) void {
        self.waits += 1;
    }
};

fn cfg() lvd.Cfg {
    return .{ .threshold = 0x07, .edge = 1, .irq_type = 1, .response = lvd.response.reset, .negate = 0, .hysteresis = 0, .filter_div = 2, .filter_en = true, .irq_enable = true, .clear_status = true };
}

test "channel map and indices" {
    try std.testing.expectEqual(@as(?u8, 0), lvd.channelIdx(1));
    try std.testing.expectEqual(@as(?u8, 3), lvd.channelIdx(5));
    try std.testing.expectEqual(@as(?u8, null), lvd.channelIdx(3));
    try std.testing.expectEqual(@as(?u8, null), lvd.channelIdx(0));
    try std.testing.expectEqual(@as(usize, 0x4001_EA7C), lvd.map[2].cr1);
    try std.testing.expect(!lvd.map[3].has_irq);
}

test "validate rejects bad threshold, div, edge, n-channel irq and hvd+rn" {
    const m = lvd.map[0];
    var c = cfg();
    try std.testing.expectEqual(lvd.codes.ok, lvd.validate(m, c));
    c.threshold = 2;
    try std.testing.expectEqual(lvd.codes.invalid_arg, lvd.validate(m, c));
    c = cfg();
    c.filter_div = 4;
    try std.testing.expectEqual(lvd.codes.invalid_arg, lvd.validate(m, c));
    c = cfg();
    c.edge = 3;
    try std.testing.expectEqual(lvd.codes.invalid_arg, lvd.validate(m, c));
    try std.testing.expectEqual(lvd.codes.ok, lvd.validate(lvd.map[2], c));
    c = cfg();
    c.response = lvd.response.nmi;
    try std.testing.expectEqual(lvd.codes.not_supported, lvd.validate(lvd.map[2], c));
    c = cfg();
    c.hysteresis = 1;
    c.negate = 1;
    try std.testing.expectEqual(lvd.codes.invalid_arg, lvd.validate(m, c));
}

test "composeCr0 sets fsamp, dfdis, rn and ri only on m channels" {
    var c = cfg();
    c.negate = 1;
    try std.testing.expectEqual(@as(u8, 0x20 | 0x02 | 0x80 | 0x40), lvd.composeCr0(lvd.map[0], c));
    try std.testing.expectEqual(@as(u8, 0x22), lvd.composeCr0(lvd.map[2], c));
    c.response = lvd.response.nmi;
    try std.testing.expectEqual(@as(u8, 0xA2), lvd.composeCr0(lvd.map[1], c));
}

test "reserved bits: bit3 on m, bit6 on n" {
    try std.testing.expectEqual(@as(u8, 0x08), lvd.withReserved(lvd.map[0], 0));
    try std.testing.expectEqual(@as(u8, 0x40), lvd.withReserved(lvd.map[3], 0));
}

test "init sequence on PVD1 keeps DFDIS set and waits td(E-A) before CMPE" {
    var f = Fake.init();
    defer f.deinit();
    const m = lvd.map[0];
    try f.regs.put(m.cmpcr, 0x0B);
    try f.regs.put(m.sr, 0x03);
    lvd.programCmpcr(&f, m, cfg());
    try std.testing.expectEqual(@as(u32, 1), f.waits);
    lvd.programCr0Chain(&f, m, cfg());
    const want = [_]struct { a: usize, v: u8 }{
        .{ .a = m.cr0, .v = 0x0A }, .{ .a = m.cmpcr, .v = 0x0B }, .{ .a = m.cmpcr, .v = 0x07 },
        .{ .a = m.fcr, .v = 0 },    .{ .a = m.cmpcr, .v = 0x87 }, .{ .a = m.cr0, .v = 0x6A },
        .{ .a = m.cr0, .v = 0x68 }, .{ .a = m.cr1, .v = 0x05 },   .{ .a = m.sr, .v = 0x02 },
        .{ .a = m.cr0, .v = 0x69 }, .{ .a = m.cr0, .v = 0x6D },
    };
    try std.testing.expectEqual(want.len, f.n);
    for (want, 0..) |w, i| {
        try std.testing.expectEqual(w.a, f.log[i].a);
        try std.testing.expectEqual(w.v, f.log[i].v);
    }
}

test "n channel init skips cr1/sr and rie without a response" {
    var f = Fake.init();
    defer f.deinit();
    const m = lvd.map[3];
    var c = cfg();
    c.response = lvd.response.none;
    c.filter_en = false;
    lvd.programCr0Chain(&f, m, c);
    try std.testing.expectEqual(@as(usize, 2), f.n);
    try std.testing.expectEqual(@as(u8, 0x62), f.log[0].v);
    try std.testing.expectEqual(@as(u8, 0x66), f.log[1].v);
}

test "deinit drops cmpe, rie, sets dfdis, then clears" {
    var f = Fake.init();
    defer f.deinit();
    const m = lvd.map[1];
    try f.regs.put(m.cr0, 0x6D);
    lvd.deinit(&f, m);
    try std.testing.expectEqual(@as(u8, 0x69), f.log[0].v);
    try std.testing.expectEqual(@as(u8, 0x68), f.log[1].v);
    try std.testing.expectEqual(@as(u8, 0x6A), f.log[2].v);
    try std.testing.expectEqual(m.cmpcr, f.log[3].a);
    try std.testing.expectEqual(@as(u8, 0x08), f.log[4].v);
    try std.testing.expectEqual(@as(usize, 8), f.n);
}

test "threshold keeps pvde, edge and kind keep other cr1 bits" {
    var f = Fake.init();
    defer f.deinit();
    const m = lvd.map[0];
    try f.regs.put(m.cmpcr, 0x87);
    lvd.setThreshold(&f, m, 0x0F);
    try std.testing.expectEqual(@as(u8, 0x07), f.log[0].v);
    try std.testing.expectEqual(@as(u8, 0x0F), f.log[1].v);
    try std.testing.expectEqual(@as(u8, 0x8F), f.read8(m.cmpcr));
    try std.testing.expectEqual(@as(u32, 1), f.waits);
    try f.regs.put(m.cr1, 0x05);
    lvd.setEdge(&f, m, 2);
    try std.testing.expectEqual(@as(u8, 0x06), f.read8(m.cr1));
    lvd.setKind(&f, m, 0);
    try std.testing.expectEqual(@as(u8, 0x02), f.read8(m.cr1));
    lvd.setKind(&f, m, 1);
    try std.testing.expectEqual(@as(u8, 0x06), f.read8(m.cr1));
}
