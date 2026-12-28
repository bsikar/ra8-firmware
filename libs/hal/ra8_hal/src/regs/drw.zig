//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `drw` peripheral register definitions and MMIO accessors.

pub const Ra8DrwAddr = usize;
pub const k_ra8_drw_base_addr: Ra8DrwAddr = 0x40444000;
pub const k_ra8_drw_ns_base_addr: Ra8DrwAddr = 0x50444000;

pub const Ra8DrwOff = u16;
pub const k_ra8_drw_off_control: Ra8DrwOff = 0x000;
pub const k_ra8_drw_off_status: Ra8DrwOff = 0x000;
pub const k_ra8_drw_off_control2: Ra8DrwOff = 0x004;
pub const k_ra8_drw_off_hwrevision: Ra8DrwOff = 0x004;
pub const k_ra8_drw_off_l1start: Ra8DrwOff = 0x010;
pub const k_ra8_drw_off_l2start: Ra8DrwOff = 0x014;
pub const k_ra8_drw_off_l3start: Ra8DrwOff = 0x018;
pub const k_ra8_drw_off_l4start: Ra8DrwOff = 0x01C;
pub const k_ra8_drw_off_l5start: Ra8DrwOff = 0x020;
pub const k_ra8_drw_off_l6start: Ra8DrwOff = 0x024;
pub const k_ra8_drw_off_l1xadd: Ra8DrwOff = 0x028;
pub const k_ra8_drw_off_l2xadd: Ra8DrwOff = 0x02C;
pub const k_ra8_drw_off_l3xadd: Ra8DrwOff = 0x030;
pub const k_ra8_drw_off_l4xadd: Ra8DrwOff = 0x034;
pub const k_ra8_drw_off_l5xadd: Ra8DrwOff = 0x038;
pub const k_ra8_drw_off_l6xadd: Ra8DrwOff = 0x03C;
pub const k_ra8_drw_off_l1yadd: Ra8DrwOff = 0x040;
pub const k_ra8_drw_off_l2yadd: Ra8DrwOff = 0x044;
pub const k_ra8_drw_off_l3yadd: Ra8DrwOff = 0x048;
pub const k_ra8_drw_off_l4yadd: Ra8DrwOff = 0x04C;
pub const k_ra8_drw_off_l5yadd: Ra8DrwOff = 0x050;
pub const k_ra8_drw_off_l6yadd: Ra8DrwOff = 0x054;
pub const k_ra8_drw_off_l1band: Ra8DrwOff = 0x058;
pub const k_ra8_drw_off_l2band: Ra8DrwOff = 0x05C;
pub const k_ra8_drw_off_color1: Ra8DrwOff = 0x064;
pub const k_ra8_drw_off_color2: Ra8DrwOff = 0x068;
pub const k_ra8_drw_off_pattern: Ra8DrwOff = 0x074;
pub const k_ra8_drw_off_size: Ra8DrwOff = 0x078;
pub const k_ra8_drw_off_pitch: Ra8DrwOff = 0x07C;
pub const k_ra8_drw_off_origin: Ra8DrwOff = 0x080;
pub const k_ra8_drw_off_lustart: Ra8DrwOff = 0x090;
pub const k_ra8_drw_off_luxadd: Ra8DrwOff = 0x094;
pub const k_ra8_drw_off_luyadd: Ra8DrwOff = 0x098;
pub const k_ra8_drw_off_lvstarti: Ra8DrwOff = 0x09C;
pub const k_ra8_drw_off_lvstartf: Ra8DrwOff = 0x0A0;
pub const k_ra8_drw_off_lvxaddi: Ra8DrwOff = 0x0A4;
pub const k_ra8_drw_off_lvyaddi: Ra8DrwOff = 0x0A8;
pub const k_ra8_drw_off_lvyxaddf: Ra8DrwOff = 0x0AC;
pub const k_ra8_drw_off_texpitch: Ra8DrwOff = 0x0B4;
pub const k_ra8_drw_off_texmask: Ra8DrwOff = 0x0B8;
pub const k_ra8_drw_off_texorigin: Ra8DrwOff = 0x0BC;
pub const k_ra8_drw_off_irqctl: Ra8DrwOff = 0x0C0;
pub const k_ra8_drw_off_cachectl: Ra8DrwOff = 0x0C4;
pub const k_ra8_drw_off_dliststart: Ra8DrwOff = 0x0C8;
pub const k_ra8_drw_off_perfcount1: Ra8DrwOff = 0x0CC;
pub const k_ra8_drw_off_perfcount2: Ra8DrwOff = 0x0D0;
pub const k_ra8_drw_off_perftrigger: Ra8DrwOff = 0x0D4;
pub const k_ra8_drw_off_texcladdr: Ra8DrwOff = 0x0DC;
pub const k_ra8_drw_off_texcldata: Ra8DrwOff = 0x0E0;
pub const k_ra8_drw_off_texcloffset: Ra8DrwOff = 0x0E4;
pub const k_ra8_drw_off_colkey: Ra8DrwOff = 0x0E8;
pub const k_ra8_drw_off_dbwer: Ra8DrwOff = 0x100;

