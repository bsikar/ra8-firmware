//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Graphics LCD Controller (GLCDC) core logic (HUM Ch 63), parameterized
//! over `hw`; HAL export exports live in `glcdc.zig`.

const common = struct {
    pub const k_ra8_ok: u16 = 0;
    pub const k_ra8_err_invalid_arg: u16 = 0x103;
    pub const k_ra8_err_invalid_state: u16 = 0x104;
    pub const k_ra8_err_invalid_size: u16 = 0x105;
    pub const k_ra8_err_not_supported: u16 = 0x107;
    pub const k_ra8_err_hw_timeout: u16 = 0x203;
    pub const k_ra8_err_validation_failed: u16 = 0x501;
    pub const k_ra8_err_null_ptr: u16 = 0x504;
};

pub const base: usize = 0x4034_2000;
pub const mstp_glcdc: u16 = (2 << 8) | 4;

pub const addr_prcr: usize = 0x4001_E3FA;
pub const addr_pdctrgd: usize = 0x4001_E110;
pub const addr_lcdckdivcr: usize = 0x4001_E05E;
pub const addr_lcdckcr: usize = 0x4001_E05F;
pub const addr_hococr: usize = 0x4001_E036;

pub const prcr_unlock_lpm: u16 = 0xA502;
pub const prcr_unlock_cgc: u16 = 0xA501;
pub const prcr_relock: u16 = 0xA500;

pub const pdctrgd_on: u8 = 0x00;
const pdctrgd_pdpgsf: u8 = 0x80;
pub const pdctrgd_status: u8 = 0xC0;
pub const lcdck_sreq: u8 = 0x40;
pub const lcdck_srdy_mask: u8 = 0x80;
pub const lcdck_sel_pll1r: u8 = 0x08;
pub const lcdckdivcr_div4: u8 = 0x02;
pub const hococr_run: u8 = 0x00;
pub const power_poll_max: u32 = 0x1_0000;

pub const off_bg_en: usize = 0x1000;
pub const off_bg_per: usize = 0x1004;
pub const off_bg_sync: usize = 0x1008;
pub const off_bg_vsize: usize = 0x100C;
pub const off_bg_hsize: usize = 0x1010;
pub const off_bg_bgc: usize = 0x1014;

pub const off_gr1_en: usize = 0x1100;
pub const off_gr1_flmrd: usize = 0x1104;
pub const off_gr1_saddr: usize = 0x110C;
pub const off_gr1_flm3: usize = 0x1110;
pub const off_gr1_line: usize = 0x1118;
pub const off_gr1_fmt: usize = 0x111C;
pub const off_gr1_ab1: usize = 0x1120;
pub const off_gr1_ab2: usize = 0x1124;
pub const off_gr1_size: usize = 0x1128;
pub const off_gr1_ab4: usize = 0x112C;
pub const off_gr1_ab5: usize = 0x1130;
pub const off_gr1_ab7: usize = 0x1138;

pub const off_gr2_en: usize = 0x1200;
pub const off_gr2_flmrd: usize = 0x1204;
pub const off_gr2_ab1: usize = 0x1220;
pub const off_gr2_ab2: usize = 0x1224;
pub const off_gr2_size: usize = 0x1228;
pub const off_gr2_ab4: usize = 0x122C;
pub const off_gr2_ab5: usize = 0x1230;
pub const off_gr2_ab7: usize = 0x1238;

pub const off_out_vlatch: usize = 0x13C0;
pub const off_out_set: usize = 0x13C4;
const off_out_bright1: usize = 0x13C8;
const off_out_bright2: usize = 0x13CC;
const off_out_contrast: usize = 0x13D0;
const off_panel_dtha: usize = 0x13D4;
pub const off_out_clkphase: usize = 0x13E4;

pub const off_tcon_tim: usize = 0x1404;
pub const off_tcon_stva1: usize = 0x1408;
pub const off_tcon_stva2: usize = 0x140C;
pub const off_tcon_stvb1: usize = 0x1410;
pub const off_tcon_stvb2: usize = 0x1414;
pub const off_tcon_stha1: usize = 0x1418;
pub const off_tcon_stha2: usize = 0x141C;
pub const off_tcon_sthb1: usize = 0x1420;
pub const off_tcon_sthb2: usize = 0x1424;
pub const off_tcon_de: usize = 0x1428;

pub const off_sys_cfg: usize = 0x1440;
pub const off_sys_stat: usize = 0x144C;
const off_panel_clk: usize = 0x1450;

