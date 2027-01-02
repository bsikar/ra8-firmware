//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Low-power asynchronous general-purpose timer (AGT) logic (RA8FW-800,
//! HUM Ch 24). Register sequences are generic over a
//! Hw with write8/write16, so tests drive a fake.

const std = @import("std");

pub const codes = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const null_ptr: u16 = 0x504;
};

/// AGT0 base; channel n is at base + n * stride (HUM 24.2).
pub const base: usize = 0x4022_1000;
pub const stride: usize = 0x100;
pub const channel_count: u8 = 2;

pub const off_agt: usize = 0x00;
pub const off_cma: usize = 0x02;
pub const off_cmb: usize = 0x04;
pub const off_cr: usize = 0x08;
pub const off_mr1: usize = 0x09;
pub const off_mr2: usize = 0x0A;
pub const off_ioc: usize = 0x0C;
pub const off_cmsr: usize = 0x0E;

pub const cr_tstart: u8 = 0x01;
const mr1_tmod_timer: u8 = 0x00;
const mr1_tmod_pulse: u8 = 0x01;
const tck_agt0_underflow: u8 = 0x50;
const ioc_tedgsel: u8 = 0x01;
const ioc_toe: u8 = 0x04;
const cmsr_a: u8 = 0x01 | 0x02; // TCMEA | TOEA
const cmsr_b: u8 = 0x10 | 0x20; // TCMEB | TOEB
const compare_parked: u16 = 0xFFFF;

/// Only AGT0 (MSTPD5) and AGT1 (MSTPD4) have a module-stop bit to hold.
pub const mstp_count: u8 = 2;
pub const mstp_ids = [mstp_count]u16{ (3 << 8) | 5, (3 << 8) | 4 };

pub const cascade_lo: u8 = 0;
pub const cascade_hi: u8 = 1;

pub const polarity_active_high: u8 = 0;
pub const polarity_active_low: u8 = 1;
pub const compare_none: u8 = 0;
pub const compare_a: u8 = 1;
pub const compare_b: u8 = 2;

pub const EventFn = *const fn (ctx: ?*anyopaque, channel: u8) void;

/// ra8_agt_pulse_cfg_t.
pub const PulseCfg = extern struct {
    period: u16 = 0,
    duty: u16 = 0,
    mode: u8 = 0,
    polarity: u8 = 0,
    compare: u8 = 0,
};

/// ra8_agt_cascade_cfg_t.
pub const CascadeCfg = extern struct {
    reload32: u32 = 0,
    clock: u8 = 0,
    on_underflow: ?EventFn = null,
    ctx: ?*anyopaque = null,
};

comptime {
    std.debug.assert(@sizeOf(PulseCfg) == 8 and @offsetOf(PulseCfg, "compare") == 6);
    std.debug.assert(@offsetOf(CascadeCfg, "clock") == 4);
}

/// ra8_agt(channel): null past the last channel.
pub fn regs(channel: u8) ?usize {
    if (channel >= channel_count) return null;
    return base + @as(usize, channel) * stride;
}

pub fn pulseCfgOk(c: PulseCfg) bool {
    if (c.compare != compare_none and c.compare != compare_a and c.compare != compare_b) return false;
    return c.polarity == polarity_active_high or c.polarity == polarity_active_low;
}

/// TOE always; TEDGSEL for active high.
fn ioc(polarity: u8) u8 {
    return if (polarity == polarity_active_high) ioc_toe | ioc_tedgsel else ioc_toe;
}

fn cmsr(compare: u8) u8 {
    return switch (compare) {
        compare_a => cmsr_a,
        compare_b => cmsr_b,
        else => 0,
    };
}

/// Cascade count source for the AGT0 half; null for an unknown enum.
pub fn cascadeTck(clock: u8) ?u8 {
    return switch (clock) {
        0 => 0x00, // PCLKB
        1 => 0x10, // PCLKB / 8
        2 => 0x30, // PCLKB / 2
        else => null,
    };
}

/// Timer mode, PCLKB, reload, then TSTART.
pub fn startFreeRun(hw: anytype, r: usize, reload: u16) void {
    hw.write8(r + off_cr, 0);
    hw.write8(r + off_mr1, 0);
    hw.write8(r + off_mr2, 0);
    hw.write16(r + off_agt, reload);
    hw.write8(r + off_cr, cr_tstart);
}

/// Pulse output mode (HUM 24.3.4); the caller sets TSTART afterwards.
pub fn programPulse(hw: anytype, r: usize, c: PulseCfg) void {
    hw.write8(r + off_cr, 0);
    hw.write8(r + off_mr1, mr1_tmod_pulse);
    hw.write8(r + off_mr2, 0);
    hw.write8(r + off_ioc, ioc(c.polarity));
    hw.write8(r + off_cmsr, cmsr(c.compare));
    hw.write16(r + off_cma, if (c.compare == compare_a) c.duty else compare_parked);
    hw.write16(r + off_cmb, if (c.compare == compare_b) c.duty else compare_parked);
    hw.write16(r + off_agt, c.period);
}

