//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `glcdc` peripheral register definitions and MMIO accessors.

pub const ra8_display_addr_t = usize;
pub const k_ra8_glcdc_base_addr: ra8_display_addr_t = 0x40342000;
pub const k_ra8_mipi_dsi_base_addr: ra8_display_addr_t = 0x40346000;
pub const k_ra8_mipi_phy_base_addr: ra8_display_addr_t = 0x40346C00;
pub const k_ra8_mipi_csi_base_addr: ra8_display_addr_t = 0x40347000;
pub const k_ra8_ceu_base_addr: ra8_display_addr_t = 0x40348000;

pub const ra8_glcdc_block_off_t = u16;
pub const k_ra8_glcdc_off_gr1_clut0: ra8_glcdc_block_off_t = 0x0000;
pub const k_ra8_glcdc_off_gr1_clut1: ra8_glcdc_block_off_t = 0x0400;
pub const k_ra8_glcdc_off_gr2_clut0: ra8_glcdc_block_off_t = 0x0800;
pub const k_ra8_glcdc_off_gr2_clut1: ra8_glcdc_block_off_t = 0x0C00;
pub const k_ra8_glcdc_off_bg_en: ra8_glcdc_block_off_t = 0x1000;
pub const k_ra8_glcdc_off_bg_per: ra8_glcdc_block_off_t = 0x1004;
pub const k_ra8_glcdc_off_bg_sync: ra8_glcdc_block_off_t = 0x1008;
pub const k_ra8_glcdc_off_bg_vsize: ra8_glcdc_block_off_t = 0x100C;
pub const k_ra8_glcdc_off_bg_hsize: ra8_glcdc_block_off_t = 0x1010;
pub const k_ra8_glcdc_off_bg_bgc: ra8_glcdc_block_off_t = 0x1014;
pub const k_ra8_glcdc_off_bg_mon: ra8_glcdc_block_off_t = 0x1018;
pub const k_ra8_glcdc_off_gr1_en: ra8_glcdc_block_off_t = 0x1100;
pub const k_ra8_glcdc_off_gr1_flmrd: ra8_glcdc_block_off_t = 0x1104;
pub const k_ra8_glcdc_off_gr1_flm1: ra8_glcdc_block_off_t = 0x1108;
pub const k_ra8_glcdc_off_gr1_saddr: ra8_glcdc_block_off_t = 0x110C;
pub const k_ra8_glcdc_off_gr1_flm3: ra8_glcdc_block_off_t = 0x1110;
pub const k_ra8_glcdc_off_gr1_line: ra8_glcdc_block_off_t = 0x1118;
pub const k_ra8_glcdc_off_gr1_fmt: ra8_glcdc_block_off_t = 0x111C;
pub const k_ra8_glcdc_off_gr1_ab1: ra8_glcdc_block_off_t = 0x1120;
pub const k_ra8_glcdc_off_gr1_ab2: ra8_glcdc_block_off_t = 0x1124;
pub const k_ra8_glcdc_off_gr1_size: ra8_glcdc_block_off_t = 0x1128;
pub const k_ra8_glcdc_off_gr1_ab4: ra8_glcdc_block_off_t = 0x112C;
pub const k_ra8_glcdc_off_gr1_ab5: ra8_glcdc_block_off_t = 0x1130;
pub const k_ra8_glcdc_off_gr1_ab6: ra8_glcdc_block_off_t = 0x1134;
pub const k_ra8_glcdc_off_gr1_ab7: ra8_glcdc_block_off_t = 0x1138;
pub const k_ra8_glcdc_off_gr1_ab8: ra8_glcdc_block_off_t = 0x113C;
pub const k_ra8_glcdc_off_gr1_ab9: ra8_glcdc_block_off_t = 0x1140;
pub const k_ra8_glcdc_off_gr1_base: ra8_glcdc_block_off_t = 0x114C;
pub const k_ra8_glcdc_off_gr1_clutint: ra8_glcdc_block_off_t = 0x1150;
pub const k_ra8_glcdc_off_gr1_mon: ra8_glcdc_block_off_t = 0x1154;
pub const k_ra8_glcdc_off_gr2_en: ra8_glcdc_block_off_t = 0x1200;
pub const k_ra8_glcdc_off_gr2_flmrd: ra8_glcdc_block_off_t = 0x1204;
pub const k_ra8_glcdc_off_gr2_flm1: ra8_glcdc_block_off_t = 0x1208;
pub const k_ra8_glcdc_off_gr2_saddr: ra8_glcdc_block_off_t = 0x120C;
pub const k_ra8_glcdc_off_gr2_flm3: ra8_glcdc_block_off_t = 0x1210;
pub const k_ra8_glcdc_off_gr2_line: ra8_glcdc_block_off_t = 0x1218;
pub const k_ra8_glcdc_off_gr2_fmt: ra8_glcdc_block_off_t = 0x121C;
pub const k_ra8_glcdc_off_gr2_ab1: ra8_glcdc_block_off_t = 0x1220;
pub const k_ra8_glcdc_off_gr2_ab2: ra8_glcdc_block_off_t = 0x1224;
pub const k_ra8_glcdc_off_gr2_size: ra8_glcdc_block_off_t = 0x1228;
pub const k_ra8_glcdc_off_gr2_ab4: ra8_glcdc_block_off_t = 0x122C;
pub const k_ra8_glcdc_off_gr2_ab5: ra8_glcdc_block_off_t = 0x1230;
pub const k_ra8_glcdc_off_gr2_ab6: ra8_glcdc_block_off_t = 0x1234;
pub const k_ra8_glcdc_off_gr2_ab7: ra8_glcdc_block_off_t = 0x1238;
pub const k_ra8_glcdc_off_gr2_ab8: ra8_glcdc_block_off_t = 0x123C;
pub const k_ra8_glcdc_off_gr2_ab9: ra8_glcdc_block_off_t = 0x1240;
pub const k_ra8_glcdc_off_gr2_base: ra8_glcdc_block_off_t = 0x124C;
pub const k_ra8_glcdc_off_gr2_clutint: ra8_glcdc_block_off_t = 0x1250;
pub const k_ra8_glcdc_off_gr2_mon: ra8_glcdc_block_off_t = 0x1254;
pub const k_ra8_glcdc_off_gam0: ra8_glcdc_block_off_t = 0x1300;
pub const k_ra8_glcdc_off_gam1: ra8_glcdc_block_off_t = 0x1340;
pub const k_ra8_glcdc_off_gam2: ra8_glcdc_block_off_t = 0x1380;
pub const k_ra8_glcdc_off_out_vlatch: ra8_glcdc_block_off_t = 0x13C0;
pub const k_ra8_glcdc_off_out_set: ra8_glcdc_block_off_t = 0x13C4;
pub const k_ra8_glcdc_off_out_bright1: ra8_glcdc_block_off_t = 0x13C8;
pub const k_ra8_glcdc_off_out_bright2: ra8_glcdc_block_off_t = 0x13CC;
pub const k_ra8_glcdc_off_out_contrast: ra8_glcdc_block_off_t = 0x13D0;
pub const k_ra8_glcdc_off_panel_dtha: ra8_glcdc_block_off_t = 0x13D4;
pub const k_ra8_glcdc_off_out_gamsw: ra8_glcdc_block_off_t = 0x13D8;
pub const k_ra8_glcdc_off_out_clkphase: ra8_glcdc_block_off_t = 0x13E4;
pub const k_ra8_glcdc_off_tcon_tim: ra8_glcdc_block_off_t = 0x1404;
pub const k_ra8_glcdc_off_tcon_stva1: ra8_glcdc_block_off_t = 0x1408;
pub const k_ra8_glcdc_off_tcon_stva2: ra8_glcdc_block_off_t = 0x140C;
pub const k_ra8_glcdc_off_tcon_stvb1: ra8_glcdc_block_off_t = 0x1410;
pub const k_ra8_glcdc_off_tcon_stvb2: ra8_glcdc_block_off_t = 0x1414;
pub const k_ra8_glcdc_off_tcon_stha1: ra8_glcdc_block_off_t = 0x1418;
pub const k_ra8_glcdc_off_tcon_stha2: ra8_glcdc_block_off_t = 0x141C;
pub const k_ra8_glcdc_off_tcon_sthb1: ra8_glcdc_block_off_t = 0x1420;
pub const k_ra8_glcdc_off_tcon_sthb2: ra8_glcdc_block_off_t = 0x1424;
pub const k_ra8_glcdc_off_tcon_de: ra8_glcdc_block_off_t = 0x1428;
pub const k_ra8_glcdc_off_sys_cfg: ra8_glcdc_block_off_t = 0x1440;
pub const k_ra8_glcdc_off_sys_intr: ra8_glcdc_block_off_t = 0x1444;
pub const k_ra8_glcdc_off_sys_clr: ra8_glcdc_block_off_t = 0x1448;
pub const k_ra8_glcdc_off_sys_stat: ra8_glcdc_block_off_t = 0x144C;
pub const k_ra8_glcdc_off_panel_clk: ra8_glcdc_block_off_t = 0x1450;