pub const Ra8DrwBlocksize = u16;
pub const k_ra8_drw_block_bytes: Ra8DrwBlocksize = 0x104;

pub const Ra8DrwStatusMask = u32;
pub const k_ra8_drw_status_busyenum: Ra8DrwStatusMask = (@as(u32, 1) << 0);
pub const k_ra8_drw_status_busywrite: Ra8DrwStatusMask = (@as(u32, 1) << 1);
pub const k_ra8_drw_status_cachedirty: Ra8DrwStatusMask = (@as(u32, 1) << 2);
pub const k_ra8_drw_status_dlistactive: Ra8DrwStatusMask = (@as(u32, 1) << 3);
pub const k_ra8_drw_status_enumirq: Ra8DrwStatusMask = (@as(u32, 1) << 4);
pub const k_ra8_drw_status_dlistirq: Ra8DrwStatusMask = (@as(u32, 1) << 5);
pub const k_ra8_drw_status_busirq: Ra8DrwStatusMask = (@as(u32, 1) << 6);
pub const k_ra8_drw_status_buserrmfb: Ra8DrwStatusMask = (@as(u32, 1) << 8);
pub const k_ra8_drw_status_buserrmtxmrl: Ra8DrwStatusMask = (@as(u32, 1) << 9);
pub const k_ra8_drw_status_buserrmdl: Ra8DrwStatusMask = (@as(u32, 1) << 10);
pub const k_ra8_drw_status_busy_mask: Ra8DrwStatusMask = (k_ra8_drw_status_busyenum | k_ra8_drw_status_busywrite | k_ra8_drw_status_dlistactive);
pub const k_ra8_drw_status_irq_mask: Ra8DrwStatusMask = (k_ra8_drw_status_enumirq | k_ra8_drw_status_dlistirq | k_ra8_drw_status_busirq);
pub const k_ra8_drw_status_buserr_mask: Ra8DrwStatusMask = (k_ra8_drw_status_buserrmfb | k_ra8_drw_status_buserrmtxmrl | k_ra8_drw_status_buserrmdl);

pub const Ra8DrwIrqctlMask = u32;
pub const k_ra8_drw_irqctl_enumirqen: Ra8DrwIrqctlMask = (@as(u32, 1) << 0);
pub const k_ra8_drw_irqctl_dlistirqen: Ra8DrwIrqctlMask = (@as(u32, 1) << 1);
pub const k_ra8_drw_irqctl_enumirqclr: Ra8DrwIrqctlMask = (@as(u32, 1) << 2);
pub const k_ra8_drw_irqctl_dlistirqclr: Ra8DrwIrqctlMask = (@as(u32, 1) << 3);
pub const k_ra8_drw_irqctl_busirqen: Ra8DrwIrqctlMask = (@as(u32, 1) << 4);
pub const k_ra8_drw_irqctl_busirqclr: Ra8DrwIrqctlMask = (@as(u32, 1) << 5);
pub const k_ra8_drw_irqctl_all_clr: Ra8DrwIrqctlMask = (k_ra8_drw_irqctl_enumirqclr | k_ra8_drw_irqctl_dlistirqclr | k_ra8_drw_irqctl_busirqclr);
pub const k_ra8_drw_irqctl_all_en: Ra8DrwIrqctlMask = (k_ra8_drw_irqctl_enumirqen | k_ra8_drw_irqctl_dlistirqen | k_ra8_drw_irqctl_busirqen);

