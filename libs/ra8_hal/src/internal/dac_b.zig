//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! 12-bit DAC_B driver (RA8FW-585, was ra8_dac_b.c). Pure: the two DAC_B
//! instances come in through a `regs` value (read32/write32/write16 by
//! channel and offset) and MSTP and logging through an `ops` value.
//! HUM Ch 54 "12-Bit D/A Converter (DAC12)" p 3490..3496; FSP r_dac_b.

/// FSP R_DAC_B0_BASE; DAC_B1 sits one stride above it.
pub const base0: usize = 0x4023_3000;
pub const stride: usize = 0x100;
pub const channel_count: u8 = 2;
pub const max_value: u16 = 4095;

/// Register offsets in one instance (inc/ra8_dac_b_regs.h).
const off_dadr: usize = 0x00;
pub const off_dacr0: usize = 0x04;
pub const off_dacr1: usize = 0x08;
pub const off_dacr2: usize = 0x0C;

const dacen: u32 = 0x0000_0001;
const daoutdis: u32 = 0x8000_0000;
pub const dpsel_shift: u5 = 16;
pub const ofssel_shift: u5 = 8;
const ofssel_mask: u32 = 0x0000_0100;

/// MSTPD20 (DAC12 ch 0) and MSTPD19 (ch 1): (k_ra8_mstp_reg_d << 8) | bit.
const mstp_dac0: u16 = (3 << 8) | 20;
const mstp_dac1: u16 = (3 << 8) | 19;

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;

/// `ra8_dac_b_cfg_t` (inc/ra8_dac_b.h).
pub const Cfg = extern struct {
    vref: u8,
    data_format: u8,
    internal_output_enabled: bool,
    enable_channel0: bool,
    enable_channel1: bool,
};

pub fn clamp(value: u16) u16 {
    return @min(value, max_value);
}

/// RA8_RETURN_ON_ERROR: on error, log `msg` (then the code) and hand it up.
fn check(ops: anytype, err: u16, msg: [*:0]const u8) ?u16 {
    if (err == ok) return null;
    ops.fail(msg, err);
    return err;
}

fn setBits(regs: anytype, ch: u8, off: usize, mask: u32) void {
    regs.write32(ch, off, regs.read32(ch, off) | mask);
}

fn clearBits(regs: anytype, ch: u8, off: usize, mask: u32) void {
    regs.write32(ch, off, regs.read32(ch, off) & ~mask);
}

fn disableChannel(regs: anytype, ch: u8) void {
    regs.write32(ch, off_dacr0, 0);
    regs.write16(ch, off_dadr, 0);
}

/// Release both module stops, DAC_B0 first, logging `msg0`/`msg1` on error.
fn mstpOn(ops: anytype, msg0: [*:0]const u8, msg1: [*:0]const u8) u16 {
    if (check(ops, ops.mstpEnable(mstp_dac0), msg0)) |e| return e;
    if (check(ops, ops.mstpEnable(mstp_dac1), msg1)) |e| return e;
    return ok;
}

/// Gate both module stops, DAC_B1 first; the DAC_B0 result is returned.
fn mstpOff(ops: anytype) u16 {
    _ = ops.mstpDisable(mstp_dac1);
    return ops.mstpDisable(mstp_dac0);
}

pub fn init(regs: anytype, ops: anytype) u16 {
    const err = mstpOn(ops, "dac_b_init: mstp dac0", "dac_b_init: mstp dac1");
    if (err != ok) return err;
    disableChannel(regs, 0);
    disableChannel(regs, 1);
    ops.info("dac_b_init");
    return ok;
}

pub fn write(regs: anytype, ops: anytype, ch: u8, value: u16) u16 {
    if (ch >= channel_count) return invalid_arg;
    const clamped = clamp(value);
    regs.write16(ch, off_dadr, clamped);
    ops.infoVal("dac_b_write value", clamped);
    return ok;
}

