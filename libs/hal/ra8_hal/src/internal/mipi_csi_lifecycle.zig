//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MIPI CSI-2 receiver lifecycle (RA8FW-641): init, deinit, reset and
//! start/stop receive, the last part of ra8_mipi_csi. Registers, module
//! stop, logging and handler detach go through a `csi` ops value so host
//! tests can use a fake register file.

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const invalid_state: u16 = 0x104;
pub const hw_timeout: u16 = 0x203;
pub const null_ptr: u16 = 0x504;

pub const off_mct0: u16 = 0x010;
const off_mct2: u16 = 0x018;
pub const off_mct3: u16 = 0x01C;
const off_rtct: u16 = 0x028;
const off_rtst: u16 = 0x02C;
pub const off_epct: u16 = 0x040;
pub const off_emct: u16 = 0x044;
pub const off_dtel: u16 = 0x060;
pub const off_dteh: u16 = 0x064;
pub const off_rxie: u16 = 0x078;
pub const off_dlie0: u16 = 0x088;
const off_dlie1: u16 = 0x098;
pub const off_vcie0: u16 = 0x108;
pub const vc_stride: u16 = 0x10;
pub const vc_count: u8 = 16;
pub const off_pmie: u16 = 0x208;
pub const off_gsct: u16 = 0x280;
pub const off_gsie: u16 = 0x28C;

pub const mct3_rxen: u32 = 0x0000_0001;
const rtct_vsrst: u32 = 0x0000_0001;
const rtst_vsrsts: u32 = 0x0000_0001;
pub const mct0_vdln: u32 = 0x0000_000F;
pub const mct0_zlmd: u32 = 0x0001_0000;
pub const mct0_edmd: u32 = 0x0002_0000;
pub const mct0_rvmd: u32 = 0x0008_0000;
const mct0_grmd: u32 = 0x0010_0000;
pub const mct0_eccv13: u32 = 0x0100_0000;
pub const mct0_lfsren: u32 = 0x0200_0000;
pub const mct2_field: u32 = 0x0000_01FF;
pub const mct2_frrskw_shift: u5 = 16;
pub const epct_field: u32 = 0x0000_7FFF;
pub const epct_ssp_shift: u5 = 16;
pub const epct_epdop: u32 = 0x0000_8000;
pub const epct_epden: u32 = 0x8000_0000;
pub const emct_vlsien: u32 = 0x0000_0030;
pub const emct_vlsien_shift: u5 = 4;
pub const emct_eotpen: u32 = 0x0000_0040;
pub const gsct_shth: u32 = 0x0000_007F;
pub const gsct_gfif: u32 = 0x0001_0000;
pub const shth_max: u8 = 0x0F;
pub const vlsien_max: u8 = 3;
const reset_spin_max: u16 = 1024;

/// Mirrors `ra8_mipi_csi_config_t`; enums are
/// carried as their u8 storage so out-of-range values reach validation.
pub const Config = extern struct {
    lanes: u8 = 0,
    generic_rule: bool = false,
    eccv13: bool = false,
    lfsren: bool = false,
    zlmd: bool = false,
    edmd: bool = false,
    rvmd: bool = false,
    frrclk: u16 = 0,
    frrskw: u16 = 0,
    epd_enable: bool = false,
    epd_option_2: bool = false,
    epd_long_spacer: u16 = 0,
    epd_short_spacer: u16 = 0,
    vlsien: u8 = 0,
    eotp_enable: bool = false,
    dt_low_mask: u32 = 0,
    dt_high_mask: u32 = 0,
    rx_irq_mask: u32 = 0,
    dl_irq_mask: [2]u32 = @splat(0),
    vc_irq_mask: [16]u32 = @splat(0),
    pm_irq_mask: u32 = 0,
    short_irq_mask: u32 = 0,
    short_threshold: u8 = 0,
    short_store_enable: bool = false,
};

comptime {
    if (@sizeOf(Config) != 116) @compileError("Config must match ra8_mipi_csi_config_t (116 B)");
    if (@offsetOf(Config, "vc_irq_mask") != 40) @compileError("vc_irq_mask offset");
    if (@offsetOf(Config, "short_threshold") != 112) @compileError("short_threshold offset");
}

fn bit(on: bool, mask: u32) u32 {
    return if (on) mask else 0;
}

pub fn validate(cfg: *const Config) u16 {
    if (cfg.lanes != 1 and cfg.lanes != 2) return invalid_arg;
    if (cfg.vlsien > vlsien_max) return invalid_arg;
    if (@as(u32, cfg.epd_long_spacer) & ~epct_field != 0) return invalid_arg;
    if (@as(u32, cfg.epd_short_spacer) & ~epct_field != 0) return invalid_arg;
    if (cfg.short_threshold > shth_max) return invalid_arg;
    return ok;
}

