//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `glcdc` peripheral register definitions and MMIO accessors.

pub const Ra8DisplayAddr = usize;
pub const k_ra8_glcdc_base_addr: Ra8DisplayAddr = 0x40342000;
pub const k_ra8_mipi_dsi_base_addr: Ra8DisplayAddr = 0x40346000;
pub const k_ra8_mipi_phy_base_addr: Ra8DisplayAddr = 0x40346C00;
pub const k_ra8_mipi_csi_base_addr: Ra8DisplayAddr = 0x40347000;
pub const k_ra8_ceu_base_addr: Ra8DisplayAddr = 0x40348000;

pub const Ra8GlcdcBlockOff = u16;
pub const k_ra8_glcdc_off_gr1_clut0: Ra8GlcdcBlockOff = 0x0000;
pub const k_ra8_glcdc_off_gr1_clut1: Ra8GlcdcBlockOff = 0x0400;
pub const k_ra8_glcdc_off_gr2_clut0: Ra8GlcdcBlockOff = 0x0800;
pub const k_ra8_glcdc_off_gr2_clut1: Ra8GlcdcBlockOff = 0x0C00;
pub const k_ra8_glcdc_off_bg_en: Ra8GlcdcBlockOff = 0x1000;
pub const k_ra8_glcdc_off_bg_per: Ra8GlcdcBlockOff = 0x1004;
pub const k_ra8_glcdc_off_bg_sync: Ra8GlcdcBlockOff = 0x1008;
pub const k_ra8_glcdc_off_bg_vsize: Ra8GlcdcBlockOff = 0x100C;
pub const k_ra8_glcdc_off_bg_hsize: Ra8GlcdcBlockOff = 0x1010;
pub const k_ra8_glcdc_off_bg_bgc: Ra8GlcdcBlockOff = 0x1014;
pub const k_ra8_glcdc_off_bg_mon: Ra8GlcdcBlockOff = 0x1018;
pub const k_ra8_glcdc_off_gr1_en: Ra8GlcdcBlockOff = 0x1100;
pub const k_ra8_glcdc_off_gr1_flmrd: Ra8GlcdcBlockOff = 0x1104;
pub const k_ra8_glcdc_off_gr1_flm1: Ra8GlcdcBlockOff = 0x1108;
pub const k_ra8_glcdc_off_gr1_saddr: Ra8GlcdcBlockOff = 0x110C;
pub const k_ra8_glcdc_off_gr1_flm3: Ra8GlcdcBlockOff = 0x1110;
pub const k_ra8_glcdc_off_gr1_line: Ra8GlcdcBlockOff = 0x1118;
pub const k_ra8_glcdc_off_gr1_fmt: Ra8GlcdcBlockOff = 0x111C;
pub const k_ra8_glcdc_off_gr1_ab1: Ra8GlcdcBlockOff = 0x1120;
pub const k_ra8_glcdc_off_gr1_ab2: Ra8GlcdcBlockOff = 0x1124;
pub const k_ra8_glcdc_off_gr1_size: Ra8GlcdcBlockOff = 0x1128;
pub const k_ra8_glcdc_off_gr1_ab4: Ra8GlcdcBlockOff = 0x112C;
pub const k_ra8_glcdc_off_gr1_ab5: Ra8GlcdcBlockOff = 0x1130;
pub const k_ra8_glcdc_off_gr1_ab6: Ra8GlcdcBlockOff = 0x1134;
pub const k_ra8_glcdc_off_gr1_ab7: Ra8GlcdcBlockOff = 0x1138;
pub const k_ra8_glcdc_off_gr1_ab8: Ra8GlcdcBlockOff = 0x113C;
pub const k_ra8_glcdc_off_gr1_ab9: Ra8GlcdcBlockOff = 0x1140;
pub const k_ra8_glcdc_off_gr1_base: Ra8GlcdcBlockOff = 0x114C;
pub const k_ra8_glcdc_off_gr1_clutint: Ra8GlcdcBlockOff = 0x1150;
pub const k_ra8_glcdc_off_gr1_mon: Ra8GlcdcBlockOff = 0x1154;
pub const k_ra8_glcdc_off_gr2_en: Ra8GlcdcBlockOff = 0x1200;
pub const k_ra8_glcdc_off_gr2_flmrd: Ra8GlcdcBlockOff = 0x1204;
pub const k_ra8_glcdc_off_gr2_flm1: Ra8GlcdcBlockOff = 0x1208;
pub const k_ra8_glcdc_off_gr2_saddr: Ra8GlcdcBlockOff = 0x120C;
pub const k_ra8_glcdc_off_gr2_flm3: Ra8GlcdcBlockOff = 0x1210;
pub const k_ra8_glcdc_off_gr2_line: Ra8GlcdcBlockOff = 0x1218;
pub const k_ra8_glcdc_off_gr2_fmt: Ra8GlcdcBlockOff = 0x121C;
pub const k_ra8_glcdc_off_gr2_ab1: Ra8GlcdcBlockOff = 0x1220;
pub const k_ra8_glcdc_off_gr2_ab2: Ra8GlcdcBlockOff = 0x1224;
pub const k_ra8_glcdc_off_gr2_size: Ra8GlcdcBlockOff = 0x1228;
pub const k_ra8_glcdc_off_gr2_ab4: Ra8GlcdcBlockOff = 0x122C;
pub const k_ra8_glcdc_off_gr2_ab5: Ra8GlcdcBlockOff = 0x1230;
pub const k_ra8_glcdc_off_gr2_ab6: Ra8GlcdcBlockOff = 0x1234;
pub const k_ra8_glcdc_off_gr2_ab7: Ra8GlcdcBlockOff = 0x1238;
pub const k_ra8_glcdc_off_gr2_ab8: Ra8GlcdcBlockOff = 0x123C;
pub const k_ra8_glcdc_off_gr2_ab9: Ra8GlcdcBlockOff = 0x1240;
pub const k_ra8_glcdc_off_gr2_base: Ra8GlcdcBlockOff = 0x124C;
pub const k_ra8_glcdc_off_gr2_clutint: Ra8GlcdcBlockOff = 0x1250;
pub const k_ra8_glcdc_off_gr2_mon: Ra8GlcdcBlockOff = 0x1254;
pub const k_ra8_glcdc_off_gam0: Ra8GlcdcBlockOff = 0x1300;
pub const k_ra8_glcdc_off_gam1: Ra8GlcdcBlockOff = 0x1340;
pub const k_ra8_glcdc_off_gam2: Ra8GlcdcBlockOff = 0x1380;
pub const k_ra8_glcdc_off_out_vlatch: Ra8GlcdcBlockOff = 0x13C0;
pub const k_ra8_glcdc_off_out_set: Ra8GlcdcBlockOff = 0x13C4;
pub const k_ra8_glcdc_off_out_bright1: Ra8GlcdcBlockOff = 0x13C8;
pub const k_ra8_glcdc_off_out_bright2: Ra8GlcdcBlockOff = 0x13CC;
pub const k_ra8_glcdc_off_out_contrast: Ra8GlcdcBlockOff = 0x13D0;
pub const k_ra8_glcdc_off_panel_dtha: Ra8GlcdcBlockOff = 0x13D4;
pub const k_ra8_glcdc_off_out_gamsw: Ra8GlcdcBlockOff = 0x13D8;
pub const k_ra8_glcdc_off_out_clkphase: Ra8GlcdcBlockOff = 0x13E4;
pub const k_ra8_glcdc_off_tcon_tim: Ra8GlcdcBlockOff = 0x1404;
pub const k_ra8_glcdc_off_tcon_stva1: Ra8GlcdcBlockOff = 0x1408;
pub const k_ra8_glcdc_off_tcon_stva2: Ra8GlcdcBlockOff = 0x140C;
pub const k_ra8_glcdc_off_tcon_stvb1: Ra8GlcdcBlockOff = 0x1410;
pub const k_ra8_glcdc_off_tcon_stvb2: Ra8GlcdcBlockOff = 0x1414;
pub const k_ra8_glcdc_off_tcon_stha1: Ra8GlcdcBlockOff = 0x1418;
pub const k_ra8_glcdc_off_tcon_stha2: Ra8GlcdcBlockOff = 0x141C;
pub const k_ra8_glcdc_off_tcon_sthb1: Ra8GlcdcBlockOff = 0x1420;
pub const k_ra8_glcdc_off_tcon_sthb2: Ra8GlcdcBlockOff = 0x1424;
pub const k_ra8_glcdc_off_tcon_de: Ra8GlcdcBlockOff = 0x1428;
pub const k_ra8_glcdc_off_sys_cfg: Ra8GlcdcBlockOff = 0x1440;
pub const k_ra8_glcdc_off_sys_intr: Ra8GlcdcBlockOff = 0x1444;
pub const k_ra8_glcdc_off_sys_clr: Ra8GlcdcBlockOff = 0x1448;
pub const k_ra8_glcdc_off_sys_stat: Ra8GlcdcBlockOff = 0x144C;
pub const k_ra8_glcdc_off_panel_clk: Ra8GlcdcBlockOff = 0x1450;