/// FSP R_DAC_B_Open register image for one instance.
fn applyCfg(regs: anytype, ch: u8, cfg: *const Cfg) void {
    regs.write32(ch, off_dacr0, 0);
    regs.write32(ch, off_dacr1, @as(u32, cfg.data_format) << dpsel_shift);
    regs.write32(ch, off_dacr2, @as(u32, cfg.vref) << ofssel_shift);
    regs.write16(ch, off_dadr, 0);
    if (!cfg.internal_output_enabled) setBits(regs, ch, off_dacr0, daoutdis);
}

pub fn initConfigured(regs: anytype, ops: anytype, cfg: *const Cfg) u16 {
    const err = mstpOn(ops, "dac_b_init_cfg: mstp dac0", "dac_b_init_cfg: mstp dac1");
    if (err != ok) return err;
    applyCfg(regs, 0, cfg);
    applyCfg(regs, 1, cfg);
    if (cfg.enable_channel0) setBits(regs, 0, off_dacr0, dacen);
    if (cfg.enable_channel1) setBits(regs, 1, off_dacr0, dacen);
    ops.info("dac_b_init_configured");
    return ok;
}

/// FSP R_DAC_B_Close: outputs disabled, data cleared, modules stopped.
pub fn deinit(regs: anytype, ops: anytype) u16 {
    var ch: u8 = 0;
    while (ch < channel_count) : (ch += 1) {
        regs.write32(ch, off_dacr0, daoutdis);
        regs.write16(ch, off_dadr, 0);
    }
    return mstpOff(ops);
}

/// DACR2.OFSSEL on both instances (the VREFH range is board-wide).
pub fn setVref(regs: anytype, vref: u8) u16 {
    const shifted = (@as(u32, vref) << ofssel_shift) & ofssel_mask;
    var ch: u8 = 0;
    while (ch < channel_count) : (ch += 1) {
        regs.write32(ch, off_dacr2, (regs.read32(ch, off_dacr2) & ~ofssel_mask) | shifted);
    }
    return ok;
}

pub fn setOutputEnable(regs: anytype, ch: u8, enable: bool) u16 {
    if (ch >= channel_count) return invalid_arg;
    if (enable) setBits(regs, ch, off_dacr0, dacen) else clearBits(regs, ch, off_dacr0, dacen);
    return ok;
}

/// Bit n set when instance n has DACEN set.
pub fn status(regs: anytype) u8 {
    var flags: u8 = 0;
    if (regs.read32(0, off_dacr0) & dacen != 0) flags |= 0x1;
    if (regs.read32(1, off_dacr0) & dacen != 0) flags |= 0x2;
    return flags;
}

pub fn clearStatus(regs: anytype) u16 {
    clearBits(regs, 0, off_dacr0, dacen);
    clearBits(regs, 1, off_dacr0, dacen);
    return ok;
}

pub fn enterStop(regs: anytype, ops: anytype) u16 {
    disableChannel(regs, 0);
    disableChannel(regs, 1);
    return mstpOff(ops);
}

pub fn exitStop(ops: anytype) u16 {
    if (check(ops, ops.mstpEnable(mstp_dac0), "dac_b_exit_stop: mstp0")) |e| return e;
    return ops.mstpEnable(mstp_dac1);
}

// --- tests ---

const std = @import("std");
const dac = @This();

/// Two instances of four registers; DADR writes are recorded as 16-bit.
const Regs = struct {
    r: [2][4]u32 = .{ .{ 0, 0, 0, 0 }, .{ 0, 0, 0, 0 } },
    dadr16: usize = 0,

    pub fn read32(self: *Regs, ch: u8, off: usize) u32 {
        return self.r[ch][off / 4];
    }
    pub fn write32(self: *Regs, ch: u8, off: usize, value: u32) void {
        std.debug.assert(off != dac.off_dadr);
        self.r[ch][off / 4] = value;
    }
    pub fn write16(self: *Regs, ch: u8, off: usize, value: u16) void {
        std.debug.assert(off == dac.off_dadr);
        self.dadr16 += 1;
        self.r[ch][0] = value;
    }
};

