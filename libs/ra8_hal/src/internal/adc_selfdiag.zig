//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ADC_B self-diagnosis and internal-channel reads (RA8FW-610), behind
//! ra8_adc.h. `hw` provides read32/write32(off) on the ADC_B block,
//! err(msg) and errVal(code).

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const hw_timeout: u16 = 0x203;
pub const out_of_range: u16 = 0x208;
pub const null_ptr: u16 = 0x504;

pub const base: usize = 0x4033_8000;
pub const off_adclksr: usize = 0x0004;
pub const off_adsger: usize = 0x0048;
pub const off_adsgdcr0: usize = 0x0200;
pub const off_adrefcr: usize = 0x0320;
pub const off_adchcr0: usize = 0x0600;
pub const off_addopcrc0: usize = 0x060C;
pub const off_adstr0: usize = 0x0C20;
pub const off_adsr: usize = 0x0C80;
pub const off_adscanendsr: usize = 0x0D50;
pub const off_adscanendscr: usize = 0x0D54;
pub const off_adexdr0: usize = 0x2180;

pub const max_channels: u8 = 24;
pub const scan_groups: u8 = 9;
pub const ext_data_regs: u8 = 23;
pub const ext_chan_base: u8 = 0x60;
pub const chan_selfdiag_adc0: u8 = 0x60;
const chan_temperature: u8 = 0x64;
const chan_int_ref_volt: u8 = 0x65;

const diag_vchan: u8 = 23;
const diag_group: u8 = 8;
/// ADCHCRn.SGSEL is 1-based (0 = unassigned, 1..9 = scan group 0..8; HUM Ch 53.2.3.1 p 3335).
pub const sgsel_base: u8 = 1;
/// Sampling state table 0 (32 ADCLK = 768 ns @ 41.67 MHz) for self-diagnosis.
pub const sstsel_default: u8 = 0;
/// Sampling state table 1 (250 ADCLK = 6.0 us @ 41.67 MHz >= 4.15 us min) for TSN and Vref.
pub const sstsel_ext_long: u8 = 1;
pub const busy_wait_limit: u32 = 2_000_000;
/// >= 6 PCLKA quiet reads after SCENDFn = 1 (HUM Ch 53.11.11 p 3485).
pub const post_scan_reads: u32 = 8;
/// Brief APB settle reads after enabling ADREFCR.VDE on live silicon.
pub const vref_settle_reads: u32 = 500;

const adclksr_clksr: u32 = 0x1;
const adrefcr_vde: u32 = 0x1;
pub const adexdr_mask_data: u32 = 0x0000_FFFF;
pub const adexdr_mask_err: u32 = 0x8000_0000;
pub const adsgdcr_mask_diagval: u32 = 0x7;
const adstr_adst: u32 = 0x1;
const adsr_adact0: u32 = 0x1;
pub const adprc_16bit: u8 = 0;
pub const adprc_12bit: u8 = 2;
pub const signsel_signed: u8 = 0;
pub const signsel_unsigned: u8 = 1;
pub const tol_lsb: i32 = 256;

pub fn adchcr(vch: u8) usize {
    return off_adchcr0 + @as(usize, vch) * 0x10;
}

pub fn addopcrc(vch: u8) usize {
    return off_addopcrc0 + @as(usize, vch) * 0x10;
}

pub fn adstr(group: u8) usize {
    return off_adstr0 + @as(usize, group) * 4;
}

fn adsgdcr(group: u8) usize {
    return off_adsgdcr0 + @as(usize, group) * 4;
}

fn adexdr(n: u8) usize {
    return off_adexdr0 + @as(usize, n) * 4;
}

/// ADSGDCR.DIAGVAL for a self-diagnosis mode (1..3), or null.
fn diagvalForMode(mode: u8) ?u32 {
    return switch (mode) {
        1 => 0x4,
        2 => 0x5,
        3 => 0x6,
        else => null,
    };
}

/// Ideal signed 16-bit code for a mode; anything else reads as mode 1.
pub fn expected(mode: u8) i32 {
    return switch (mode) {
        2 => -32768,
        3 => 32767,
        else => 0,
    };
}

fn inBand(diff: i32) bool {
    return diff <= tol_lsb and diff >= -tol_lsb;
}

pub fn isSupportedExtChan(chan: u8) bool {
    return chan == chan_temperature or chan == chan_int_ref_volt;
}

fn programExtChannel(hw: anytype, vch: u8, phys: u8, group: u8, differential: bool, sstsel: u8) void {
    if (vch >= max_channels) return;
    const cnvcs = (@as(u32, phys) << 8) & 0x7F00;
    const sgsel = (@as(u32, group) + sgsel_base) & 0x1F;
    const ainmd: u32 = if (differential) 0x8000 else 0;
    const sst = (@as(u32, sstsel) << 16) & 0x000F_0000;
    hw.write32(adchcr(vch), cnvcs | sgsel | ainmd | sst);
}