pub const ra8_glcdc_pixel_fmt_t = u8;
pub const k_ra8_glcdc_fmt_argb8888: ra8_glcdc_pixel_fmt_t = 0x0;
pub const k_ra8_glcdc_fmt_rgb888: ra8_glcdc_pixel_fmt_t = 0x1;
pub const k_ra8_glcdc_fmt_rgb565: ra8_glcdc_pixel_fmt_t = 0x2;
pub const k_ra8_glcdc_fmt_argb1555: ra8_glcdc_pixel_fmt_t = 0x3;
pub const k_ra8_glcdc_fmt_argb4444: ra8_glcdc_pixel_fmt_t = 0x4;
pub const k_ra8_glcdc_fmt_clut8: ra8_glcdc_pixel_fmt_t = 0x5;
pub const k_ra8_glcdc_fmt_clut4: ra8_glcdc_pixel_fmt_t = 0x6;
pub const k_ra8_glcdc_fmt_clut1: ra8_glcdc_pixel_fmt_t = 0x7;

pub inline fn ra8_glcdc_reg32(offset: ra8_glcdc_block_off_t) *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_glcdc_base_addr + @as(u16, offset))));
}

pub const ra8_glcdc_gam_t = extern struct {
    LUT: [8]u32,
    AREA: [8]u32,
};