const Ops = struct {
    fail_on: ?u16 = null,
    enabled: [4]u16 = undefined,
    ne: usize = 0,
    disabled: [4]u16 = undefined,
    nd: usize = 0,
    infos: usize = 0,
    last_val: u32 = 0,
    fail_msg: ?[]const u8 = null,
    fail_err: u16 = 0,

    pub fn mstpEnable(self: *Ops, id: u16) u16 {
        self.enabled[self.ne] = id;
        self.ne += 1;
        return if (self.fail_on == id) 0x104 else dac.ok;
    }
    pub fn mstpDisable(self: *Ops, id: u16) u16 {
        self.disabled[self.nd] = id;
        self.nd += 1;
        return if (id == dac.mstp_dac0) 0x55 else 0x66;
    }
    pub fn info(self: *Ops, _: [*:0]const u8) void {
        self.infos += 1;
    }
    pub fn infoVal(self: *Ops, _: [*:0]const u8, value: u32) void {
        self.last_val = value;
    }
    pub fn fail(self: *Ops, msg: [*:0]const u8, err: u16) void {
        self.fail_msg = std.mem.span(msg);
        self.fail_err = err;
    }
};

test "init releases DAC_B0 then DAC_B1 and zeroes both instances" {
    var r = Regs{};
    r.r[0] = .{ 9, 1, 2, 3 };
    r.r[1] = .{ 9, 1, 2, 3 };
    var o = Ops{};
    try std.testing.expectEqual(dac.ok, dac.init(&r, &o));
    try std.testing.expectEqualSlices(u16, &.{ dac.mstp_dac0, dac.mstp_dac1 }, o.enabled[0..o.ne]);
    for (r.r) |inst| {
        try std.testing.expectEqual(@as(u32, 0), inst[0]);
        try std.testing.expectEqual(@as(u32, 0), inst[1]);
    }
    try std.testing.expectEqual(@as(usize, 1), o.infos);
}

test "an MSTP failure in init is logged with its step and returned" {
    var r = Regs{};
    var o = Ops{ .fail_on = dac.mstp_dac1 };
    try std.testing.expectEqual(@as(u16, 0x104), dac.init(&r, &o));
    try std.testing.expectEqualStrings("dac_b_init: mstp dac1", o.fail_msg.?);
    try std.testing.expectEqual(@as(usize, 0), r.dadr16);
}

test "write clamps to 12 bits and rejects a third channel" {
    var r = Regs{};
    var o = Ops{};
    try std.testing.expectEqual(dac.ok, dac.write(&r, &o, 1, 0xFFFF));
    try std.testing.expectEqual(@as(u32, 4095), r.r[1][0]);
    try std.testing.expectEqual(@as(u32, 4095), o.last_val);
    try std.testing.expectEqual(dac.ok, dac.write(&r, &o, 0, 1234));
    try std.testing.expectEqual(@as(u32, 1234), r.r[0][0]);
    try std.testing.expectEqual(dac.invalid_arg, dac.write(&r, &o, 2, 1));
}

test "init_configured builds the FSP register image and starts the chosen channels" {
    var r = Regs{};
    var o = Ops{};
    const cfg = dac.Cfg{ .vref = 1, .data_format = 1, .internal_output_enabled = false, .enable_channel0 = false, .enable_channel1 = true };
    try std.testing.expectEqual(dac.ok, dac.initConfigured(&r, &o, &cfg));
    try std.testing.expectEqual(dac.daoutdis, r.r[0][1]);
    try std.testing.expectEqual(dac.daoutdis | dac.dacen, r.r[1][1]);
    try std.testing.expectEqual(@as(u32, 1) << 16, r.r[0][2]);
    try std.testing.expectEqual(dac.ofssel_mask, r.r[1][3]);
    try std.testing.expectEqual(@as(usize, 1), o.infos);
}

test "init_configured with internal output keeps DAOUTDIS clear" {
    var r = Regs{};
    var o = Ops{ .fail_on = dac.mstp_dac0 };
    const cfg = dac.Cfg{ .vref = 0, .data_format = 0, .internal_output_enabled = true, .enable_channel0 = true, .enable_channel1 = false };
    try std.testing.expectEqual(@as(u16, 0x104), dac.initConfigured(&r, &o, &cfg));
    try std.testing.expectEqualStrings("dac_b_init_cfg: mstp dac0", o.fail_msg.?);
    o.fail_on = null;
    try std.testing.expectEqual(dac.ok, dac.initConfigured(&r, &o, &cfg));
    try std.testing.expectEqual(dac.dacen, r.r[0][1]);
    try std.testing.expectEqual(@as(u32, 0), r.r[1][1]);
}

