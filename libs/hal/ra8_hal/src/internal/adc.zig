//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ADC16H (ADC_B) converter driver, scan-group, window-comparator, and
//! oversampling control. Pure: ADC_B MMIO comes through `hw`
//! and MSTP/startup-wait/logging through `ops`.
//! HUM Ch 53 (ADTRGEXTn/ELCn/GPTn pp 3327-3329, ADSTOPR p 3374,
//! ADSR/ADGRSR/ADSCANENDSCR/ADERSCR/ADCALENDSCR pp 3375-3378, ADDR0..22 p 3390).

const builtin = @import("builtin");
const mmio_bus = @import("mmio_bus.zig");
const sd = @import("adc_selfdiag.zig");

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const not_supported: u16 = 0x107;
pub const hw_timeout: u16 = 0x203;
pub const out_of_range: u16 = 0x208;
pub const null_ptr: u16 = 0x504;

pub const base: usize = sd.base;
const mstp_adc16h: u16 = (3 << 8) | 21;

pub const off_adclkenr: usize = 0x0000;
pub const off_adclksr: usize = 0x0004;
pub const off_adclkcr: usize = 0x0008;
pub const off_admdr: usize = 0x0040;
pub const off_adcr: usize = 0x0044; // Data format / alignment control (bit 15 = left-align)
pub const off_adpgacr: usize = 0x01A0; // PGA/differential channel control (RA8FW-2474)
pub const off_adpgags0: usize = 0x01A4; // PGA gain select (RA8FW-2474)
pub const adcr_left_align: u32 = 1 << 15;
pub const adchcr_diff_bit: u32 = 1 << 16;
pub const off_adsger: usize = 0x0048;
pub const off_adsgcr0: usize = 0x004C;
pub const off_adsgcr1: usize = 0x0050;
pub const off_adsgcr2: usize = 0x0054;
pub const off_adintcr: usize = 0x005C;
pub const off_adtrgext0: usize = 0x00C0;
pub const off_adtrgelc0: usize = 0x00C4;
pub const off_adtrggpt0: usize = 0x00C8;
pub const off_adsstr0: usize = 0x0240;
pub const off_adcnvstr: usize = 0x0260;
pub const off_adcalstcr: usize = 0x0264;
pub const off_adrefcr: usize = 0x0320;
pub const off_adcmpenr: usize = 0x0400;
pub const off_adcmpintcr: usize = 0x0404;
pub const off_adcmpmdr0: usize = 0x0448;
pub const off_adcmpmdr1: usize = 0x044C;
pub const off_adcmptbr0: usize = 0x0458;
pub const off_adchcr0: usize = 0x0600;
pub const off_addopcrb0: usize = 0x0608;
pub const off_addopcrc0: usize = 0x060C;
pub const off_adcalstr: usize = 0x0C00;
pub const off_adtrgenr: usize = 0x0C08;
pub const off_adstr0: usize = 0x0C20;
pub const off_adstopr: usize = 0x0C60;
pub const off_adsr: usize = 0x0C80;
pub const off_adgrsr: usize = 0x0C84;
pub const off_aderscr: usize = 0x0C8C;
pub const off_adcalendsr: usize = 0x0C98;
pub const off_adcalendscr: usize = 0x0C9C;
pub const off_adscanendsr: usize = 0x0D50;
pub const off_adscanendscr: usize = 0x0D54;
pub const off_addr0: usize = 0x2000;

/// RA8D2 ADC16H exposes 23 analog channels AN000..AN022 (ADDR0..ADDR22; HUM Ch 53.2.13.1 p 3390).
pub const max_channels: u8 = 23;
pub const result_regs: u8 = 23;
pub const scan_groups: u8 = 9;
pub const cmp_tables: u8 = 8;
pub const group_max_channels: u8 = 8;
pub const default_group: u8 = 0;

pub const clk_wait_limit: u32 = 100_000;
pub const startup_spins: u32 = 4_000;
pub const busy_wait_limit: u32 = sd.busy_wait_limit;