fn setDataFormat(hw: anytype, vch: u8, adprc: u8, signsel: u8) void {
    if (vch >= max_channels) return;
    const mask: u32 = 0x0003_0000 | 0x0010_0000;
    const fields = ((@as(u32, adprc) << 16) & 0x0003_0000) |
        ((@as(u32, signsel) << 20) & 0x0010_0000);
    const off = addopcrc(vch);
    hw.write32(off, (hw.read32(off) & ~mask) | fields);
}

fn enableDiagGroup(hw: anytype) void {
    hw.write32(off_adsger, hw.read32(off_adsger) | (@as(u32, 1) << diag_group));
}

pub fn startAndWait(hw: anytype, group: u8) u16 {
    if (group >= scan_groups) return out_of_range;
    const group_bit: u32 = @as(u32, 1) << @intCast(group);
    hw.write32(off_adscanendscr, group_bit);
    hw.write32(adstr(group), adstr_adst);
    const live_clk = (hw.read32(off_adclksr) & adclksr_clksr) != 0;
    if (live_clk) {
        var j: u32 = 0;
        var done = false;
        while (j < busy_wait_limit) : (j += 1) {
            if (hw.read32(off_adscanendsr) & group_bit != 0) {
                done = true;
                break;
            }
        }
        if (!done) return hw_timeout;
        hw.write32(off_adscanendscr, group_bit);
    }
    var i: u32 = 0;
    var idle = false;
    while (i < busy_wait_limit) : (i += 1) {
        if (hw.read32(off_adsr) & adsr_adact0 == 0) {
            idle = true;
            break;
        }
    }
    if (!idle) return hw_timeout;
    if (live_clk) {
        var k: u32 = 0;
        while (k < post_scan_reads) : (k += 1) {
            _ = hw.read32(off_adsr);
        }
    }
    return ok;
}

fn selfdiagRun(hw: anytype, diagval: u32) u16 {
    programExtChannel(hw, diag_vchan, chan_selfdiag_adc0, diag_group, true, sstsel_default);
    setDataFormat(hw, diag_vchan, adprc_16bit, signsel_signed);
    enableDiagGroup(hw);
    const sg = adsgdcr(diag_group);
    hw.write32(sg, (hw.read32(sg) & ~adsgdcr_mask_diagval) | (diagval & adsgdcr_mask_diagval));
    const rc = startAndWait(hw, diag_group);
    // DIAGVAL always goes back to off so later scans on the group are normal.
    hw.write32(sg, hw.read32(sg) & ~adsgdcr_mask_diagval);
    return rc;
}

pub fn selfDiagnose(hw: anytype, mode: u8, out_code: ?*u16, out_pass: ?*bool) u16 {
    const code = out_code orelse {
        hw.err("out_code must not be nullptr");
        return null_ptr;
    };
    const pass = out_pass orelse {
        hw.err("out_pass must not be nullptr");
        return null_ptr;
    };
    code.* = 0;
    pass.* = false;
    const diagval = diagvalForMode(mode) orelse return invalid_arg;
    const rc = selfdiagRun(hw, diagval);
    if (rc != ok) {
        hw.err("self_diagnose: conversion");
        hw.errVal(rc);
        return rc;
    }
    const exd = hw.read32(adexdr(chan_selfdiag_adc0 - ext_chan_base));
    const data: u16 = @truncate(exd & adexdr_mask_data);
    const actual: i32 = @as(i16, @bitCast(data));
    code.* = data;
    pass.* = (exd & adexdr_mask_err == 0) and inBand(actual - expected(mode));
    return ok;
}

pub fn readInternalChannel(hw: anytype, chan: u8, out_raw: ?*u16) u16 {
    const raw = out_raw orelse {
        hw.err("out_raw must not be nullptr");
        return null_ptr;
    };
    raw.* = 0;
    if (!isSupportedExtChan(chan)) return invalid_arg;
    if (chan == chan_int_ref_volt) {
        if (hw.read32(off_adrefcr) & adrefcr_vde == 0) {
            hw.write32(off_adrefcr, adrefcr_vde);
            if (hw.read32(off_adclksr) & adclksr_clksr != 0) {
                var s: u32 = 0;
                while (s < vref_settle_reads) : (s += 1) {
                    _ = hw.read32(off_adrefcr);
                }
            }
        }
    }
    programExtChannel(hw, diag_vchan, chan, diag_group, false, sstsel_ext_long);
    setDataFormat(hw, diag_vchan, adprc_12bit, signsel_unsigned);
    enableDiagGroup(hw);
    const rc = startAndWait(hw, diag_group);
    if (rc != ok) {
        hw.err("read_internal: conversion");
        hw.errVal(rc);
        return rc;
    }
    const idx = chan - ext_chan_base;
    if (idx >= ext_data_regs) return out_of_range;
    raw.* = @truncate(hw.read32(adexdr(idx)) & adexdr_mask_data);
    return ok;
}

