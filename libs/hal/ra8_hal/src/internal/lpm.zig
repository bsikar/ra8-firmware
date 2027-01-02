//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Low-power mode logic (RA8FW-792). Addresses are
//! absolute so one Hw reaches SYSC, the ICU WUPEN pair and SCB SCR. Offsets
//! and bits follow ra8_lpm_regs (HUM Ch 9.2, 11.2 and 14.2).

pub const codes = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const invalid_state: u16 = 0x104;
    pub const hw_timeout: u16 = 0x203;
    pub const null_ptr: u16 = 0x504;
};

pub const sysc: usize = 0x4001_E000;
pub const icu: usize = 0x4000_C000;
pub const scr: usize = 0xE000_ED10;

pub const off = struct {
    pub const sbycr: usize = 0x00C;
    pub const opccr: usize = 0x0A0;
    pub const pdramscr0: usize = 0x140;
    pub const pdramscr1: usize = 0x142;
    pub const prcr: usize = 0x3FA;
    pub const dpsbycr: usize = 0xA00;
    pub const lpscr: usize = 0xA90;
    pub const sscr1: usize = 0xA98;
    pub const pll1ldocr: usize = 0xB04;
    pub const pll2ldocr: usize = 0xB08;
    pub const hocoldocr: usize = 0xB0C;
    pub const dpsier = [4]usize{ 0xA08, 0xA0C, 0xA10, 0xA14 };
    pub const dpsifr = [4]usize{ 0xA18, 0xA1C, 0xA20, 0xA24 };
    pub const dpsiegr = [4]usize{ 0xA28, 0xA2C, 0xA30, 0xA34 };
    /// MOCOCR, HOCOCR, LOCOCR, MOSCCR, SOSCCR in ra8_lpm_clock_t order.
    pub const clock = [5]usize{ 0x038, 0x036, 0x400, 0x032, 0xC00 };
    pub const wupen0: usize = 0x1A0;
    pub const wupen1: usize = 0x1A4;
};

pub const dpsi_count: u8 = 4;
pub const clock_count: u8 = 5;
pub const prcr_key: u16 = 0xA500;
pub const prcr_prc0: u16 = 0x0001;
pub const prcr_prc1: u16 = 0x0002;
pub const sbycr_reset: u8 = 0x40;
pub const dpsbycr_reset: u8 = 0x14;
pub const sleepdeep: u32 = 0x4;
pub const software_standby: u8 = 0x5;
pub const deep_standby_1: u8 = 0x8;

pub const Config = extern struct {
    io_port_keep: bool = false,
    opa_bus_keep: bool = false,
    sscr_fast_return: bool = false,
    dcdc_softstart: u8 = 0,
    sscr_low_power: u8 = 0,
};

pub const LdoCfg = extern struct { pll1: u8 = 0, pll2: u8 = 0, hoco: u8 = 0 };

pub const RamRetention = extern struct {
    pdramscr0_bits: u16 = 0,
    cpu0_tcm_keep: bool = false,
    cpu1_tcm_keep: bool = false,
};

comptime {
    if (@sizeOf(Config) != 5 or @offsetOf(Config, "sscr_low_power") != 4) @compileError("Config");
    if (@sizeOf(LdoCfg) != 3) @compileError("LdoCfg");
    if (@sizeOf(RamRetention) != 4 or @offsetOf(RamRetention, "cpu1_tcm_keep") != 3) @compileError("RamRetention");
}

fn bit(on: bool, comptime m: u8) u8 {
    return if (on) m else 0;
}

fn sbycrOf(c: Config) u8 {
    return bit(c.opa_bus_keep, 0x40);
}

fn dpsbycrOf(c: Config) u8 {
    return (c.dcdc_softstart << 2) | bit(c.io_port_keep, 0x40);
}

fn sscr1Of(c: Config) u8 {
    return (c.sscr_low_power << 2) | bit(c.sscr_fast_return, 0x01);
}

pub fn validMode(mode: u8) bool {
    return switch (mode) {
        0, 2, 5, 8, 9, 10 => true,
        else => false,
    };
}

/// Sleep and Deep Sleep keep LPMD 0; the standby modes put the mode in LPMD.
fn lpscrFor(mode: u8) u8 {
    return if (mode == 0 or mode == 2) 0 else mode & 0x0F;
}

fn sleepdeepFor(mode: u8) bool {
    return mode != 0;
}