pub const Ra8GlcdcPixelFmt = u8;
pub const k_ra8_glcdc_fmt_argb8888: Ra8GlcdcPixelFmt = 0x0;
pub const k_ra8_glcdc_fmt_rgb888: Ra8GlcdcPixelFmt = 0x1;
pub const k_ra8_glcdc_fmt_rgb565: Ra8GlcdcPixelFmt = 0x2;
pub const k_ra8_glcdc_fmt_argb1555: Ra8GlcdcPixelFmt = 0x3;
pub const k_ra8_glcdc_fmt_argb4444: Ra8GlcdcPixelFmt = 0x4;
pub const k_ra8_glcdc_fmt_clut8: Ra8GlcdcPixelFmt = 0x5;
pub const k_ra8_glcdc_fmt_clut4: Ra8GlcdcPixelFmt = 0x6;
pub const k_ra8_glcdc_fmt_clut1: Ra8GlcdcPixelFmt = 0x7;

pub inline fn ra8_glcdc_reg32(offset: Ra8GlcdcBlockOff) *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_glcdc_base_addr + @as(u16, offset))));
}

pub const Ra8GlcdcGam = extern struct {
    LUT: [8]u32,
    AREA: [8]u32,
};

pub const Ra8GlcdcGamSize = u8;
pub const k_ra8_glcdc_gam_block_bytes: Ra8GlcdcGamSize = 64;