pub const Ra8DrwCachectlMask = u32;
pub const k_ra8_drw_cachectl_cenablefx: Ra8DrwCachectlMask = (@as(u32, 1) << 0);
pub const k_ra8_drw_cachectl_cflushfx: Ra8DrwCachectlMask = (@as(u32, 1) << 1);
pub const k_ra8_drw_cachectl_cenabletx: Ra8DrwCachectlMask = (@as(u32, 1) << 2);
pub const k_ra8_drw_cachectl_cflushtx: Ra8DrwCachectlMask = (@as(u32, 1) << 3);
pub const k_ra8_drw_cachectl_all_en: Ra8DrwCachectlMask = (k_ra8_drw_cachectl_cenablefx | k_ra8_drw_cachectl_cenabletx);
pub const k_ra8_drw_cachectl_all_flush: Ra8DrwCachectlMask = (k_ra8_drw_cachectl_cflushfx | k_ra8_drw_cachectl_cflushtx);

pub const Ra8DrwControl2Mask = u32;
pub const k_ra8_drw_control2_patternenable: Ra8DrwControl2Mask = (@as(u32, 1) << 0);
pub const k_ra8_drw_control2_textureenable: Ra8DrwControl2Mask = (@as(u32, 1) << 1);
pub const k_ra8_drw_control2_patternsourcel5: Ra8DrwControl2Mask = (@as(u32, 1) << 2);
pub const k_ra8_drw_control2_useacb: Ra8DrwControl2Mask = (@as(u32, 1) << 3);
pub const k_ra8_drw_control2_readformath_pos: Ra8DrwControl2Mask = 4;
pub const k_ra8_drw_control2_readformath_mask: Ra8DrwControl2Mask = (@as(u32, 3) << 4);
pub const k_ra8_drw_control2_bsfa: Ra8DrwControl2Mask = (@as(u32, 1) << 6);
pub const k_ra8_drw_control2_bdfa: Ra8DrwControl2Mask = (@as(u32, 1) << 7);
pub const k_ra8_drw_control2_writeformat2_bit: Ra8DrwControl2Mask = (@as(u32, 1) << 8);
pub const k_ra8_drw_control2_bsf: Ra8DrwControl2Mask = (@as(u32, 1) << 9);
pub const k_ra8_drw_control2_bdf: Ra8DrwControl2Mask = (@as(u32, 1) << 10);
pub const k_ra8_drw_control2_bsi: Ra8DrwControl2Mask = (@as(u32, 1) << 11);
pub const k_ra8_drw_control2_bdi: Ra8DrwControl2Mask = (@as(u32, 1) << 12);
pub const k_ra8_drw_control2_bc2: Ra8DrwControl2Mask = (@as(u32, 1) << 13);
pub const k_ra8_drw_control2_textureclampx: Ra8DrwControl2Mask = (@as(u32, 1) << 14);
pub const k_ra8_drw_control2_textureclampy: Ra8DrwControl2Mask = (@as(u32, 1) << 15);
pub const k_ra8_drw_control2_texturefilterx: Ra8DrwControl2Mask = (@as(u32, 1) << 16);
pub const k_ra8_drw_control2_texturefiltery: Ra8DrwControl2Mask = (@as(u32, 1) << 17);
pub const k_ra8_drw_control2_readformatl_pos: Ra8DrwControl2Mask = 18;
pub const k_ra8_drw_control2_readformatl_mask: Ra8DrwControl2Mask = (@as(u32, 3) << 18);
pub const k_ra8_drw_control2_writeformat_pos: Ra8DrwControl2Mask = 20;
pub const k_ra8_drw_control2_writeformat_mask: Ra8DrwControl2Mask = (@as(u32, 3) << 20);
pub const k_ra8_drw_control2_writealpha_pos: Ra8DrwControl2Mask = 22;
pub const k_ra8_drw_control2_writealpha_mask: Ra8DrwControl2Mask = (@as(u32, 3) << 22);
pub const k_ra8_drw_control2_rleenable: Ra8DrwControl2Mask = (@as(u32, 1) << 24);
pub const k_ra8_drw_control2_clutenable: Ra8DrwControl2Mask = (@as(u32, 1) << 25);
pub const k_ra8_drw_control2_colkeyenable: Ra8DrwControl2Mask = (@as(u32, 1) << 26);
pub const k_ra8_drw_control2_clutformat_565: Ra8DrwControl2Mask = (@as(u32, 1) << 27);
pub const k_ra8_drw_control2_bsia: Ra8DrwControl2Mask = (@as(u32, 1) << 28);
pub const k_ra8_drw_control2_bdia: Ra8DrwControl2Mask = (@as(u32, 1) << 29);
pub const k_ra8_drw_control2_rlepixel_pos: Ra8DrwControl2Mask = 30;
pub const k_ra8_drw_control2_rlepixel_mask: Ra8DrwControl2Mask = (@as(u32, 3) << 30);