/// Deep Standby Interrupt Edge Register offset for bank 0..3 (HUM R01UH1065EJ Ch 11.2: DPSIEGR0..3 at 0xA28..0xA34).
pub fn edgeOff(idx: u8) usize {
    return off.dpsiegr[@min(idx, dpsi_count - 1)];
}

fn prcrValue(cur: u16, unlock: bool) u16 {
    const low = cur & 0xFF;
    return prcr_key | (if (unlock) low | prcr_prc1 else low & ~prcr_prc1);
}

fn statusWord(sbycr: u8, dpsbycr: u8, lpscr: u8, sscr1: u8) u32 {
    return @as(u32, sbycr) | (@as(u32, dpsbycr) << 8) | (@as(u32, lpscr) << 16) | (@as(u32, sscr1) << 24);
}

fn exitCause(w0: u32, w1: u32) u64 {
    return @as(u64, w0) | (@as(u64, w1) << 32);
}

pub fn init(hw: anytype, c: Config) void {
    hw.write8(sysc + off.sbycr, sbycrOf(c));
    hw.write8(sysc + off.dpsbycr, dpsbycrOf(c));
    hw.write8(sysc + off.sscr1, sscr1Of(c));
    hw.write8(sysc + off.lpscr, 0);
}

pub fn deinit(hw: anytype) void {
    hw.write8(sysc + off.sbycr, sbycr_reset);
    hw.write8(sysc + off.dpsbycr, dpsbycr_reset);
    hw.write8(sysc + off.sscr1, 0);
    hw.write8(sysc + off.lpscr, 0);
    hw.write32(icu + off.wupen0, 0);
    hw.write32(icu + off.wupen1, 0);
    for (off.dpsier) |o| hw.write8(sysc + o, 0);
}

pub fn setPrc1(hw: anytype, unlock: bool) void {
    hw.write16(sysc + off.prcr, prcrValue(hw.read16(sysc + off.prcr), unlock));
}

pub fn setWupen(hw: anytype, o: usize, bits: u32, on: bool) void {
    const v = hw.read32(icu + o);
    hw.write32(icu + o, if (on) v | bits else v & ~bits);
}

/// Read DPSIFRn, then write 0: the flags clear on a 0 write after a read.
pub fn clearFlags(hw: anytype, idx: u8) void {
    _ = hw.read8(sysc + off.dpsifr[idx]);
    hw.write8(sysc + off.dpsifr[idx], 0);
}

pub fn armDpsier(hw: anytype, idx: u8, value: u8) void {
    hw.write8(sysc + off.dpsier[idx], value);
    clearFlags(hw, idx);
}

pub fn snoozeRequest(hw: anytype, ulpt0: bool, ulpt1: bool, acmphs0: bool) void {
    var v = hw.read32(icu + off.wupen1);
    if (ulpt0) v |= 1 << 8;
    if (ulpt1) v |= 1 << 12;
    hw.write32(icu + off.wupen1, v);
    if (acmphs0) setWupen(hw, off.wupen0, 1 << 18, true);
}

pub fn snoozeEnd(hw: anytype, ulpt0: bool, ulpt1: bool, usbfs: bool, usbhs: bool) void {
    const en = sysc + off.dpsier[3];
    const add = bit(ulpt0, 0x04) | bit(ulpt1, 0x08) | bit(usbfs, 0x01) | bit(usbhs, 0x02);
    hw.write8(en, hw.read8(en) | add);
    clearFlags(hw, 3);
}

pub fn ramRetention(hw: anytype, c: RamRetention) void {
    hw.write16(sysc + off.pdramscr0, c.pdramscr0_bits & 0x7FFF);
    hw.write8(sysc + off.pdramscr1, bit(c.cpu0_tcm_keep, 0x01) | bit(c.cpu1_tcm_keep, 0x02));
}

fn skeep(hw: anytype, o: usize, state: u8) void {
    const v = hw.read8(sysc + o);
    hw.write8(sysc + o, (v & ~@as(u8, 0x02)) | ((state & 0x01) << 1));
}

/// LDOCR writes need OPCCR.OPCM == 0 (high-speed mode).
pub fn ldoStandby(hw: anytype, c: LdoCfg) u16 {
    if (hw.read8(sysc + off.opccr) & 0x03 != 0) return codes.invalid_state;
    skeep(hw, off.pll1ldocr, c.pll1);
    skeep(hw, off.pll2ldocr, c.pll2);
    skeep(hw, off.hocoldocr, c.hoco);
    return codes.ok;
}