fn armHalf(hw: anytype, r: usize, mr1: u8, reload: u16) void {
    hw.write8(r + off_cr, 0);
    hw.write8(r + off_mr1, mr1);
    hw.write8(r + off_mr2, 0);
    hw.write8(r + off_ioc, 0);
    hw.write8(r + off_cmsr, 0);
    hw.write16(r + off_agt, reload);
}

/// Low 16 bits in AGT0, high 16 in AGT1 counting AGT0 underflows. AGT1
/// starts first so it sees AGT0's first underflow.
pub fn armCascade(hw: anytype, reload32: u32, tck_lo: u8) void {
    const lo = base + @as(usize, cascade_lo) * stride;
    const hi = base + @as(usize, cascade_hi) * stride;
    armHalf(hw, lo, mr1_tmod_timer | tck_lo, @truncate(reload32));
    armHalf(hw, hi, mr1_tmod_timer | tck_agt0_underflow, @truncate(reload32 >> 16));
    hw.write8(hi + off_cr, cr_tstart);
    hw.write8(lo + off_cr, cr_tstart);
}

const agt = @This();

const expectEqual = std.testing.expectEqual;

const Op = struct { addr: usize, val: u16, wide: bool };

const Fake = struct {
    ops: [32]Op = undefined,
    n: usize = 0,

    pub fn write8(self: *Fake, a: usize, v: u8) void {
        self.ops[self.n] = .{ .addr = a, .val = v, .wide = false };
        self.n += 1;
    }
    pub fn write16(self: *Fake, a: usize, v: u16) void {
        self.ops[self.n] = .{ .addr = a, .val = v, .wide = true };
        self.n += 1;
    }
};

fn b(a: usize, v: u8) Op {
    return .{ .addr = a, .val = v, .wide = false };
}

fn h(a: usize, v: u16) Op {
    return .{ .addr = a, .val = v, .wide = true };
}

fn expectOps(f: *const Fake, want: []const Op) !void {
    try expectEqual(want.len, f.n);
    for (want, f.ops[0..f.n]) |x, y| {
        try expectEqual(x.addr, y.addr);
        try expectEqual(x.val, y.val);
        try expectEqual(x.wide, y.wide);
    }
}

const a0: usize = 0x4022_1000;
const a1: usize = 0x4022_1100;

test "channel addressing and mstp ids" {
    try expectEqual(@as(?usize, a0), agt.regs(0));
    try expectEqual(@as(?usize, a1), agt.regs(1));
    try expectEqual(@as(?usize, null), agt.regs(2));
    try expectEqual(@as(u16, 0x305), agt.mstp_ids[0]);
    try expectEqual(@as(u16, 0x304), agt.mstp_ids[1]);
}

test "pulse cfg validation and field values" {
    const good = agt.PulseCfg{ .period = 1, .duty = 1, .mode = 0, .polarity = 1, .compare = 2 };
    try expectEqual(true, agt.pulseCfgOk(good));
    var bad = good;
    bad.compare = 3;
    try expectEqual(false, agt.pulseCfgOk(bad));
    bad = good;
    bad.polarity = 2;
    try expectEqual(false, agt.pulseCfgOk(bad));
    try expectEqual(@as(u8, 0x05), agt.ioc(agt.polarity_active_high));
    try expectEqual(@as(u8, 0x04), agt.ioc(agt.polarity_active_low));
    try expectEqual(@as(u8, 0x03), agt.cmsr(agt.compare_a));
    try expectEqual(@as(u8, 0x30), agt.cmsr(agt.compare_b));
    try expectEqual(@as(u8, 0x00), agt.cmsr(agt.compare_none));
}

test "cascade clock map" {
    try expectEqual(@as(?u8, 0x00), agt.cascadeTck(0));
    try expectEqual(@as(?u8, 0x10), agt.cascadeTck(1));
    try expectEqual(@as(?u8, 0x30), agt.cascadeTck(2));
    try expectEqual(@as(?u8, null), agt.cascadeTck(3));
}

test "free run start order" {
    var f = Fake{};
    agt.startFreeRun(&f, a1, 0x1234);
    try expectOps(&f, &.{ b(a1 + 0x08, 0), b(a1 + 0x09, 0), b(a1 + 0x0A, 0), h(a1, 0x1234), b(a1 + 0x08, 1) });
}

test "pulse program parks the unused compare" {
    var f = Fake{};
    agt.programPulse(&f, a0, .{ .period = 1000, .duty = 250, .mode = 1, .polarity = 0, .compare = agt.compare_a });
    try expectOps(&f, &.{
        b(a0 + 0x08, 0),      b(a0 + 0x09, 0x01), b(a0 + 0x0A, 0),
        b(a0 + 0x0C, 0x05),   b(a0 + 0x0E, 0x03), h(a0 + 0x02, 250),
        h(a0 + 0x04, 0xFFFF), h(a0, 1000),
    });
}