pub const Ra8DrwControlMask = u32;
pub const k_ra8_drw_control_lim1en: Ra8DrwControlMask = (@as(u32, 1) << 0);
pub const k_ra8_drw_control_lim2en: Ra8DrwControlMask = (@as(u32, 1) << 1);
pub const k_ra8_drw_control_lim3en: Ra8DrwControlMask = (@as(u32, 1) << 2);
pub const k_ra8_drw_control_lim4en: Ra8DrwControlMask = (@as(u32, 1) << 3);
pub const k_ra8_drw_control_lim5en: Ra8DrwControlMask = (@as(u32, 1) << 4);
pub const k_ra8_drw_control_lim6en: Ra8DrwControlMask = (@as(u32, 1) << 5);
pub const k_ra8_drw_control_quad1en: Ra8DrwControlMask = (@as(u32, 1) << 6);
pub const k_ra8_drw_control_quad2en: Ra8DrwControlMask = (@as(u32, 1) << 7);
pub const k_ra8_drw_control_quad3en: Ra8DrwControlMask = (@as(u32, 1) << 8);
pub const k_ra8_drw_control_lim1threshold: Ra8DrwControlMask = (@as(u32, 1) << 9);
pub const k_ra8_drw_control_lim2threshold: Ra8DrwControlMask = (@as(u32, 1) << 10);
pub const k_ra8_drw_control_lim3threshold: Ra8DrwControlMask = (@as(u32, 1) << 11);
pub const k_ra8_drw_control_lim4threshold: Ra8DrwControlMask = (@as(u32, 1) << 12);
pub const k_ra8_drw_control_lim5threshold: Ra8DrwControlMask = (@as(u32, 1) << 13);
pub const k_ra8_drw_control_lim6threshold: Ra8DrwControlMask = (@as(u32, 1) << 14);
pub const k_ra8_drw_control_band1en: Ra8DrwControlMask = (@as(u32, 1) << 15);
pub const k_ra8_drw_control_band2en: Ra8DrwControlMask = (@as(u32, 1) << 16);
pub const k_ra8_drw_control_union12: Ra8DrwControlMask = (@as(u32, 1) << 17);
pub const k_ra8_drw_control_union34: Ra8DrwControlMask = (@as(u32, 1) << 18);
pub const k_ra8_drw_control_union56: Ra8DrwControlMask = (@as(u32, 1) << 19);
pub const k_ra8_drw_control_unionab: Ra8DrwControlMask = (@as(u32, 1) << 20);
pub const k_ra8_drw_control_unioncd: Ra8DrwControlMask = (@as(u32, 1) << 21);
pub const k_ra8_drw_control_spanabort: Ra8DrwControlMask = (@as(u32, 1) << 22);
pub const k_ra8_drw_control_spanstore: Ra8DrwControlMask = (@as(u32, 1) << 23);
pub const k_ra8_drw_control_quad_box: Ra8DrwControlMask = (k_ra8_drw_control_lim1en | k_ra8_drw_control_lim2en | k_ra8_drw_control_lim3en | k_ra8_drw_control_lim4en);
pub const k_ra8_drw_control_triangle: Ra8DrwControlMask = (k_ra8_drw_control_lim1en | k_ra8_drw_control_lim2en | k_ra8_drw_control_lim3en);
pub const k_ra8_drw_control_line_quad: Ra8DrwControlMask = (k_ra8_drw_control_lim1en | k_ra8_drw_control_lim2en | k_ra8_drw_control_lim3en | k_ra8_drw_control_lim4en | k_ra8_drw_control_union12);