pub const Ra8GlcdcGamField = u32;
pub const k_ra8_glcdc_gam_lut_gain_h_shift: Ra8GlcdcGamField = 16;
pub const k_ra8_glcdc_gam_lut_gain_l_mask: Ra8GlcdcGamField = 0x000007FF;
pub const k_ra8_glcdc_gam_area_th_h_shift: Ra8GlcdcGamField = 16;
pub const k_ra8_glcdc_gam_area_th_l_mask: Ra8GlcdcGamField = 0x000003FF;

pub const Ra8GlcdcGamswBits = u32;
pub const k_ra8_glcdc_gamsw_gamon: Ra8GlcdcGamswBits = 0x00000001;

pub inline fn ra8_glcdc_gam_regs(channel_idx: u8) *volatile Ra8GlcdcGam {
    const local_gam_base = [3]u16{
        @intCast(k_ra8_glcdc_off_gam0),
        @intCast(k_ra8_glcdc_off_gam1),
        @intCast(k_ra8_glcdc_off_gam2),
    };
    return @ptrFromInt(k_ra8_glcdc_base_addr + @as(usize, local_gam_base[channel_idx]));
}

pub const Ra8GlcdcEkTiming = u16;
pub const k_ra8_glcdc_ek_h_active: Ra8GlcdcEkTiming = 1024;
pub const k_ra8_glcdc_ek_v_active: Ra8GlcdcEkTiming = 600;
pub const k_ra8_glcdc_ek_h_front: Ra8GlcdcEkTiming = 160;
pub const k_ra8_glcdc_ek_h_back: Ra8GlcdcEkTiming = 140;
pub const k_ra8_glcdc_ek_h_sync: Ra8GlcdcEkTiming = 20;
pub const k_ra8_glcdc_ek_v_front: Ra8GlcdcEkTiming = 12;
pub const k_ra8_glcdc_ek_v_back: Ra8GlcdcEkTiming = 20;
pub const k_ra8_glcdc_ek_v_sync: Ra8GlcdcEkTiming = 3;

pub const Ra8GlcdcEkClk = u32;
pub const k_ra8_glcdc_ek_pixel_clk_hz: Ra8GlcdcEkClk = 51200000;

// Phase B compat aliases for external callers outside libs/hal.
pub const ra8_glcdc_pixel_fmt_t = Ra8GlcdcPixelFmt;