pub const Timing = extern struct {
    h_active: u16,
    h_front: u16,
    h_back: u16,
    h_sync: u16,
    v_active: u16,
    v_front: u16,
    v_back: u16,
    v_sync: u16,
};

pub const Config = extern struct {
    framebuffer_addr: u32,
    width_px: u16,
    height_px: u16,
    format: u8,
    timing: Timing,
};

comptime {
    if (@sizeOf(Timing) != 16) @compileError("Timing must be 16 bytes");
    if (@sizeOf(Config) != 28 or @offsetOf(Config, "timing") != 10)
        @compileError("Config must match ra8_glcdc_config_t");
}

pub const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u32) callconv(.c) void;

pub const State = struct {
    fn_cb: ?EventFn = null,
    ctx: ?*anyopaque = null,
};

const PanelTiming = struct {
    h_active: u32,
    h_back: u32,
    h_sync: u32,
    h_total: u32,
    v_active: u32,
    v_back: u32,
    v_sync: u32,
    v_total: u32,
};

fn graphicsPowerOn(hw: anytype) void {
    hw.syscWrite16(addr_prcr, prcr_unlock_cgc);
    hw.syscWrite8(addr_hococr, hococr_run);
    hw.syscWrite16(addr_prcr, prcr_relock);

    hw.syscWrite16(addr_prcr, prcr_unlock_lpm);
    var i: u32 = 0;
    while (i < power_poll_max) : (i += 1) {
        const cond = (hw.syscRead8(addr_pdctrgd) & pdctrgd_status) == pdctrgd_pdpgsf;
        if (hw.poll8(addr_pdctrgd, i, cond)) break;
    }
    hw.syscWrite8(addr_pdctrgd, pdctrgd_on);
    i = 0;
    while (i < power_poll_max) : (i += 1) {
        const cond = (hw.syscRead8(addr_pdctrgd) & pdctrgd_status) == 0;
        if (hw.poll8(addr_pdctrgd, i, cond)) break;
    }
    hw.syscWrite16(addr_prcr, prcr_relock);

    hw.syscWrite16(addr_prcr, prcr_unlock_cgc);
    hw.syscWrite8(addr_lcdckcr, lcdck_sreq);
    i = 0;
    while (i < power_poll_max) : (i += 1) {
        const cond = (hw.syscRead8(addr_lcdckcr) & lcdck_srdy_mask) != 0;
        if (hw.poll8(addr_lcdckcr, i, cond)) break;
    }
    hw.syscWrite8(addr_lcdckdivcr, lcdckdivcr_div4);
    hw.syscWrite8(addr_lcdckcr, lcdck_sreq | lcdck_sel_pll1r);
    hw.syscWrite8(addr_lcdckcr, lcdck_sel_pll1r);
    i = 0;
    while (i < power_poll_max) : (i += 1) {
        const cond = (hw.syscRead8(addr_lcdckcr) & lcdck_srdy_mask) == 0;
        if (hw.poll8(addr_lcdckcr, i, cond)) break;
    }
    hw.syscWrite16(addr_prcr, prcr_relock);
}

fn programTcon(hw: anytype, t: PanelTiming) void {
    hw.write32(off_out_clkphase, 0);
    hw.write32(off_tcon_tim, 0);
    hw.write32(off_tcon_stva1, t.v_sync);
    hw.write32(off_tcon_stva2, 0 | (1 << 4));
    hw.write32(off_tcon_stha1, t.h_sync);
    hw.write32(off_tcon_stha2, 7);
    hw.write32(off_tcon_stvb1, ((t.v_sync + t.v_back) << 16) | t.v_active);
    hw.write32(off_tcon_stvb2, 2 | (1 << 4));
    hw.write32(off_tcon_sthb1, ((t.h_sync + t.h_back) << 16) | t.h_active);
    hw.write32(off_tcon_sthb2, 0);
    hw.write32(off_tcon_de, 0);
}

fn programBg(hw: anytype, t: PanelTiming) void {
    const sync_min: u32 = 1;
    hw.write32(off_bg_per, (t.v_total << 16) | t.h_total);
    hw.write32(off_bg_sync, (sync_min << 16) | sync_min);
    hw.write32(off_bg_hsize, ((t.h_back + sync_min) << 16) | t.h_active);
    hw.write32(off_bg_vsize, ((t.v_back + sync_min) << 16) | t.v_active);
    hw.write32(off_bg_bgc, 0);
}