pub const Ra8DrwHwrevMask = u32;
pub const k_ra8_drw_hwrev_rev_mask: Ra8DrwHwrevMask = 0x00000FFF;
pub const k_ra8_drw_hwrev_dlr: Ra8DrwHwrevMask = (@as(u32, 1) << 17);
pub const k_ra8_drw_hwrev_fbcache: Ra8DrwHwrevMask = (@as(u32, 1) << 18);
pub const k_ra8_drw_hwrev_txcache: Ra8DrwHwrevMask = (@as(u32, 1) << 19);
pub const k_ra8_drw_hwrev_perfcount: Ra8DrwHwrevMask = (@as(u32, 1) << 20);
pub const k_ra8_drw_hwrev_texclut: Ra8DrwHwrevMask = (@as(u32, 1) << 21);
pub const k_ra8_drw_hwrev_rleunit: Ra8DrwHwrevMask = (@as(u32, 1) << 23);
pub const k_ra8_drw_hwrev_texclut256: Ra8DrwHwrevMask = (@as(u32, 1) << 24);
pub const k_ra8_drw_hwrev_colorkey: Ra8DrwHwrevMask = (@as(u32, 1) << 25);
pub const k_ra8_drw_hwrev_acblend: Ra8DrwHwrevMask = (@as(u32, 1) << 27);
pub const k_ra8_drw_hwrev_reset_value: Ra8DrwHwrevMask = 0x1FBE0017;

pub const Ra8DrwWriteformat = u8;
pub const k_ra8_drw_writefmt_a8: Ra8DrwWriteformat = 0;
pub const k_ra8_drw_writefmt_rgb565: Ra8DrwWriteformat = 1;
pub const k_ra8_drw_writefmt_argb8888: Ra8DrwWriteformat = 2;
pub const k_ra8_drw_writefmt_argb4444: Ra8DrwWriteformat = 3;

pub const Ra8DrwReadformat = u8;
pub const k_ra8_drw_readfmt_a8: Ra8DrwReadformat = 0x0;
pub const k_ra8_drw_readfmt_rgb565: Ra8DrwReadformat = 0x1;
pub const k_ra8_drw_readfmt_argb8888: Ra8DrwReadformat = 0x2;
pub const k_ra8_drw_readfmt_argb4444: Ra8DrwReadformat = 0x3;
pub const k_ra8_drw_readfmt_argb1555: Ra8DrwReadformat = 0x4;
pub const k_ra8_drw_readfmt_aclut44: Ra8DrwReadformat = 0x5;
pub const k_ra8_drw_readfmt_clut8: Ra8DrwReadformat = 0x9;
pub const k_ra8_drw_readfmt_clut4: Ra8DrwReadformat = 0xA;
pub const k_ra8_drw_readfmt_clut2: Ra8DrwReadformat = 0xB;
pub const k_ra8_drw_readfmt_clut1: Ra8DrwReadformat = 0xC;