/// Protected write under CGC PRCR unlock: open PRC0 while preserving other
/// PRCR unlock bits (such as PRC1), RMW the clock stop bit, then restore PRCR.
pub fn clockStop(hw: anytype, clock: u8, stop: bool) void {
    const a = sysc + off.clock[clock];
    const prev = hw.read16(sysc + off.prcr) & 0x00FF;
    hw.write16(sysc + off.prcr, prcr_key | prev | prcr_prc0);
    const v = hw.read8(a);
    hw.write8(a, if (stop) v | 0x01 else v & ~@as(u8, 0x01));
    hw.write16(sysc + off.prcr, prcr_key | prev);
}

pub fn clockStopped(hw: anytype, clock: u8) bool {
    return hw.read8(sysc + off.clock[clock]) & 0x01 != 0;
}

pub fn waitOpccr(hw: anytype, limit: u32) bool {
    var i: u32 = 0;
    while (i < limit) : (i += 1) {
        if (hw.read8(sysc + off.opccr) & 0x10 == 0) return true;
    }
    return false;
}

pub fn setSleepdeep(hw: anytype, on: bool) void {
    const v = hw.read32(scr);
    hw.write32(scr, if (on) v | sleepdeep else v & ~sleepdeep);
}

pub fn armSleep(hw: anytype, mode: u8) void {
    hw.write8(sysc + off.lpscr, lpscrFor(mode));
    setSleepdeep(hw, sleepdeepFor(mode));
}

pub fn disarmSleep(hw: anytype) void {
    setSleepdeep(hw, false);
    hw.write8(sysc + off.lpscr, 0);
}

pub fn status(hw: anytype) u32 {
    return statusWord(
        hw.read8(sysc + off.sbycr),
        hw.read8(sysc + off.dpsbycr),
        hw.read8(sysc + off.lpscr),
        hw.read8(sysc + off.sscr1),
    );
}

pub fn cause(hw: anytype) u64 {
    return exitCause(hw.read32(icu + off.wupen0), hw.read32(icu + off.wupen1));
}

pub fn dpsiState(hw: anytype, en: *[4]u8, fl: *[4]u8, eg: *[3]u8) void {
    for (off.dpsier, 0..) |o, i| en[i] = hw.read8(sysc + o);
    for (off.dpsifr, 0..) |o, i| fl[i] = hw.read8(sysc + o);
    for (off.dpsiegr[0..3], 0..) |o, i| eg[i] = hw.read8(sysc + o);
}

const std = @import("std");
const lpm = @This();

const Write = struct { addr: usize, val: u32 };

const Fake = struct {
    addrs: [48]usize = undefined,
    vals: [48]u32 = undefined,
    n: usize = 0,
    log: [48]Write = undefined,
    nlog: usize = 0,
    reads: usize = 0,

    fn slot(self: *Fake, a: usize) ?usize {
        for (self.addrs[0..self.n], 0..) |x, i| if (x == a) return i;
        return null;
    }
    fn set(self: *Fake, a: usize, v: u32) void {
        const i = self.slot(a) orelse blk: {
            self.addrs[self.n] = a;
            self.n += 1;
            break :blk self.n - 1;
        };
        self.vals[i] = v;
    }
    fn get(self: *Fake, a: usize) u32 {
        self.reads += 1;
        return if (self.slot(a)) |i| self.vals[i] else 0;
    }
    fn put(self: *Fake, a: usize, v: u32) void {
        self.log[self.nlog] = .{ .addr = a, .val = v };
        self.nlog += 1;
        self.set(a, v);
    }
    pub fn read8(self: *Fake, a: usize) u8 {
        return @truncate(self.get(a));
    }
    pub fn write8(self: *Fake, a: usize, v: u8) void {
        self.put(a, v);
    }
    pub fn read16(self: *Fake, a: usize) u16 {
        return @truncate(self.get(a));
    }
    pub fn write16(self: *Fake, a: usize, v: u16) void {
        self.put(a, v);
    }
    pub fn read32(self: *Fake, a: usize) u32 {
        return self.get(a);
    }
    pub fn write32(self: *Fake, a: usize, v: u32) void {
        self.put(a, v);
    }
    fn expectLog(self: *Fake, want: []const Write) !void {
        try std.testing.expectEqualSlices(Write, want, self.log[0..self.nlog]);
    }
};