pub fn encodeMct0(cfg: *const Config) u32 {
    return (@as(u32, cfg.lanes) & mct0_vdln) |
        bit(cfg.generic_rule, mct0_grmd) |
        bit(cfg.eccv13, mct0_eccv13) |
        bit(cfg.lfsren, mct0_lfsren) |
        bit(cfg.zlmd, mct0_zlmd) |
        bit(cfg.edmd, mct0_edmd) |
        bit(cfg.rvmd, mct0_rvmd);
}

pub fn programReceiver(csi: anytype, cfg: *const Config) void {
    csi.write32(off_mct0, encodeMct0(cfg));
    const mct2 = ((@as(u32, cfg.frrskw) & mct2_field) << mct2_frrskw_shift) |
        (@as(u32, cfg.frrclk) & mct2_field);
    csi.write32(off_mct2, mct2);
    const epct = (@as(u32, cfg.epd_long_spacer) & epct_field) |
        ((@as(u32, cfg.epd_short_spacer) & epct_field) << epct_ssp_shift) |
        bit(cfg.epd_option_2, epct_epdop) | bit(cfg.epd_enable, epct_epden);
    csi.write32(off_epct, epct);
    const emct = ((@as(u32, cfg.vlsien) << emct_vlsien_shift) & emct_vlsien) |
        bit(cfg.eotp_enable, emct_eotpen);
    csi.write32(off_emct, emct);
    csi.write32(off_dtel, cfg.dt_low_mask);
    csi.write32(off_dteh, cfg.dt_high_mask);
    const gsct = (@as(u32, cfg.short_threshold) & gsct_shth) |
        bit(cfg.short_store_enable, gsct_gfif);
    csi.write32(off_gsct, gsct);
}

/// Writes RXIE, DLIE0/1, VCIE0..15, PMIE and GSIE; `cfg` null clears them.
fn programIrqMasks(csi: anytype, cfg: ?*const Config) void {
    csi.write32(off_rxie, if (cfg) |c| c.rx_irq_mask else 0);
    csi.write32(off_dlie0, if (cfg) |c| c.dl_irq_mask[0] else 0);
    csi.write32(off_dlie1, if (cfg) |c| c.dl_irq_mask[1] else 0);
    var vc: u8 = 0;
    while (vc < vc_count) : (vc += 1) {
        const off = off_vcie0 + @as(u16, vc) * vc_stride;
        csi.write32(off, if (cfg) |c| c.vc_irq_mask[vc] else 0);
    }
    csi.write32(off_pmie, if (cfg) |c| c.pm_irq_mask else 0);
    csi.write32(off_gsie, if (cfg) |c| c.short_irq_mask else 0);
}

pub fn waitResetIdle(csi: anytype) u16 {
    var i: u16 = 0;
    while (i < reset_spin_max) : (i += 1) {
        if (csi.read32(off_rtst) & rtst_vsrsts == 0) return ok;
    }
    return hw_timeout;
}

pub fn init(csi: anytype, maybe_cfg: ?*const Config) u16 {
    const cfg = maybe_cfg orelse {
        csi.err("cfg must not be nullptr");
        return null_ptr;
    };
    const cfg_rc = validate(cfg);
    if (cfg_rc != ok) return fail(csi, "mipi_csi_init: cfg out of range", cfg_rc);
    const mst_rc = csi.mstpEnable();
    if (mst_rc != ok) return fail(csi, "mipi_csi_init: mstp enable", mst_rc);
    csi.write32(off_mct3, 0);
    const rst_rc = waitResetIdle(csi);
    if (rst_rc != ok) return fail(csi, "mipi_csi_init: vsrsts spin", rst_rc);
    programReceiver(csi, cfg);
    programIrqMasks(csi, cfg);
    csi.infoVal("mipi_csi_init lanes", cfg.lanes);
    return ok;
}

fn fail(csi: anytype, msg: [:0]const u8, rc: u16) u16 {
    csi.errVal(msg, rc);
    return rc;
}

pub fn deinit(csi: anytype) u16 {
    csi.write32(off_mct3, 0);
    csi.write32(off_rtct, rtct_vsrst);
    programIrqMasks(csi, null);
    csi.detachAll();
    return csi.mstpDisable();
}

pub fn reset(csi: anytype) u16 {
    csi.write32(off_rtct, rtct_vsrst);
    return waitResetIdle(csi);
}