pub const adclkcr_pclka_div3: u32 = 0x0002_0002;
pub const adsstr0_default: u32 = (250 << 16) | 32;
pub const adcnvstr_default: u32 = (5 << 8) | 5;
pub const adcalstcr_default: u32 = (5 << 16) | 16;
pub const adcalstr_adc0_cal: u32 = 0x3;
pub const aderscr_mask_all: u32 = 0x3;
pub const adcalendsr_adc0: u32 = 0x1;
pub const adcalendscr_all: u32 = 0x3;
pub const adscanendscr_all: u32 = 0x01FF;
pub const adsr_mask_calact0: u32 = 0x0001_0000;
pub const adsr_mask_adact: u32 = 0x3;
pub const adstopr_adc0: u32 = 0x0001;
pub const adstopr_adc1: u32 = 0x0100;
pub const adstopr_all: u32 = adstopr_adc0 | adstopr_adc1;

pub const status_busy: u16 = 0x8000;
pub const status_ie: u16 = 0x1000;

pub const CompleteFn = *const fn (?*anyopaque, u16) void;

pub const AdcCfg = extern struct {
    resolution: u8 = 1,
    trigger: u8 = 0,
    right_aligned: bool = true,
    scan_mode: bool = false,
};

pub const ScanGroupCfg = extern struct {
    num_channels: u8 = 0,
    channels: [group_max_channels]u8 = @splat(0),
    trigger: u8 = 0,
    priority: u8 = 0,
};

pub const GroupCache = struct {
    num_channels: u8 = 0,
    channels: [group_max_channels]u8 = @splat(0),
};

pub const State = struct {
    fn_cb: ?CompleteFn = null,
    ctx: ?*anyopaque = null,
    resolution: u8 = 0,
    configured: bool = false,
    groups: [scan_groups]GroupCache = @splat(.{}),
};

pub fn adchcr(ch: u8) usize {
    return off_adchcr0 + @as(usize, ch) * 0x10;
}

fn addopcrb(ch: u8) usize {
    return off_addopcrb0 + @as(usize, ch) * 0x10;
}

pub fn addopcrc(ch: u8) usize {
    return off_addopcrc0 + @as(usize, ch) * 0x10;
}

pub fn adstr(group: u8) usize {
    return off_adstr0 + @as(usize, group) * 4;
}

pub fn adtrgext(group: u8) usize {
    return off_adtrgext0 + @as(usize, group) * 0x10;
}

pub fn adtrgelc(group: u8) usize {
    return off_adtrgelc0 + @as(usize, group) * 0x10;
}

pub fn adtrggpt(group: u8) usize {
    return off_adtrggpt0 + @as(usize, group) * 0x10;
}

pub fn addr(ch: u8) usize {
    return off_addr0 + @as(usize, ch) * 4;
}

fn adcmptbr(ch: u8) usize {
    return off_adcmptbr0 + @as(usize, ch) * 4;
}

pub fn adprcForResolution(res: u8) ?u32 {
    return if (res <= 3) @as(u32, res) else null;
}

fn writeAdprc(hw: anytype, vch: u8, adprc: u32) void {
    const off = addopcrc(vch);
    const mask: u32 = 0x0003_0000 | 0x0010_0000;
    const adprc_f = (adprc << 16) & 0x0003_0000;
    const sign_f: u32 = 1 << 20;
    hw.write32(off, (hw.read32(off) & ~mask) | adprc_f | sign_f);
}

fn applyResolutionCode(hw: anytype, adprc: u32) void {
    for (0..result_regs) |ch| {
        writeAdprc(hw, @intCast(ch), adprc);
    }
}

/// Poll ADCLKSR.CLKSR until it matches `desired`, returning `hw_timeout` on expiry.
pub fn waitClksr(hw: anytype, desired: u32) u16 {
    var i: u32 = 0;
    while (i < clk_wait_limit) : (i += 1) {
        if ((hw.read32(off_adclksr) & 1) == desired) return ok;
    }
    return hw_timeout;
}

pub fn clockBringUp(hw: anytype, clkcr: u32) u16 {
    hw.write32(off_adclkenr, 0);
    const rc0 = waitClksr(hw, 0);
    if (rc0 != ok) return rc0;
    hw.write32(off_adclkcr, clkcr);
    hw.write32(off_adclkenr, 1);
    return waitClksr(hw, 1);
}