pub const Ra8DrwWritealpha = u8;
pub const k_ra8_drw_writealpha_color2: Ra8DrwWritealpha = 0;
pub const k_ra8_drw_writealpha_pixel_cov: Ra8DrwWritealpha = 1;
pub const k_ra8_drw_writealpha_zero: Ra8DrwWritealpha = 2;
pub const k_ra8_drw_writealpha_fb: Ra8DrwWritealpha = 3;

pub const Ra8DrwRlepixel = u8;
pub const k_ra8_drw_rle_1byte: Ra8DrwRlepixel = 0;
pub const k_ra8_drw_rle_2byte: Ra8DrwRlepixel = 1;
pub const k_ra8_drw_rle_3byte: Ra8DrwRlepixel = 2;
pub const k_ra8_drw_rle_4byte: Ra8DrwRlepixel = 3;

pub const Ra8DrwPerftrigger = u16;
pub const k_ra8_drw_perfev_disabled: Ra8DrwPerftrigger = 0x0000;
pub const k_ra8_drw_perfev_active_cycles: Ra8DrwPerftrigger = 0x0001;
pub const k_ra8_drw_perfev_fb_read: Ra8DrwPerftrigger = 0x0002;
pub const k_ra8_drw_perfev_fb_write: Ra8DrwPerftrigger = 0x0003;
pub const k_ra8_drw_perfev_tex_read: Ra8DrwPerftrigger = 0x0004;
pub const k_ra8_drw_perfev_invisible: Ra8DrwPerftrigger = 0x0005;
pub const k_ra8_drw_perfev_invisible_idle: Ra8DrwPerftrigger = 0x0006;
pub const k_ra8_drw_perfev_dlist_active: Ra8DrwPerftrigger = 0x0007;
pub const k_ra8_drw_perfev_fb_read_hit: Ra8DrwPerftrigger = 0x0008;
pub const k_ra8_drw_perfev_fb_read_miss: Ra8DrwPerftrigger = 0x0009;
pub const k_ra8_drw_perfev_fb_write_hit: Ra8DrwPerftrigger = 0x000A;
pub const k_ra8_drw_perfev_fb_write_miss: Ra8DrwPerftrigger = 0x000B;
pub const k_ra8_drw_perfev_tex_read_hit: Ra8DrwPerftrigger = 0x000C;
pub const k_ra8_drw_perfev_tex_read_miss: Ra8DrwPerftrigger = 0x000D;
pub const k_ra8_drw_perfev_every_cycle: Ra8DrwPerftrigger = 0x001F;

pub const Ra8DrwPerfcounterId = u8;
pub const k_ra8_drw_perfctr_1: Ra8DrwPerfcounterId = 0;
pub const k_ra8_drw_perfctr_2: Ra8DrwPerfcounterId = 1;

pub const Ra8DrwDlrIndex = u8;
pub const k_ra8_drw_dlr_idx_control: Ra8DrwDlrIndex = 0;
pub const k_ra8_drw_dlr_idx_control2: Ra8DrwDlrIndex = 1;
pub const k_ra8_drw_dlr_idx_color1: Ra8DrwDlrIndex = 25;
pub const k_ra8_drw_dlr_idx_color2: Ra8DrwDlrIndex = 26;
pub const k_ra8_drw_dlr_idx_size: Ra8DrwDlrIndex = 30;
pub const k_ra8_drw_dlr_idx_pitch: Ra8DrwDlrIndex = 31;
pub const k_ra8_drw_dlr_idx_origin: Ra8DrwDlrIndex = 32;
pub const k_ra8_drw_dlr_idx_cachectl: Ra8DrwDlrIndex = 49;

pub const Ra8DrwDlrWord = u32;
pub const k_ra8_drw_dlr_tag_one_index: Ra8DrwDlrWord = 0x80808000;
pub const k_ra8_drw_dlr_eol_byte: Ra8DrwDlrWord = 0x000000FF;
pub const k_ra8_drw_dlr_eol_arg_pos: Ra8DrwDlrWord = 8;
pub const k_ra8_drw_dlr_arg_wait: Ra8DrwDlrWord = 2;
pub const k_ra8_drw_dlr_arg_terminate: Ra8DrwDlrWord = 3;