pub fn startReceive(csi: anytype) u16 {
    if (csi.read32(off_mct3) & mct3_rxen != 0) {
        return fail(csi, "mipi_csi start: already running", invalid_state);
    }
    csi.write32(off_mct3, mct3_rxen);
    csi.info("mipi_csi start_receive");
    return ok;
}

pub fn stopReceive(csi: anytype) u16 {
    csi.write32(off_mct3, 0);
    csi.write32(off_rtct, rtct_vsrst);
    csi.info("mipi_csi stop_receive");
    return ok;
}

const std = @import("std");
const lc = @This();

const Fake = struct {
    regs: [0x300 / 4]u32 = @splat(0),
    rtst_busy_reads: u16 = 0,
    mstp_rc: u16 = 0,
    mstp_on: bool = false,
    detached: bool = false,
    errs: u8 = 0,
    last_err: u16 = 0,
    infos: u8 = 0,
    info_val: u32 = 0,

    pub fn read32(f: *Fake, off: u16) u32 {
        if (off == lc.off_rtst and f.rtst_busy_reads > 0) {
            f.rtst_busy_reads -= 1;
            return lc.rtst_vsrsts;
        }
        return f.regs[off / 4];
    }
    pub fn write32(f: *Fake, off: u16, value: u32) void {
        f.regs[off / 4] = value;
    }
    pub fn err(f: *Fake, _: [:0]const u8) void {
        f.errs += 1;
    }
    pub fn errVal(f: *Fake, _: [:0]const u8, code: u16) void {
        f.errs += 1;
        f.last_err = code;
    }
    pub fn info(f: *Fake, _: [:0]const u8) void {
        f.infos += 1;
    }
    pub fn infoVal(f: *Fake, _: [:0]const u8, value: u32) void {
        f.infos += 1;
        f.info_val = value;
    }
    pub fn mstpEnable(f: *Fake) u16 {
        f.mstp_on = f.mstp_rc == 0;
        return f.mstp_rc;
    }
    pub fn mstpDisable(f: *Fake) u16 {
        f.mstp_on = false;
        return f.mstp_rc;
    }
    pub fn detachAll(f: *Fake) void {
        f.detached = true;
    }
};

fn goodCfg() lc.Config {
    var c: lc.Config = .{};
    c.lanes = 2;
    c.generic_rule = true;
    c.eccv13 = true;
    c.frrclk = 0x1AB;
    c.frrskw = 0x3FF;
    c.epd_enable = true;
    c.epd_long_spacer = 0x1234;
    c.epd_short_spacer = 0x0042;
    c.vlsien = 2;
    c.eotp_enable = true;
    c.dt_low_mask = 0xDEAD_BEEF;
    c.dt_high_mask = 0x0000_00FF;
    c.rx_irq_mask = 0x11;
    c.dl_irq_mask = .{ 0x22, 0x33 };
    c.vc_irq_mask[15] = 0x44;
    c.pm_irq_mask = 0xFF;
    c.short_irq_mask = 0x55;
    c.short_threshold = 7;
    c.short_store_enable = true;
    return c;
}

test "Config layout matches the C struct" {
    try std.testing.expectEqual(@as(usize, 116), @sizeOf(lc.Config));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(lc.Config, "frrclk"));
    try std.testing.expectEqual(@as(usize, 18), @offsetOf(lc.Config, "vlsien"));
    try std.testing.expectEqual(@as(usize, 104), @offsetOf(lc.Config, "pm_irq_mask"));
}

test "validate rejects each out-of-range field" {
    var c = goodCfg();
    try std.testing.expectEqual(lc.ok, lc.validate(&c));
    c.lanes = 3;
    try std.testing.expectEqual(lc.invalid_arg, lc.validate(&c));
    c = goodCfg();
    c.vlsien = 4;
    try std.testing.expectEqual(lc.invalid_arg, lc.validate(&c));
    c = goodCfg();
    c.epd_long_spacer = 0x8000;
    try std.testing.expectEqual(lc.invalid_arg, lc.validate(&c));
    c = goodCfg();
    c.epd_short_spacer = 0x8000;
    try std.testing.expectEqual(lc.invalid_arg, lc.validate(&c));
    c = goodCfg();
    c.short_threshold = 0x10;
    try std.testing.expectEqual(lc.invalid_arg, lc.validate(&c));
}