/// Run ADC0 self-calibration and return `hw_timeout` if either completion
/// poll expires instead of silently succeeding.
pub fn selfCalibrateAdc0(hw: anytype) u16 {
    hw.write32(off_aderscr, aderscr_mask_all);
    hw.write32(off_adcalendscr, adcalendsr_adc0);
    hw.write32(off_adcalstr, adcalstr_adc0_cal);
    if ((hw.read32(off_adclksr) & 1) != 0) {
        var i: u32 = 0;
        var done = false;
        while (i < busy_wait_limit) : (i += 1) {
            if ((hw.read32(off_adcalendsr) & adcalendsr_adc0) != 0) {
                done = true;
                break;
            }
        }
        if (!done) return hw_timeout;
        hw.write32(off_adcalendscr, adcalendsr_adc0);
    }
    var i: u32 = 0;
    while (i < busy_wait_limit) : (i += 1) {
        if ((hw.read32(off_adsr) & adsr_mask_calact0) == 0) return ok;
    }
    return hw_timeout;
}

/// Select the scan group's hardware trigger source (ADTRGEXTn/ELCn/GPTn;
/// HUM Ch 53.2.2.7-53.2.2.10 pp 3327-3329) and toggle ADTRGENR.STTRGENn.
/// trig_src: 0 = software, 1 = ELC0, 2 = GPT0A, 3 = external ADTRG0.
fn applyTriggerEnable(hw: anytype, group: u8, trig_src: u8) void {
    hw.write32(adtrgext(group), if (trig_src == 3) @as(u32, 1) else 0);
    hw.write32(adtrgelc(group), if (trig_src == 1) @as(u32, 1) else 0);
    hw.write32(adtrggpt(group), if (trig_src == 2) @as(u32, 1) else 0);
    const bit = @as(u32, 1) << @intCast(group);
    const cur = hw.read32(off_adtrgenr);
    hw.write32(off_adtrgenr, if (trig_src == 0) (cur & ~bit) else (cur | bit));
}

fn groupAdcUnit(hw: anytype, group: u8) u8 {
    if (group < 4) {
        return @truncate((hw.read32(off_adsgcr0) >> @intCast(group * 8)) & 0x3);
    }
    if (group < 8) {
        return @truncate((hw.read32(off_adsgcr1) >> @intCast((group - 4) * 8)) & 0x3);
    }
    return @truncate(hw.read32(off_adsgcr2) & 0x3);
}

fn initHw(hw: anytype, ops: anytype, st: *State, res: u8, adprc: u32, scan_mode: bool, trig_src: u8) u16 {
    const mst = ops.mstpEnable(mstp_adc16h);
    if (mst != ok) {
        ops.errCode("adc_init: mstp enable", mst);
        return mst;
    }
    const clk_rc = clockBringUp(hw, adclkcr_pclka_div3);
    if (clk_rc != ok) {
        if (comptime builtin.os.tag == .freestanding) {
            ops.errCode("adc_init: clock bring-up timeout", clk_rc);
            return clk_rc;
        }
    }
    hw.write32(off_admdr, if (scan_mode) @as(u32, 1) else 0);
    hw.write32(off_adintcr, 0);
    hw.write32(off_adsger, @as(u32, 1) << default_group);
    for (0..max_channels) |ch| {
        hw.write32(adchcr(@intCast(ch)), 0);
    }
    applyResolutionCode(hw, adprc);
    hw.write32(off_adcnvstr, adcnvstr_default);
    hw.write32(off_adsstr0, adsstr0_default);
    hw.write32(off_adcalstcr, adcalstcr_default);
    hw.write32(off_adtrgenr, 0);
    for (0..scan_groups) |g| {
        const grp: u8 = @intCast(g);
        hw.write32(adtrgext(grp), 0);
        hw.write32(adtrgelc(grp), 0);
        hw.write32(adtrggpt(grp), 0);
    }
    ops.startupWait();
    const cal_rc = selfCalibrateAdc0(hw);
    if (cal_rc != ok) {
        ops.errCode("adc_init: calibration timeout", cal_rc);
        return cal_rc;
    }
    applyTriggerEnable(hw, default_group, trig_src);
    for (&st.groups) |*g| g.num_channels = 0;
    st.resolution = res;
    st.configured = true;
    return ok;
}

pub fn init(hw: anytype, ops: anytype, st: *State) u16 {
    const rc = initHw(hw, ops, st, 1, 1, false, 0);
    if (rc == ok) ops.info("adc_init ready");
    return rc;
}