// --- tests ---

const std = @import("std");
const ad = @This();

const Fake = struct {
    regs: [0x2200 / 4]u32 = @splat(0),
    busy: bool = false,
    adstr_writes: usize = 0,
    diag_seen: u32 = 0,
    errors: usize = 0,
    last_err: []const u8 = "",
    last_val: u16 = 0,

    pub fn read32(self: *Fake, off: usize) u32 {
        if (off == ad.off_adsr) return if (self.busy) ad.adsr_adact0 else 0;
        return self.regs[off / 4];
    }
    pub fn write32(self: *Fake, off: usize, v: u32) void {
        if (off == ad.adstr(ad.diag_group)) {
            self.adstr_writes += 1;
            self.diag_seen = self.regs[ad.adsgdcr(ad.diag_group) / 4];
        }
        self.regs[off / 4] = v;
    }
    pub fn err(self: *Fake, msg: [*:0]const u8) void {
        self.errors += 1;
        self.last_err = std.mem.span(msg);
    }
    pub fn errVal(self: *Fake, code: u16) void {
        self.last_val = code;
    }
    fn set(self: *Fake, off: usize, v: u32) void {
        self.regs[off / 4] = v;
    }
    fn get(self: *Fake, off: usize) u32 {
        return self.regs[off / 4];
    }
};

test "self_diagnose rejects null outputs and bad mode" {
    var f = Fake{};
    var code: u16 = 7;
    var pass = true;
    try std.testing.expectEqual(ad.null_ptr, ad.selfDiagnose(&f, 1, null, &pass));
    try std.testing.expectEqualStrings("out_code must not be nullptr", f.last_err);
    try std.testing.expectEqual(ad.null_ptr, ad.selfDiagnose(&f, 1, &code, null));
    try std.testing.expectEqual(ad.invalid_arg, ad.selfDiagnose(&f, 0, &code, &pass));
    try std.testing.expectEqual(@as(u16, 0), code);
    try std.testing.expect(!pass);
    try std.testing.expectEqual(ad.invalid_arg, ad.selfDiagnose(&f, 4, &code, &pass));
    try std.testing.expectEqual(@as(usize, 0), f.adstr_writes);
}

test "self_diagnose mode 1 programs the diag slot and passes" {
    var f = Fake{};
    f.set(ad.addopcrc(ad.diag_vchan), 0xFFFF_FFFF);
    f.set(ad.adexdr(0), 0x0010);
    var code: u16 = 0;
    var pass = false;
    try std.testing.expectEqual(ad.ok, ad.selfDiagnose(&f, 1, &code, &pass));
    try std.testing.expectEqual(@as(u16, 0x0010), code);
    try std.testing.expect(pass);
    try std.testing.expectEqual(@as(u32, 0x6009 | 0x8000), f.get(ad.adchcr(ad.diag_vchan)));
    try std.testing.expectEqual(@as(u32, 0xFFEC_FFFF), f.get(ad.addopcrc(ad.diag_vchan)));
    try std.testing.expectEqual(@as(u32, 0x100), f.get(ad.off_adsger));
    try std.testing.expectEqual(ad.adstr_adst, f.get(ad.adstr(ad.diag_group)));
    try std.testing.expectEqual(@as(u32, 0x4), f.diag_seen);
    try std.testing.expectEqual(@as(u32, 0), f.get(ad.adsgdcr(ad.diag_group)) & 0x7);
}

test "self_diagnose modes 2 and 3 compare signed codes" {
    var f = Fake{};
    var code: u16 = 0;
    var pass = false;
    f.set(ad.adexdr(0), 0x8000);
    try std.testing.expectEqual(ad.ok, ad.selfDiagnose(&f, 2, &code, &pass));
    try std.testing.expect(pass);
    try std.testing.expectEqual(@as(u32, 0x5), f.diag_seen);
    f.set(ad.adexdr(0), 0x7F00);
    try std.testing.expectEqual(ad.ok, ad.selfDiagnose(&f, 3, &code, &pass));
    try std.testing.expect(pass);
    f.set(ad.adexdr(0), 0x7EFE);
    try std.testing.expectEqual(ad.ok, ad.selfDiagnose(&f, 3, &code, &pass));
    try std.testing.expect(!pass);
    try std.testing.expectEqual(@as(u16, 0x7EFE), code);
}