test "init programs every register and logs the lane count" {
    var f = Fake{ .rtst_busy_reads = 3 };
    f.regs[lc.off_mct3 / 4] = lc.mct3_rxen;
    const c = goodCfg();
    try std.testing.expectEqual(lc.ok, lc.init(&f, &c));
    try std.testing.expect(f.mstp_on);
    try std.testing.expectEqual(@as(u32, 0), f.regs[lc.off_mct3 / 4]);
    try std.testing.expectEqual(@as(u32, 2 | lc.mct0_grmd | lc.mct0_eccv13), f.regs[lc.off_mct0 / 4]);
    try std.testing.expectEqual(@as(u32, (0x1FF << 16) | 0x1AB), f.regs[lc.off_mct2 / 4]);
    try std.testing.expectEqual(@as(u32, 0x1234 | (0x42 << 16) | lc.epct_epden), f.regs[lc.off_epct / 4]);
    try std.testing.expectEqual(@as(u32, 0x20 | lc.emct_eotpen), f.regs[lc.off_emct / 4]);
    try std.testing.expectEqual(@as(u32, 0xDEAD_BEEF), f.regs[lc.off_dtel / 4]);
    try std.testing.expectEqual(@as(u32, 7 | lc.gsct_gfif), f.regs[lc.off_gsct / 4]);
    try std.testing.expectEqual(@as(u32, 0x33), f.regs[lc.off_dlie1 / 4]);
    try std.testing.expectEqual(@as(u32, 0x44), f.regs[(lc.off_vcie0 + 15 * lc.vc_stride) / 4]);
    try std.testing.expectEqual(@as(u32, 0x55), f.regs[lc.off_gsie / 4]);
    try std.testing.expectEqual(@as(u32, 2), f.info_val);
}

test "init null cfg logs once and returns null_ptr" {
    var f = Fake{};
    try std.testing.expectEqual(lc.null_ptr, lc.init(&f, null));
    try std.testing.expectEqual(@as(u8, 1), f.errs);
    try std.testing.expect(!f.mstp_on);
}

test "init stops at bad cfg, mstp failure and reset timeout" {
    var f = Fake{};
    var c = goodCfg();
    c.lanes = 0;
    try std.testing.expectEqual(lc.invalid_arg, lc.init(&f, &c));
    try std.testing.expect(!f.mstp_on);
    f = Fake{ .mstp_rc = 0x201 };
    c = goodCfg();
    try std.testing.expectEqual(@as(u16, 0x201), lc.init(&f, &c));
    try std.testing.expectEqual(@as(u16, 0x201), f.last_err);
    f = Fake{ .rtst_busy_reads = lc.reset_spin_max };
    try std.testing.expectEqual(lc.hw_timeout, lc.init(&f, &c));
    try std.testing.expectEqual(lc.hw_timeout, f.last_err);
    try std.testing.expectEqual(@as(u32, 0), f.regs[lc.off_mct0 / 4]);
}

test "deinit clears masks, resets, detaches and gates the clock" {
    var f = Fake{ .mstp_on = true };
    const c = goodCfg();
    lc.programIrqMasks(&f, &c);
    f.regs[lc.off_mct3 / 4] = lc.mct3_rxen;
    try std.testing.expectEqual(lc.ok, lc.deinit(&f));
    try std.testing.expectEqual(@as(u32, 0), f.regs[lc.off_mct3 / 4]);
    try std.testing.expectEqual(lc.rtct_vsrst, f.regs[lc.off_rtct / 4]);
    try std.testing.expectEqual(@as(u32, 0), f.regs[lc.off_pmie / 4]);
    try std.testing.expectEqual(@as(u32, 0), f.regs[(lc.off_vcie0 + 15 * lc.vc_stride) / 4]);
    try std.testing.expect(f.detached and !f.mstp_on);
}

test "reset writes VSRST and waits for idle" {
    var f = Fake{ .rtst_busy_reads = 5 };
    try std.testing.expectEqual(lc.ok, lc.reset(&f));
    try std.testing.expectEqual(lc.rtct_vsrst, f.regs[lc.off_rtct / 4]);
    f = Fake{ .rtst_busy_reads = lc.reset_spin_max };
    try std.testing.expectEqual(lc.hw_timeout, lc.reset(&f));
    try std.testing.expectEqual(@as(u8, 0), f.errs);
}

test "start refuses when running; stop clears RXEN and resets" {
    var f = Fake{};
    try std.testing.expectEqual(lc.ok, lc.startReceive(&f));
    try std.testing.expectEqual(lc.mct3_rxen, f.regs[lc.off_mct3 / 4]);
    try std.testing.expectEqual(lc.invalid_state, lc.startReceive(&f));
    try std.testing.expectEqual(lc.invalid_state, f.last_err);
    try std.testing.expectEqual(lc.ok, lc.stopReceive(&f));
    try std.testing.expectEqual(@as(u32, 0), f.regs[lc.off_mct3 / 4]);
    try std.testing.expectEqual(lc.rtct_vsrst, f.regs[lc.off_rtct / 4]);
    try std.testing.expectEqual(@as(u8, 2), f.infos);
}