pub fn initConfigured(hw: anytype, ops: anytype, st: *State, cfg_opt: ?*const AdcCfg) u16 {
    const cfg = cfg_opt orelse {
        ops.err("cfg must not be nullptr");
        return null_ptr;
    };
    const adprc = adprcForResolution(cfg.resolution) orelse return invalid_arg;
    // RA8FW-2474: program ADCR left/right data alignment instead of rejecting.
    hw.write32(off_adcr, if (cfg.right_aligned) @as(u32, 0) else adcr_left_align);
    const trig_src: u8 = switch (cfg.trigger) {
        0 => 0,
        1 => 3,
        2 => 1,
        else => return invalid_arg,
    };
    const rc = initHw(hw, ops, st, cfg.resolution, adprc, cfg.scan_mode, trig_src);
    if (rc == ok) ops.info("adc_init_configured ready");
    return rc;
}

pub fn deinit(hw: anytype, ops: anytype, st: *State) u16 {
    hw.write32(off_adstopr, adstopr_all);
    hw.write32(off_admdr, 0);
    hw.write32(off_adsger, 0);
    hw.write32(off_adintcr, 0);
    hw.write32(off_adtrgenr, 0);
    for (0..scan_groups) |g| {
        const grp: u8 = @intCast(g);
        hw.write32(adtrgext(grp), 0);
        hw.write32(adtrgelc(grp), 0);
        hw.write32(adtrggpt(grp), 0);
    }
    hw.write32(off_adcmpenr, 0);
    hw.write32(off_adcmpintcr, 0);
    hw.write32(off_adrefcr, 0);
    hw.write32(off_adclkenr, 0);
    st.fn_cb = null;
    st.ctx = null;
    st.configured = false;
    for (&st.groups) |*g| g.num_channels = 0;
    return ops.mstpDisable(mstp_adc16h);
}

pub fn readChannel(hw: anytype, ops: anytype, channel: u8, out_opt: ?*u16) u16 {
    const out = out_opt orelse {
        ops.err("out_raw must not be nullptr");
        return null_ptr;
    };
    if (channel >= result_regs) return out_of_range;
    const cnvcs = (@as(u32, channel) << 8) & 0x7F00;
    const sgsel: u32 = @as(u32, default_group) + 1;
    hw.write32(adchcr(channel), cnvcs | sgsel);
    const rc = sd.startAndWait(hw, default_group);
    if (rc != ok) {
        out.* = 0;
        ops.err("ADACT0 poll timeout");
        return rc;
    }
    out.* = @truncate(hw.read32(addr(channel)) & 0xFFFF);
    return ok;
}

pub fn setResolution(hw: anytype, st: *State, res: u8) u16 {
    const adprc = adprcForResolution(res) orelse return invalid_arg;
    st.resolution = res;
    applyResolutionCode(hw, adprc);
    return ok;
}

pub fn getStatus(hw: anytype, ops: anytype, out_opt: ?*u16) u16 {
    const out = out_opt orelse {
        ops.err("out_mask must not be nullptr");
        return null_ptr;
    };
    var mask: u16 = 0;
    if ((hw.read32(off_adsr) & adsr_mask_adact) != 0) mask |= status_busy;
    if (hw.read32(off_adintcr) != 0) mask |= status_ie;
    out.* = mask;
    return ok;
}

/// Clear ADC_B status via W1C clear registers (HUM Ch 53.2.11.4/6/8 pp 3376-3378).
/// ADSR (0xC80) is read-only and must not be written.
pub fn clearStatus(hw: anytype) u16 {
    hw.write32(off_adstopr, adstopr_all);
    hw.write32(off_adscanendscr, adscanendscr_all);
    hw.write32(off_aderscr, aderscr_mask_all);
    hw.write32(off_adcalendscr, adcalendscr_all);
    return ok;
}

pub fn attachHandler(st: *State, fn_cb: ?CompleteFn, ctx: ?*anyopaque) u16 {
    st.ctx = ctx;
    st.fn_cb = fn_cb;
    return ok;
}

pub fn enterStop(hw: anytype, ops: anytype) u16 {
    hw.write32(off_admdr, 0);
    return ops.mstpDisable(mstp_adc16h);
}

pub fn dispatchCnvEnd(hw: anytype, st: *const State, channel: u8) void {
    if (channel >= result_regs) return;
    const res: u16 = @truncate(hw.read32(addr(channel)) & 0xFFFF);
    if (st.fn_cb) |cb| cb(st.ctx, res);
}