test "self_diagnose ERR flag fails an in-band code" {
    var f = Fake{};
    f.set(ad.adexdr(0), 0x8000_0000);
    var code: u16 = 1;
    var pass = true;
    try std.testing.expectEqual(ad.ok, ad.selfDiagnose(&f, 1, &code, &pass));
    try std.testing.expectEqual(@as(u16, 0), code);
    try std.testing.expect(!pass);
}

test "self_diagnose timeout logs and still clears DIAGVAL" {
    var f = Fake{ .busy = true };
    f.set(ad.adsgdcr(ad.diag_group), 0xF0);
    var code: u16 = 0;
    var pass = true;
    try std.testing.expectEqual(ad.hw_timeout, ad.selfDiagnose(&f, 3, &code, &pass));
    try std.testing.expectEqualStrings("self_diagnose: conversion", f.last_err);
    try std.testing.expectEqual(ad.hw_timeout, f.last_val);
    try std.testing.expectEqual(@as(u32, 0xF6), f.diag_seen);
    try std.testing.expectEqual(@as(u32, 0xF0), f.get(ad.adsgdcr(ad.diag_group)));
    try std.testing.expect(!pass);
}

test "read_internal rejects null and unsupported channels" {
    var f = Fake{};
    var raw: u16 = 9;
    try std.testing.expectEqual(ad.null_ptr, ad.readInternalChannel(&f, ad.chan_temperature, null));
    try std.testing.expectEqualStrings("out_raw must not be nullptr", f.last_err);
    try std.testing.expectEqual(ad.invalid_arg, ad.readInternalChannel(&f, 0x60, &raw));
    try std.testing.expectEqual(@as(u16, 0), raw);
    try std.testing.expectEqual(ad.invalid_arg, ad.readInternalChannel(&f, 3, &raw));
}

test "read_internal temperature and vref read their own ADEXDR" {
    var f = Fake{};
    f.set(ad.adexdr(4), 0xABCD_0123);
    f.set(ad.adexdr(5), 0x0000_0456);
    var raw: u16 = 0;
    try std.testing.expectEqual(ad.ok, ad.readInternalChannel(&f, ad.chan_temperature, &raw));
    try std.testing.expectEqual(@as(u16, 0x0123), raw);
    try std.testing.expectEqual(@as(u32, 0x0001_6409), f.get(ad.adchcr(ad.diag_vchan)));
    try std.testing.expectEqual(@as(u32, 0x0012_0000), f.get(ad.addopcrc(ad.diag_vchan)));
    try std.testing.expectEqual(@as(u32, 0), f.get(ad.off_adrefcr));
    try std.testing.expectEqual(ad.ok, ad.readInternalChannel(&f, ad.chan_int_ref_volt, &raw));
    try std.testing.expectEqual(@as(u16, 0x0456), raw);
    try std.testing.expectEqual(@as(u32, 0x0001_6509), f.get(ad.adchcr(ad.diag_vchan)));
    try std.testing.expectEqual(ad.adrefcr_vde, f.get(ad.off_adrefcr));
}

test "live ADCLK waits for ADSCANENDSR completion and times out if unset" {
    var f = Fake{};
    f.set(ad.off_adclksr, ad.adclksr_clksr);
    f.set(ad.off_adscanendsr, @as(u32, 1) << ad.diag_group);
    f.set(ad.adexdr(5), 0x03E0);
    var raw: u16 = 0;
    try std.testing.expectEqual(ad.ok, ad.readInternalChannel(&f, ad.chan_int_ref_volt, &raw));
    try std.testing.expectEqual(@as(u16, 0x03E0), raw);
    try std.testing.expectEqual(@as(u32, 1) << ad.diag_group, f.get(ad.off_adscanendscr));

    f.set(ad.off_adscanendsr, 0);
    try std.testing.expectEqual(ad.hw_timeout, ad.readInternalChannel(&f, ad.chan_temperature, &raw));
    try std.testing.expectEqual(@as(u16, 0), raw);
}

test "read_internal timeout logs and leaves zero" {
    var f = Fake{ .busy = true };
    var raw: u16 = 5;
    try std.testing.expectEqual(ad.hw_timeout, ad.readInternalChannel(&f, ad.chan_temperature, &raw));
    try std.testing.expectEqualStrings("read_internal: conversion", f.last_err);
    try std.testing.expectEqual(@as(u16, 0), raw);
}

test "mode helpers match the C tables" {
    try std.testing.expectEqual(@as(?u32, null), ad.diagvalForMode(0));
    try std.testing.expectEqual(@as(i32, 0), ad.expected(9));
    try std.testing.expect(ad.inBand(256) and ad.inBand(-256));
    try std.testing.expect(!ad.inBand(257) and !ad.inBand(-257));
    try std.testing.expectEqual(ad.out_of_range, ad.startAndWait(@as(*Fake, @constCast(&Fake{})), 9));
}