test "deinit disables both outputs and returns the DAC_B0 MSTP result" {
    var r = Regs{};
    r.r[0][0] = 7;
    r.r[1][1] = dac.dacen;
    var o = Ops{};
    try std.testing.expectEqual(@as(u16, 0x55), dac.deinit(&r, &o));
    try std.testing.expectEqual(dac.daoutdis, r.r[0][1]);
    try std.testing.expectEqual(dac.daoutdis, r.r[1][1]);
    try std.testing.expectEqual(@as(u32, 0), r.r[0][0]);
    try std.testing.expectEqualSlices(u16, &.{ dac.mstp_dac1, dac.mstp_dac0 }, o.disabled[0..o.nd]);
}

test "set_vref changes only OFSSEL on both instances" {
    var r = Regs{};
    r.r[0][3] = 0xFFFF_FEFF;
    try std.testing.expectEqual(dac.ok, dac.setVref(&r, 1));
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), r.r[0][3]);
    try std.testing.expectEqual(dac.ofssel_mask, r.r[1][3]);
    try std.testing.expectEqual(dac.ok, dac.setVref(&r, 0));
    try std.testing.expectEqual(@as(u32, 0xFFFF_FEFF), r.r[0][3]);
}

test "output enable, status and clear_status track DACEN" {
    var r = Regs{};
    r.r[0][1] = dac.daoutdis;
    try std.testing.expectEqual(dac.ok, dac.setOutputEnable(&r, 0, true));
    try std.testing.expectEqual(dac.ok, dac.setOutputEnable(&r, 1, true));
    try std.testing.expectEqual(@as(u8, 3), dac.status(&r));
    try std.testing.expectEqual(dac.ok, dac.setOutputEnable(&r, 1, false));
    try std.testing.expectEqual(@as(u8, 1), dac.status(&r));
    try std.testing.expectEqual(dac.invalid_arg, dac.setOutputEnable(&r, 2, true));
    try std.testing.expectEqual(dac.ok, dac.clearStatus(&r));
    try std.testing.expectEqual(@as(u8, 0), dac.status(&r));
    try std.testing.expectEqual(dac.daoutdis, r.r[0][1]);
}

test "enter_stop zeroes both instances and gates DAC_B1 then DAC_B0" {
    var r = Regs{};
    r.r[1] = .{ 5, dac.dacen | dac.daoutdis, 0, 0 };
    var o = Ops{};
    try std.testing.expectEqual(@as(u16, 0x55), dac.enterStop(&r, &o));
    try std.testing.expectEqual(@as(u32, 0), r.r[1][0]);
    try std.testing.expectEqual(@as(u32, 0), r.r[1][1]);
    try std.testing.expectEqualSlices(u16, &.{ dac.mstp_dac1, dac.mstp_dac0 }, o.disabled[0..o.nd]);
}

test "exit_stop stops at a DAC_B0 failure and otherwise returns DAC_B1's result" {
    var o = Ops{ .fail_on = dac.mstp_dac0 };
    try std.testing.expectEqual(@as(u16, 0x104), dac.exitStop(&o));
    try std.testing.expectEqualStrings("dac_b_exit_stop: mstp0", o.fail_msg.?);
    try std.testing.expectEqual(@as(usize, 1), o.ne);
    var o2 = Ops{ .fail_on = dac.mstp_dac1 };
    try std.testing.expectEqual(@as(u16, 0x104), dac.exitStop(&o2));
    try std.testing.expectEqual(@as(?[]const u8, null), o2.fail_msg);
}

test "the config struct matches ra8_dac_b_cfg_t" {
    try std.testing.expectEqual(@as(usize, 5), @sizeOf(dac.Cfg));
    try std.testing.expectEqual(@as(usize, 2), @offsetOf(dac.Cfg, "internal_output_enabled"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(dac.Cfg, "enable_channel1"));
}