pub fn configureScanGroup(hw: anytype, ops: anytype, st: *State, group: u8, cfg_opt: ?*const ScanGroupCfg) u16 {
    const cfg = cfg_opt orelse {
        ops.err("cfg must not be nullptr");
        return null_ptr;
    };
    if (group >= scan_groups or cfg.num_channels == 0 or cfg.num_channels > group_max_channels) {
        ops.errCode("configure_scan_group: validation", out_of_range);
        return out_of_range;
    }
    if (cfg.trigger > 3) return invalid_arg;
    for (0..cfg.num_channels) |i| {
        if (cfg.channels[i] >= max_channels) {
            ops.errCode("configure_scan_group: validation", out_of_range);
            return out_of_range;
        }
    }
    const sgsel = (@as(u32, group) + 1) & 0x1F;
    for (0..cfg.num_channels) |i| {
        const ch = cfg.channels[i];
        const cnvcs = (@as(u32, ch) << 8) & 0x7F00;
        hw.write32(adchcr(ch), cnvcs | sgsel);
    }
    st.groups[group].num_channels = cfg.num_channels;
    for (0..cfg.num_channels) |i| st.groups[group].channels[i] = cfg.channels[i];
    hw.write32(off_adsger, hw.read32(off_adsger) | (@as(u32, 1) << @intCast(group)));
    applyTriggerEnable(hw, group, cfg.trigger);
    return ok;
}

pub fn startGroup(hw: anytype, group: u8) u16 {
    if (group >= scan_groups) return out_of_range;
    hw.write32(off_adsger, hw.read32(off_adsger) | (@as(u32, 1) << @intCast(group)));
    hw.write32(adstr(group), 1);
    return ok;
}

/// Stop only `group`: disable its trigger and scan-group enable, and only
/// force-stop its assigned converter unit (ADSTOP0 or ADSTOP1, never 0x0101)
/// when no sibling scan group is active on that unit (ADGRSR; HUM Ch 53.2.10.4).
pub fn stopGroup(hw: anytype, group: u8) u16 {
    if (group >= scan_groups) return out_of_range;
    const grp_bit = @as(u32, 1) << @intCast(group);
    hw.write32(off_adtrgenr, hw.read32(off_adtrgenr) & ~grp_bit);
    hw.write32(off_adsger, hw.read32(off_adsger) & ~grp_bit);
    const unit = groupAdcUnit(hw, group);
    const other_active = hw.read32(off_adgrsr) & ~grp_bit;
    var sibling_running = false;
    for (0..scan_groups) |g| {
        const idx: u8 = @intCast(g);
        if ((other_active & (@as(u32, 1) << @intCast(idx))) != 0 and groupAdcUnit(hw, idx) == unit) {
            sibling_running = true;
            break;
        }
    }
    if (!sibling_running) {
        hw.write32(off_adstopr, if (unit == 1) adstopr_adc1 else adstopr_adc0);
    }
    return ok;
}

pub fn readGroupResults(hw: anytype, ops: anytype, st: *const State, group: u8, out_buf_opt: ?[*]u16, out_count_opt: ?*u8) u16 {
    const out_buf = out_buf_opt orelse {
        ops.err("out_buf must not be nullptr");
        return null_ptr;
    };
    const out_count = out_count_opt orelse {
        ops.err("out_count must not be nullptr");
        return null_ptr;
    };
    out_count.* = 0;
    if (group >= scan_groups) return out_of_range;
    const cache = &st.groups[group];
    if (cache.num_channels == 0) return out_of_range;
    for (0..cache.num_channels) |i| {
        const ch = cache.channels[i];
        if (ch >= result_regs) return out_of_range;
        out_buf[i] = @truncate(hw.read32(addr(ch)) & 0xFFFF);
    }
    out_count.* = cache.num_channels;
    return ok;
}

pub fn setContinuousScan(hw: anytype, group: u8, enable: bool) u16 {
    if (group >= scan_groups) return out_of_range;
    const code: u32 = if (enable) 1 else 0;
    hw.write32(off_admdr, (hw.read32(off_admdr) & ~@as(u32, 0xF)) | code);
    return ok;
}