fn programGr1(hw: anytype, t: PanelTiming, fb_addr: u32, fb_fmt: u16, fb_w: u16, fb_h: u16) void {
    hw.write32(off_gr1_fmt, @as(u32, fb_fmt) << 28);
    hw.write32(off_gr1_saddr, fb_addr);
    const line_bytes: u32 = @as(u32, fb_w) * 2;
    hw.write32(off_gr1_flm3, line_bytes << 16);
    const datanum: u32 = (line_bytes / 64) -% 1;
    const lnnum: u32 = @as(u32, fb_h) -% 1;
    hw.write32(off_gr1_line, (lnnum << 16) | datanum);
    hw.write32(off_gr1_size, (t.h_back << 16) | fb_w);
    hw.write32(off_gr1_ab2, (t.v_back << 16) | fb_h);
    hw.write32(off_gr1_ab4, (t.v_back << 16) | fb_h);
    hw.write32(off_gr1_ab5, (t.h_back << 16) | fb_w);
    hw.write32(off_gr1_ab1, 1);
    hw.write32(off_gr1_flmrd, 0);
    hw.write32(off_gr1_ab7, 0);
}

fn programGr2(hw: anytype, t: PanelTiming) void {
    hw.write32(off_gr2_size, (t.h_back << 16) | t.h_active);
    hw.write32(off_gr2_ab2, (t.v_back << 16) | t.v_active);
    hw.write32(off_gr2_ab4, (t.v_back << 16) | t.v_active);
    hw.write32(off_gr2_ab5, (t.h_back << 16) | t.h_active);
    hw.write32(off_gr2_ab7, 0);
    hw.write32(off_gr2_ab1, 1);
    hw.write32(off_gr2_flmrd, 0);
}

fn programOut(hw: anytype) void {
    const bright_mid: u32 = 512;
    const contrast_mid: u32 = 128;
    hw.write32(off_out_set, 0);
    hw.write32(off_panel_dtha, 0);
    hw.write32(off_out_bright1, bright_mid);
    hw.write32(off_out_bright2, (bright_mid << 16) | bright_mid);
    hw.write32(off_out_contrast, (contrast_mid << 16) | (contrast_mid << 8) | contrast_mid);
}

pub fn init(hw: anytype, cfg_opt: ?*const Config) u16 {
    const cfg = cfg_opt orelse {
        hw.logErr("cfg must not be nullptr");
        return common.k_ra8_err_null_ptr;
    };
    graphicsPowerOn(hw);
    const mst_err = hw.mstpEnable(mstp_glcdc);
    if (mst_err != common.k_ra8_ok) {
        hw.logErrVal("glcdc_init: mstp enable", mst_err);
        return mst_err;
    }
    hw.write32(off_bg_en, 1 << 16);
    hw.write32(off_panel_clk, (1 << 8) | (1 << 6) | 0x02);
    const tm = cfg.timing;
    const pt: PanelTiming = .{
        .h_active = tm.h_active,
        .h_back = tm.h_back,
        .h_sync = tm.h_sync,
        .h_total = @as(u32, tm.h_active) + tm.h_front + tm.h_back + tm.h_sync,
        .v_active = tm.v_active,
        .v_back = tm.v_back,
        .v_sync = tm.v_sync,
        .v_total = @as(u32, tm.v_active) + tm.v_front + tm.v_back + tm.v_sync,
    };
    programTcon(hw, pt);
    programBg(hw, pt);
    programGr1(hw, pt, cfg.framebuffer_addr, cfg.format, cfg.width_px, cfg.height_px);
    programGr2(hw, pt);
    programOut(hw);
    hw.logInfoVal("glcdc_init fb", cfg.framebuffer_addr);
    return common.k_ra8_ok;
}

pub fn start(hw: anytype, enable: bool) u16 {
    if (!enable) {
        hw.write32(off_bg_en, 1 << 16);
        hw.write32(off_sys_cfg, 0);
        return common.k_ra8_ok;
    }
    var bg_en = hw.read32(off_bg_en);
    bg_en |= (1 << 8);
    hw.write32(off_bg_en, bg_en);
    bg_en |= (1 << 0);
    hw.write32(off_bg_en, bg_en);
    hw.write32(off_sys_cfg, 1);
    hw.write32(off_out_vlatch, 1);
    hw.write32(off_gr1_en, 1);
    hw.write32(off_gr2_en, 1);
    return common.k_ra8_ok;
}

pub fn setDithering(hw: anytype, mode: u8) u16 {
    const sel: u32 = switch (mode) {
        0 => 0,
        1 => 2,
        2 => 3,
        else => return common.k_ra8_err_invalid_arg,
    };
    hw.write32(off_panel_dtha, sel << 8);
    return common.k_ra8_ok;
}