test "init encodes SBYCR, DPSBYCR, SSCR1 and clears LPSCR in order" {
    var f = Fake{};
    lpm.init(&f, .{ .io_port_keep = true, .opa_bus_keep = true, .sscr_fast_return = true, .dcdc_softstart = 2, .sscr_low_power = 1 });
    try f.expectLog(&.{
        .{ .addr = sysc + off.sbycr, .val = 0x40 },
        .{ .addr = sysc + off.dpsbycr, .val = 0x48 },
        .{ .addr = sysc + off.sscr1, .val = 0x05 },
        .{ .addr = sysc + off.lpscr, .val = 0 },
    });
    const none = lpm.Config{ .io_port_keep = false, .opa_bus_keep = false, .sscr_fast_return = false, .dcdc_softstart = 1, .sscr_low_power = 0 };
    try std.testing.expectEqual(@as(u8, 0), lpm.sbycrOf(none));
    try std.testing.expectEqual(@as(u8, 0x04), lpm.dpsbycrOf(none));
    try std.testing.expectEqual(@as(u8, 0), lpm.sscr1Of(none));
}

test "deinit restores reset values and clears wake enables" {
    var f = Fake{};
    lpm.deinit(&f);
    try f.expectLog(&.{
        .{ .addr = sysc + off.sbycr, .val = 0x40 },
        .{ .addr = sysc + off.dpsbycr, .val = 0x14 },
        .{ .addr = sysc + off.sscr1, .val = 0 },
        .{ .addr = sysc + off.lpscr, .val = 0 },
        .{ .addr = icu + off.wupen0, .val = 0 },
        .{ .addr = icu + off.wupen1, .val = 0 },
        .{ .addr = sysc + 0xA08, .val = 0 },
        .{ .addr = sysc + 0xA0C, .val = 0 },
        .{ .addr = sysc + 0xA10, .val = 0 },
        .{ .addr = sysc + 0xA14, .val = 0 },
    });
}

test "PRC1 unlock and relock keep the other low-byte bits" {
    var f = Fake{};
    f.set(sysc + off.prcr, 0x0009);
    lpm.setPrc1(&f, true);
    try std.testing.expectEqual(@as(u32, 0xA50B), f.vals[0]);
    lpm.setPrc1(&f, false);
    try std.testing.expectEqual(@as(u32, 0xA509), f.vals[0]);
    try std.testing.expectEqual(@as(u16, 0xA500), lpm.prcrValue(0xFF02, false));
}

test "arm_dpsier writes the enable, reads then zeroes the flag" {
    var f = Fake{};
    lpm.armDpsier(&f, 2, 0x1F);
    try std.testing.expectEqual(@as(usize, 1), f.reads);
    try f.expectLog(&.{
        .{ .addr = sysc + 0xA10, .val = 0x1F },
        .{ .addr = sysc + 0xA20, .val = 0 },
    });
    try std.testing.expectEqual(@as(usize, 0xA34), lpm.edgeOff(3));
    try std.testing.expectEqual(@as(usize, 0xA28), lpm.edgeOff(0));
}

test "snooze request and end sources set the right bits" {
    var f = Fake{};
    f.set(icu + off.wupen1, 0x1);
    f.set(sysc + 0xA14, 0x20);
    lpm.snoozeRequest(&f, true, true, true);
    lpm.snoozeEnd(&f, true, false, true, true);
    try f.expectLog(&.{
        .{ .addr = icu + off.wupen1, .val = 0x1101 },
        .{ .addr = icu + off.wupen0, .val = 1 << 18 },
        .{ .addr = sysc + 0xA14, .val = 0x27 },
        .{ .addr = sysc + 0xA24, .val = 0 },
    });
}

test "LDO standby refuses OPCM != 0 and merges SKEEP otherwise" {
    var f = Fake{};
    f.set(sysc + off.opccr, 0x01);
    try std.testing.expectEqual(lpm.codes.invalid_state, lpm.ldoStandby(&f, .{ .pll1 = 1, .pll2 = 1, .hoco = 1 }));
    try std.testing.expectEqual(@as(usize, 0), f.nlog);
    f.set(sysc + off.opccr, 0x10);
    f.set(sysc + off.pll2ldocr, 0x03);
    try std.testing.expectEqual(lpm.codes.ok, lpm.ldoStandby(&f, .{ .pll1 = 1, .pll2 = 0, .hoco = 1 }));
    try f.expectLog(&.{
        .{ .addr = sysc + off.pll1ldocr, .val = 0x02 },
        .{ .addr = sysc + off.pll2ldocr, .val = 0x01 },
        .{ .addr = sysc + off.hocoldocr, .val = 0x02 },
    });
}