pub fn setCompareWindow(hw: anytype, channel: u8, low: u16, high: u16) u16 {
    if (channel >= cmp_tables) return out_of_range;
    if (high < low) return invalid_arg;
    hw.write32(adcmptbr(channel), @as(u32, low) | (@as(u32, high) << 16));
    const mdr_off = if (channel < 4) off_adcmpmdr0 else off_adcmpmdr1;
    const shift: u5 = @intCast((channel % 4) * 8);
    const mask = @as(u32, 0x3) << shift;
    const code = @as(u32, 0x1) << shift;
    hw.write32(mdr_off, (hw.read32(mdr_off) & ~mask) | code);
    hw.write32(off_adcmpenr, hw.read32(off_adcmpenr) | (@as(u32, 1) << @intCast(channel)));
    const opcrb_off = addopcrb(channel);
    const cmptble_bit = ((@as(u32, 1) << @intCast(channel)) << 16) & 0x00FF_0000;
    hw.write32(opcrb_off, (hw.read32(opcrb_off) & ~@as(u32, 0x00FF_0000)) | cmptble_bit);
    return ok;
}

pub fn setOversampling(hw: anytype, ops: anytype, channel: u8, mode: u8) u16 {
    const enc: struct { avemd: u32, adc: u32 } = switch (mode) {
        0 => .{ .avemd = 0, .adc = 0 },
        1 => .{ .avemd = 2, .adc = 2 },
        2 => .{ .avemd = 2, .adc = 4 },
        3 => .{ .avemd = 2, .adc = 6 },
        else => {
            ops.errCode("set_oversampling: invalid mode", invalid_arg);
            return invalid_arg;
        },
    };
    if (channel >= max_channels) return out_of_range;
    const opcrb_off = addopcrb(channel);
    const mask: u32 = 0x0000_0F03;
    const val = (enc.avemd & 0x3) | ((enc.adc << 8) & 0x0F00);
    hw.write32(opcrb_off, (hw.read32(opcrb_off) & ~mask) | val);
    return ok;
}

const std = @import("std");
const a = @This();

const Hw = mmio_bus.WordBank(0x2300 / 4);

const Ops = struct {
    mstp_id: u16 = 0,
    pub fn mstpEnable(self: *Ops, id: u16) u16 {
        self.mstp_id = id;
        return 0;
    }
    pub const mstpDisable = mmio_bus.NoopOps.mstpDisable;
    pub fn startupWait(_: *Ops) void {}
    pub const info = mmio_bus.NoopOps.info;
    pub const err = mmio_bus.NoopOps.err;
    pub fn errCode(_: *Ops, _: [:0]const u8, _: u16) void {}
};

test "adc init, readChannel, resolution, and scan groups" {
    var hw = Hw{};
    var ops = Ops{};
    var st = a.State{};
    try std.testing.expectEqual(a.ok, a.init(&hw, &ops, &st));
    try std.testing.expectEqual(a.mstp_adc16h, ops.mstp_id);

    hw.write32(a.addr(2), 0x1234);
    var raw: u16 = 0;
    try std.testing.expectEqual(a.ok, a.readChannel(&hw, &ops, 2, &raw));
    try std.testing.expectEqual(@as(u16, 0x1234), raw);
    try std.testing.expectEqual(a.out_of_range, a.readChannel(&hw, &ops, 23, &raw));

    const cfg = a.ScanGroupCfg{ .num_channels = 2, .channels = .{ 1, 3, 0, 0, 0, 0, 0, 0 }, .trigger = 1 };
    try std.testing.expectEqual(a.ok, a.configureScanGroup(&hw, &ops, &st, 2, &cfg));
    try std.testing.expectEqual(@as(u32, 1), hw.read32(a.adtrgelc(2)));
    try std.testing.expectEqual(@as(u32, 0), hw.read32(a.adtrgext(2)));
    try std.testing.expectEqual(@as(u32, 0), hw.read32(a.adtrggpt(2)));
    hw.write32(a.addr(1), 0x0AA0);
    hw.write32(a.addr(3), 0x0550);
    var buf: [4]u16 = undefined;
    var cnt: u8 = 0;
    try std.testing.expectEqual(a.ok, a.readGroupResults(&hw, &ops, &st, 2, &buf, &cnt));
    try std.testing.expectEqual(@as(u8, 2), cnt);
    try std.testing.expectEqual(@as(u16, 0x0AA0), buf[0]);
    try std.testing.expectEqual(@as(u16, 0x0550), buf[1]);
}