test "pulse with no compare parks both" {
    var f = Fake{};
    agt.programPulse(&f, a0, .{ .period = 7, .duty = 3, .mode = 0, .polarity = 1, .compare = agt.compare_none });
    try expectEqual(@as(u16, 0xFFFF), f.ops[5].val);
    try expectEqual(@as(u16, 0xFFFF), f.ops[6].val);
    try expectEqual(@as(u16, 0x00), f.ops[4].val);
}

test "cascade splits reload and starts AGT1 first" {
    var f = Fake{};
    agt.armCascade(&f, 0xABCD_1234, 0x10);
    try expectOps(&f, &.{
        b(a0 + 0x08, 0), b(a0 + 0x09, 0x10), b(a0 + 0x0A, 0), b(a0 + 0x0C, 0), b(a0 + 0x0E, 0), h(a0, 0x1234),
        b(a1 + 0x08, 0), b(a1 + 0x09, 0x50), b(a1 + 0x0A, 0), b(a1 + 0x0C, 0), b(a1 + 0x0E, 0), h(a1, 0xABCD),
        b(a1 + 0x08, 1), b(a0 + 0x08, 1),
    });
}

test "cfg layouts" {
    try expectEqual(@as(usize, 8), @sizeOf(agt.PulseCfg));
    try expectEqual(@as(usize, 4), @offsetOf(agt.CascadeCfg, "clock"));
    try expectEqual(@as(usize, 8), @offsetOf(agt.CascadeCfg, "on_underflow"));
}

/// AGTCR underflow/compare flag bits (HUM Ch 24.2.5: TUNDF=bit5, TCMAF=bit6, TCMBF=bit7).
pub const cr_tundf: u8 = 1 << 5;
pub const cr_tcmaf: u8 = 1 << 6;
pub const cr_tcmbf: u8 = 1 << 7;
pub const cr_irq_flags: u8 = cr_tundf | cr_tcmaf | cr_tcmbf;

/// Built-in AGT ISR dispatch table (`RA8FW-2474`).
pub const IrqTable = struct {
    handlers: [channel_count]?EventFn = @splat(null),
    ctxs: [channel_count]?*anyopaque = @splat(null),

    pub fn attachHandler(self: *IrqTable, channel: u8, handler: EventFn, ctx: ?*anyopaque) u16 {
        if (channel >= channel_count) return codes.invalid_arg;
        self.handlers[channel] = handler;
        self.ctxs[channel] = ctx;
        return codes.ok;
    }

    pub fn detachHandler(self: *IrqTable, channel: u8) u16 {
        if (channel >= channel_count) return codes.invalid_arg;
        self.handlers[channel] = null;
        self.ctxs[channel] = null;
        return codes.ok;
    }

    /// Clear latched AGTCR status flags (read-modify-write W0C) and dispatch registered callback.
    pub fn dispatchIrq(self: *const IrqTable, hw: anytype, channel: u8) bool {
        const reg_base = regs(channel) orelse return false;
        const cr = hw.read8(reg_base + off_cr);
        if ((cr & cr_irq_flags) != 0) {
            hw.write8(reg_base + off_cr, cr & ~cr_irq_flags);
        }
        if (self.handlers[channel]) |cb| {
            cb(self.ctxs[channel], channel);
            return true;
        }
        return false;
    }
};

test "RA8FW-2474: AGT IRQ handler attach, flag clear, and dispatch" {
    const HwIrq = struct {
        cr: u8 = cr_tstart | cr_tundf,
        pub fn read8(self: *const @This(), _: usize) u8 {
            return self.cr;
        }
        pub fn write8(self: *@This(), _: usize, v: u8) void {
            self.cr = v;
        }
    };
    const Rec = struct {
        calls: u32 = 0,
        last_ch: u8 = 0xFF,
        fn cb(ctx: ?*anyopaque, ch: u8) void {
            const r: *@This() = @ptrCast(@alignCast(ctx.?));
            r.calls += 1;
            r.last_ch = ch;
        }
    };
    var tbl = IrqTable{};
    var hw = HwIrq{};
    var rec = Rec{};
    try expectEqual(codes.invalid_arg, tbl.attachHandler(2, Rec.cb, &rec));
    try expectEqual(codes.ok, tbl.attachHandler(1, Rec.cb, &rec));
    try std.testing.expect(tbl.dispatchIrq(&hw, 1));
    try expectEqual(@as(u8, cr_tstart), hw.cr);
    try expectEqual(@as(u32, 1), rec.calls);
    try expectEqual(@as(u8, 1), rec.last_ch);
    try expectEqual(codes.ok, tbl.detachHandler(1));
    try std.testing.expect(!tbl.dispatchIrq(&hw, 1));
}