pub fn setBrightness(hw: anytype, r: u8, g: u8, b: u8) u16 {
    hw.write32(off_out_bright1, g);
    hw.write32(off_out_bright2, (@as(u32, b) << 16) | r);
    return common.k_ra8_ok;
}

pub fn setContrast(hw: anytype, r: u8, g: u8, b: u8) u16 {
    hw.write32(off_out_contrast, (@as(u32, g) << 16) | (@as(u32, b) << 8) | r);
    return common.k_ra8_ok;
}

pub fn deinit(hw: anytype, s: *State) u16 {
    hw.write32(off_sys_cfg, 0);
    hw.write32(off_bg_en, 0);
    hw.write32(off_gr1_en, 0);
    s.fn_cb = null;
    s.ctx = null;
    return hw.mstpDisable(mstp_glcdc);
}

pub fn dispatch(hw: anytype, s: *const State) void {
    const mask = hw.read32(off_sys_stat);
    hw.write32(off_sys_stat, 0);
    if (s.fn_cb) |cb| cb(s.ctx, mask);
}

// --- tests ---

const std = @import("std");
const glcdc = @This();

const MockHw = struct {
    bg_en: u32 = 0,
    sys_cfg: u32 = 0,
    sys_stat: u32 = 0x5,
    dtha: u32 = 0,
    bright1: u32 = 0,
    bright2: u32 = 0,
    contrast: u32 = 0,
    panel_clk: u32 = 0,
    mstp_enabled: bool = false,

    pub fn read32(self: *MockHw, off: usize) u32 {
        return switch (off) {
            glcdc.off_bg_en => self.bg_en,
            glcdc.off_sys_stat => self.sys_stat,
            else => 0,
        };
    }
    pub fn write32(self: *MockHw, off: usize, val: u32) void {
        switch (off) {
            glcdc.off_bg_en => self.bg_en = val,
            glcdc.off_sys_cfg => self.sys_cfg = val,
            glcdc.off_sys_stat => self.sys_stat = val,
            glcdc.off_panel_dtha => self.dtha = val,
            glcdc.off_out_bright1 => self.bright1 = val,
            glcdc.off_out_bright2 => self.bright2 = val,
            glcdc.off_out_contrast => self.contrast = val,
            glcdc.off_panel_clk => self.panel_clk = val,
            else => {},
        }
    }
    pub fn syscRead8(_: *MockHw, _: usize) u8 {
        return glcdc.pdctrgd_pdpgsf;
    }
    pub fn syscWrite8(_: *MockHw, _: usize, _: u8) void {}
    pub fn syscWrite16(_: *MockHw, _: usize, _: u16) void {}
    pub fn poll8(_: *MockHw, _: usize, _: u32, _: bool) bool {
        return true;
    }
    pub fn mstpEnable(self: *MockHw, _: u16) u16 {
        self.mstp_enabled = true;
        return 0;
    }
    pub fn mstpDisable(self: *MockHw, _: u16) u16 {
        self.mstp_enabled = false;
        return 0;
    }
    pub fn logInfoVal(_: *MockHw, _: [*:0]const u8, _: u32) void {}
    pub fn logErr(_: *MockHw, _: [*:0]const u8) void {}
    pub fn logErrVal(_: *MockHw, _: [*:0]const u8, _: u16) void {}
};

test "init programs clocks and start enables pipeline" {
    var hw = MockHw{};
    const cfg: glcdc.Config = .{
        .framebuffer_addr = 0x2200_0000,
        .width_px = 1024,
        .height_px = 600,
        .format = 0,
        .timing = .{ .h_active = 1024, .h_front = 160, .h_back = 140, .h_sync = 20, .v_active = 600, .v_front = 12, .v_back = 20, .v_sync = 3 },
    };
    try std.testing.expectEqual(@as(u16, 0), glcdc.init(&hw, &cfg));
    try std.testing.expect(hw.mstp_enabled);
    try std.testing.expectEqual(@as(u32, (1 << 8) | (1 << 6) | 2), hw.panel_clk);
    try std.testing.expectEqual(@as(u16, 0), glcdc.start(&hw, true));
    try std.testing.expectEqual(@as(u32, (1 << 16) | (1 << 8) | 1), hw.bg_en);
    try std.testing.expectEqual(@as(u32, 1), hw.sys_cfg);
    try std.testing.expectEqual(@as(u16, 0x103), glcdc.setDithering(&hw, 9));
}