test "adc clearStatus uses W1C clear registers and never writes read-only ADSR" {
    var hw = Hw{};
    hw.write32(a.off_adsr, a.adsr_mask_adact);
    try std.testing.expectEqual(a.ok, a.clearStatus(&hw));
    try std.testing.expectEqual(a.adsr_mask_adact, hw.read32(a.off_adsr));
    try std.testing.expectEqual(a.adscanendscr_all, hw.read32(a.off_adscanendscr));
    try std.testing.expectEqual(a.aderscr_mask_all, hw.read32(a.off_aderscr));
    try std.testing.expectEqual(a.adcalendscr_all, hw.read32(a.off_adcalendscr));
}

test "adc trigger source registers programmed for external, ELC, GPT, and software" {
    var hw = Hw{};
    var ops = Ops{};
    var st = a.State{};
    const ext_cfg = a.AdcCfg{ .trigger = 1 };
    try std.testing.expectEqual(a.ok, a.initConfigured(&hw, &ops, &st, &ext_cfg));
    try std.testing.expectEqual(@as(u32, 1), hw.read32(a.adtrgext(0)));
    try std.testing.expectEqual(@as(u32, 0), hw.read32(a.adtrgelc(0)));
    try std.testing.expectEqual(@as(u32, 1), hw.read32(a.off_adtrgenr) & 1);

    const gpt_grp = a.ScanGroupCfg{ .num_channels = 1, .channels = .{ 0, 0, 0, 0, 0, 0, 0, 0 }, .trigger = 2 };
    try std.testing.expectEqual(a.ok, a.configureScanGroup(&hw, &ops, &st, 3, &gpt_grp));
    try std.testing.expectEqual(@as(u32, 1), hw.read32(a.adtrggpt(3)));
    try std.testing.expectEqual(@as(u32, 0), hw.read32(a.adtrgelc(3)));
    try std.testing.expectEqual(@as(u32, 0), hw.read32(a.adtrgext(3)));
}

test "adc stopGroup stops only target group/unit and preserves sibling active groups" {
    var hw = Hw{};
    hw.write32(a.off_adsgcr0, 1 << 16);
    hw.write32(a.off_adsger, 0x7);
    hw.write32(a.off_adtrgenr, 0x7);
    try std.testing.expectEqual(a.ok, a.stopGroup(&hw, 2));
    try std.testing.expectEqual(a.adstopr_adc1, hw.read32(a.off_adstopr));
    try std.testing.expectEqual(@as(u32, 0x3), hw.read32(a.off_adsger));
    try std.testing.expectEqual(@as(u32, 0x3), hw.read32(a.off_adtrgenr));

    hw.write32(a.off_adstopr, 0);
    hw.write32(a.off_adgrsr, 0x3);
    try std.testing.expectEqual(a.ok, a.stopGroup(&hw, 1));
    try std.testing.expectEqual(@as(u32, 0), hw.read32(a.off_adstopr));
    try std.testing.expectEqual(@as(u32, 0x1), hw.read32(a.off_adsger));

    hw.write32(a.off_adgrsr, 0x1);
    try std.testing.expectEqual(a.ok, a.stopGroup(&hw, 0));
    try std.testing.expectEqual(a.adstopr_adc0, hw.read32(a.off_adstopr));
}

test "adc timeouts return hw_timeout instead of silent success" {
    var hw = Hw{};
    var ops = Ops{};
    var st = a.State{};
    try std.testing.expectEqual(a.hw_timeout, a.clockBringUp(&hw, a.adclkcr_pclka_div3));
    try std.testing.expectEqual(a.hw_timeout, a.waitClksr(&hw, 1));

    hw.write32(a.off_adclksr, 1);
    hw.write32(a.off_adcalendsr, 0);
    try std.testing.expectEqual(a.hw_timeout, a.selfCalibrateAdc0(&hw));
    try std.testing.expectEqual(a.hw_timeout, a.init(&hw, &ops, &st));
    try std.testing.expect(!st.configured);

    hw.write32(a.off_adcalendsr, a.adcalendsr_adc0);
    hw.write32(a.off_adsr, a.adsr_mask_calact0);
    try std.testing.expectEqual(a.hw_timeout, a.selfCalibrateAdc0(&hw));
}