pub const ra8_glcdc_gam_size_t = u8;
pub const k_ra8_glcdc_gam_block_bytes: ra8_glcdc_gam_size_t = 64;

pub const ra8_glcdc_gam_field_t = u32;
pub const k_ra8_glcdc_gam_lut_gain_h_shift: ra8_glcdc_gam_field_t = 16;
pub const k_ra8_glcdc_gam_lut_gain_l_mask: ra8_glcdc_gam_field_t = 0x000007FF;
pub const k_ra8_glcdc_gam_area_th_h_shift: ra8_glcdc_gam_field_t = 16;
pub const k_ra8_glcdc_gam_area_th_l_mask: ra8_glcdc_gam_field_t = 0x000003FF;

pub const ra8_glcdc_gamsw_bits_t = u32;
pub const k_ra8_glcdc_gamsw_gamon: ra8_glcdc_gamsw_bits_t = 0x00000001;

pub inline fn ra8_glcdc_gam_regs(channel_idx: u8) *volatile ra8_glcdc_gam_t {
    const local_gam_base = [3]u16{
        @intCast(k_ra8_glcdc_off_gam0),
        @intCast(k_ra8_glcdc_off_gam1),
        @intCast(k_ra8_glcdc_off_gam2),
    };
    return @ptrFromInt(k_ra8_glcdc_base_addr + @as(usize, local_gam_base[channel_idx]));
}

pub const ra8_glcdc_ek_timing_t = u16;
pub const k_ra8_glcdc_ek_h_active: ra8_glcdc_ek_timing_t = 1024;
pub const k_ra8_glcdc_ek_v_active: ra8_glcdc_ek_timing_t = 600;
pub const k_ra8_glcdc_ek_h_front: ra8_glcdc_ek_timing_t = 160;
pub const k_ra8_glcdc_ek_h_back: ra8_glcdc_ek_timing_t = 140;
pub const k_ra8_glcdc_ek_h_sync: ra8_glcdc_ek_timing_t = 20;
pub const k_ra8_glcdc_ek_v_front: ra8_glcdc_ek_timing_t = 12;
pub const k_ra8_glcdc_ek_v_back: ra8_glcdc_ek_timing_t = 20;
pub const k_ra8_glcdc_ek_v_sync: ra8_glcdc_ek_timing_t = 3;

pub const ra8_glcdc_ek_clk_t = u32;
pub const k_ra8_glcdc_ek_pixel_clk_hz: ra8_glcdc_ek_clk_t = 51200000;