pub const Ra8DrwGeomLayout = u8;
pub const k_ra8_drw_size_height_pos: Ra8DrwGeomLayout = 16;
pub const k_ra8_drw_pitch_ssd_pos: Ra8DrwGeomLayout = 16;
pub const k_ra8_drw_perftrigger2_pos: Ra8DrwGeomLayout = 16;
pub const k_ra8_drw_color_b_pos: Ra8DrwGeomLayout = 0;
pub const k_ra8_drw_color_g_pos: Ra8DrwGeomLayout = 8;
pub const k_ra8_drw_color_r_pos: Ra8DrwGeomLayout = 16;
pub const k_ra8_drw_color_a_pos: Ra8DrwGeomLayout = 24;
pub const k_ra8_drw_lvyxaddf_lvyaddf_pos: Ra8DrwGeomLayout = 16;

pub const Ra8DrwDimLimits = u16;
pub const k_ra8_drw_max_width_px: Ra8DrwDimLimits = 1024;
pub const k_ra8_drw_max_height_px: Ra8DrwDimLimits = 1024;
pub const k_ra8_drw_max_texpitch_tx: Ra8DrwDimLimits = 2048;
pub const k_ra8_drw_max_texumask: Ra8DrwDimLimits = 2048;
pub const k_ra8_drw_max_texvmask: Ra8DrwDimLimits = 1024;
pub const k_ra8_drw_clut_entries_max: Ra8DrwDimLimits = 256;
pub const k_ra8_drw_min_dim_px: Ra8DrwDimLimits = 1;

pub const Ra8DrwPixelStride = u8;
pub const k_ra8_drw_bytes_px_8bpp: Ra8DrwPixelStride = 1;
pub const k_ra8_drw_bytes_px_16bpp: Ra8DrwPixelStride = 2;
pub const k_ra8_drw_bytes_px_32bpp: Ra8DrwPixelStride = 4;

pub const Ra8DrwDbwerMask = u32;
pub const k_ra8_drw_dbwer_bwe: Ra8DrwDbwerMask = (@as(u32, 1) << 2);

pub const Ra8DrwSubpixel = u8;
pub const k_ra8_drw_subpixel_shift: Ra8DrwSubpixel = 4;
pub const k_ra8_drw_subpixel_unit: Ra8DrwSubpixel = 16;

pub const Ra8DrwTexmaskField = u32;
pub const k_ra8_drw_texmask_umask_pos: Ra8DrwTexmaskField = 0;
pub const k_ra8_drw_texmask_umask_mask: Ra8DrwTexmaskField = 0x000007FF;
pub const k_ra8_drw_texmask_umask_max: Ra8DrwTexmaskField = 2047;
pub const k_ra8_drw_texmask_vmask_pos: Ra8DrwTexmaskField = 11;
pub const k_ra8_drw_texmask_vmask_mask: Ra8DrwTexmaskField = 0x001FFFFF;
pub const k_ra8_drw_texmask_vmask_max: Ra8DrwTexmaskField = 0x001FFFFF;

pub const Ra8DrwColorizeCopy = u32;
pub const k_ra8_drw_colorize_copy_color1: Ra8DrwColorizeCopy = 0x00000000;
pub const k_ra8_drw_colorize_copy_color2: Ra8DrwColorizeCopy = 0xFFFFFFFF;

pub inline fn ra8_drw_reg32(off: Ra8DrwOff) *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_drw_base_addr + @as(u16, off))));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const ra8_drw_off_t = Ra8DrwOff;
pub const ra8_drw_perfcounter_id_t = Ra8DrwPerfcounterId;
pub const ra8_drw_perftrigger_t = Ra8DrwPerftrigger;
pub const ra8_drw_readformat_t = Ra8DrwReadformat;
pub const ra8_drw_rlepixel_t = Ra8DrwRlepixel;
pub const ra8_drw_writeformat_t = Ra8DrwWriteformat;