test "clock stop opens PRC0, flips STOP, then restores prior PRCR bits" {
    var f = Fake{};
    f.set(sysc + 0x400, 0x80);
    lpm.clockStop(&f, 2, true);
    try std.testing.expect(lpm.clockStopped(&f, 2));
    lpm.clockStop(&f, 2, false);
    try f.expectLog(&.{
        .{ .addr = sysc + off.prcr, .val = 0xA501 },
        .{ .addr = sysc + 0x400, .val = 0x81 },
        .{ .addr = sysc + off.prcr, .val = 0xA500 },
        .{ .addr = sysc + off.prcr, .val = 0xA501 },
        .{ .addr = sysc + 0x400, .val = 0x80 },
        .{ .addr = sysc + off.prcr, .val = 0xA500 },
    });
    try std.testing.expectEqualSlices(usize, &.{ 0x038, 0x036, 0x400, 0x032, 0xC00 }, &off.clock);
}

test "clock stop preserves caller-held PRC1 and other PRCR bits" {
    var f = Fake{};
    f.set(sysc + off.prcr, 0xFF02); // PRC1 unlocked, noisy upper byte
    f.set(sysc + 0x038, 0x00);
    lpm.clockStop(&f, 0, true);
    try f.expectLog(&.{
        .{ .addr = sysc + off.prcr, .val = 0xA503 },
        .{ .addr = sysc + 0x038, .val = 0x01 },
        .{ .addr = sysc + off.prcr, .val = 0xA502 },
    });

    f.nlog = 0;
    f.set(sysc + off.prcr, 0x000B); // PRC0, PRC1, PRC3 already unlocked
    lpm.clockStop(&f, 0, false);
    try f.expectLog(&.{
        .{ .addr = sysc + off.prcr, .val = 0xA50B },
        .{ .addr = sysc + 0x038, .val = 0x00 },
        .{ .addr = sysc + off.prcr, .val = 0xA50B },
    });
}

test "sleep modes arm LPSCR and SLEEPDEEP, then disarm" {
    for ([_]u8{ 0, 2, 5, 8, 9, 10 }) |m| try std.testing.expect(lpm.validMode(m));
    for ([_]u8{ 1, 3, 4, 6, 7, 11, 0xFF }) |m| try std.testing.expect(!lpm.validMode(m));
    var f = Fake{};
    f.set(lpm.scr, 0x10);
    lpm.armSleep(&f, 9);
    lpm.disarmSleep(&f);
    try f.expectLog(&.{
        .{ .addr = sysc + off.lpscr, .val = 9 },
        .{ .addr = lpm.scr, .val = 0x14 },
        .{ .addr = lpm.scr, .val = 0x10 },
        .{ .addr = sysc + off.lpscr, .val = 0 },
    });
    try std.testing.expectEqual(@as(u8, 0), lpm.lpscrFor(2));
    try std.testing.expect(lpm.sleepdeepFor(2) and !lpm.sleepdeepFor(0));
}

test "status, exit cause, retention mask and OPCCR wait" {
    try std.testing.expectEqual(@as(u32, 0x0508_1440), lpm.statusWord(0x40, 0x14, 0x08, 0x05));
    try std.testing.expectEqual(@as(u64, 0x0000_1000_8000_0001), lpm.exitCause(0x8000_0001, 0x1000));
    var f = Fake{};
    lpm.ramRetention(&f, .{ .pdramscr0_bits = 0xFFFF, .cpu0_tcm_keep = false, .cpu1_tcm_keep = true });
    try f.expectLog(&.{
        .{ .addr = sysc + off.pdramscr0, .val = 0x7FFF },
        .{ .addr = sysc + off.pdramscr1, .val = 0x02 },
    });
    f.set(sysc + off.opccr, 0x10);
    try std.testing.expect(!lpm.waitOpccr(&f, 3));
    f.set(sysc + off.opccr, 0x00);
    try std.testing.expect(lpm.waitOpccr(&f, 1));
}

test "ldoStandby masks SKEEP so out-of-range state values do not corrupt adjacent bits" {
    var f = Fake{};
    f.set(sysc + off.opccr, 0x00);
    f.set(sysc + off.pll1ldocr, 0x81);
    try std.testing.expectEqual(lpm.codes.ok, lpm.ldoStandby(&f, .{ .pll1 = 0xFF, .pll2 = 0xFE, .hoco = 3 }));
    try std.testing.expectEqual(@as(u8, 0x83), f.read8(sysc + off.pll1ldocr));
    try std.testing.expectEqual(@as(u8, 0x00), f.read8(sysc + off.pll2ldocr));
    try std.testing.expectEqual(@as(u8, 0x02), f.read8(sysc + off.hocoldocr));
}