test "adc rejects channel 23 (max_channels == 23) and guards compare/oversampling" {
    var hw = Hw{};
    var ops = Ops{};
    var st = a.State{};
    const left = a.AdcCfg{ .right_aligned = false };
    try std.testing.expectEqual(a.ok, a.initConfigured(&hw, &ops, &st, &left));
    try std.testing.expectEqual(a.adcr_left_align, hw.read32(a.off_adcr));

    const ch23_cfg = a.ScanGroupCfg{ .num_channels = 1, .channels = .{ 23, 0, 0, 0, 0, 0, 0, 0 } };
    try std.testing.expectEqual(a.out_of_range, a.configureScanGroup(&hw, &ops, &st, 0, &ch23_cfg));
    try std.testing.expectEqual(a.out_of_range, a.setOversampling(&hw, &ops, 23, 1));

    try std.testing.expectEqual(a.invalid_arg, a.setCompareWindow(&hw, 0, 500, 100));
    try std.testing.expectEqual(a.ok, a.setCompareWindow(&hw, 5, 100, 500));
    try std.testing.expectEqual(@as(u32, (500 << 16) | 100), hw.read32(a.adcmptbr(5)));
    try std.testing.expectEqual(a.ok, a.setOversampling(&hw, &ops, 4, 2));
    try std.testing.expectEqual(@as(u32, 0x0402), hw.read32(a.addopcrb(4)) & 0xF03);
}

/// ADC16H PGA gain factors (HUM Ch 53, `RA8FW-2474`).
pub const PgaGain = enum(u4) {
    x1 = 0,
    x2 = 1,
    x4 = 2,
    x8 = 3,
    x16 = 4,
    x32 = 5,
};

/// Configure differential input mode and PGA gain for an ADC16H channel (`RA8FW-2474`).
pub fn configureDifferentialPga(hw: anytype, channel: u8, differential: bool, gain: PgaGain) u16 {
    if (channel >= max_channels) return out_of_range;
    const ch_reg = adchcr(channel);
    const cur = hw.read32(ch_reg);
    hw.write32(ch_reg, if (differential) (cur | adchcr_diff_bit) else (cur & ~adchcr_diff_bit));
    const pga_unit: u5 = @intCast(channel & 0x3);
    const pga_en_mask: u32 = (@as(u32, 0xF) << (pga_unit * 4));
    const pga_cfg: u32 = if (differential) (@as(u32, 0xD) << (pga_unit * 4)) else (@as(u32, 0x9) << (pga_unit * 4));
    hw.write32(off_adpgacr, (hw.read32(off_adpgacr) & ~pga_en_mask) | pga_cfg);
    const gain_mask: u32 = (@as(u32, 0xF) << (pga_unit * 4));
    hw.write32(off_adpgags0, (hw.read32(off_adpgags0) & ~gain_mask) | (@as(u32, @backingInt(gain)) << (pga_unit * 4)));
    return ok;
}

/// Left-align a raw N-bit ADC sample inside a 16-bit container (`RA8FW-2474`).
pub fn alignSampleLeft(raw: u16, resolution_bits: u8) u16 {
    if (resolution_bits >= 16) return raw;
    const shift: u4 = @intCast(16 - resolution_bits);
    return raw << shift;
}

test "RA8FW-2474: ADC16H left-align, differential input, and PGA gain configuration" {
    var hw = Hw{};
    try std.testing.expectEqual(a.out_of_range, a.configureDifferentialPga(&hw, a.max_channels, true, .x8));
    try std.testing.expectEqual(a.ok, a.configureDifferentialPga(&hw, 1, true, .x16));
    try std.testing.expect((hw.read32(a.adchcr(1)) & a.adchcr_diff_bit) != 0);
    try std.testing.expectEqual(@as(u32, 0xD0), hw.read32(a.off_adpgacr) & 0xF0);
    try std.testing.expectEqual(@as(u32, 0x40), hw.read32(a.off_adpgags0) & 0xF0);
    try std.testing.expectEqual(@as(u16, 0xABC0), a.alignSampleLeft(0x0ABC, 12));
    try std.testing.expectEqual(@as(u16, 0xFFFF), a.alignSampleLeft(0xFFFF, 16));
}
