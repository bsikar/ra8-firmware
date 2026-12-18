//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `drw` peripheral register definitions and MMIO accessors.

pub const ra8_drw_addr_t = usize;
pub const k_ra8_drw_base_addr: ra8_drw_addr_t = 0x40444000;
pub const k_ra8_drw_ns_base_addr: ra8_drw_addr_t = 0x50444000;

pub const ra8_drw_off_t = u16;
pub const k_ra8_drw_off_control: ra8_drw_off_t = 0x000;
pub const k_ra8_drw_off_status: ra8_drw_off_t = 0x000;
pub const k_ra8_drw_off_control2: ra8_drw_off_t = 0x004;
pub const k_ra8_drw_off_hwrevision: ra8_drw_off_t = 0x004;
pub const k_ra8_drw_off_l1start: ra8_drw_off_t = 0x010;
pub const k_ra8_drw_off_l2start: ra8_drw_off_t = 0x014;
pub const k_ra8_drw_off_l3start: ra8_drw_off_t = 0x018;
pub const k_ra8_drw_off_l4start: ra8_drw_off_t = 0x01C;
pub const k_ra8_drw_off_l5start: ra8_drw_off_t = 0x020;
pub const k_ra8_drw_off_l6start: ra8_drw_off_t = 0x024;
pub const k_ra8_drw_off_l1xadd: ra8_drw_off_t = 0x028;
pub const k_ra8_drw_off_l2xadd: ra8_drw_off_t = 0x02C;
pub const k_ra8_drw_off_l3xadd: ra8_drw_off_t = 0x030;
pub const k_ra8_drw_off_l4xadd: ra8_drw_off_t = 0x034;
pub const k_ra8_drw_off_l5xadd: ra8_drw_off_t = 0x038;
pub const k_ra8_drw_off_l6xadd: ra8_drw_off_t = 0x03C;
pub const k_ra8_drw_off_l1yadd: ra8_drw_off_t = 0x040;
pub const k_ra8_drw_off_l2yadd: ra8_drw_off_t = 0x044;
pub const k_ra8_drw_off_l3yadd: ra8_drw_off_t = 0x048;
pub const k_ra8_drw_off_l4yadd: ra8_drw_off_t = 0x04C;
pub const k_ra8_drw_off_l5yadd: ra8_drw_off_t = 0x050;
pub const k_ra8_drw_off_l6yadd: ra8_drw_off_t = 0x054;
pub const k_ra8_drw_off_l1band: ra8_drw_off_t = 0x058;
pub const k_ra8_drw_off_l2band: ra8_drw_off_t = 0x05C;
pub const k_ra8_drw_off_color1: ra8_drw_off_t = 0x064;
pub const k_ra8_drw_off_color2: ra8_drw_off_t = 0x068;
pub const k_ra8_drw_off_pattern: ra8_drw_off_t = 0x074;
pub const k_ra8_drw_off_size: ra8_drw_off_t = 0x078;
pub const k_ra8_drw_off_pitch: ra8_drw_off_t = 0x07C;
pub const k_ra8_drw_off_origin: ra8_drw_off_t = 0x080;
pub const k_ra8_drw_off_lustart: ra8_drw_off_t = 0x090;
pub const k_ra8_drw_off_luxadd: ra8_drw_off_t = 0x094;
pub const k_ra8_drw_off_luyadd: ra8_drw_off_t = 0x098;
pub const k_ra8_drw_off_lvstarti: ra8_drw_off_t = 0x09C;
pub const k_ra8_drw_off_lvstartf: ra8_drw_off_t = 0x0A0;
pub const k_ra8_drw_off_lvxaddi: ra8_drw_off_t = 0x0A4;
pub const k_ra8_drw_off_lvyaddi: ra8_drw_off_t = 0x0A8;
pub const k_ra8_drw_off_lvyxaddf: ra8_drw_off_t = 0x0AC;
pub const k_ra8_drw_off_texpitch: ra8_drw_off_t = 0x0B4;
pub const k_ra8_drw_off_texmask: ra8_drw_off_t = 0x0B8;
pub const k_ra8_drw_off_texorigin: ra8_drw_off_t = 0x0BC;
pub const k_ra8_drw_off_irqctl: ra8_drw_off_t = 0x0C0;
pub const k_ra8_drw_off_cachectl: ra8_drw_off_t = 0x0C4;
pub const k_ra8_drw_off_dliststart: ra8_drw_off_t = 0x0C8;
pub const k_ra8_drw_off_perfcount1: ra8_drw_off_t = 0x0CC;
pub const k_ra8_drw_off_perfcount2: ra8_drw_off_t = 0x0D0;
pub const k_ra8_drw_off_perftrigger: ra8_drw_off_t = 0x0D4;
pub const k_ra8_drw_off_texcladdr: ra8_drw_off_t = 0x0DC;
pub const k_ra8_drw_off_texcldata: ra8_drw_off_t = 0x0E0;
pub const k_ra8_drw_off_texcloffset: ra8_drw_off_t = 0x0E4;
pub const k_ra8_drw_off_colkey: ra8_drw_off_t = 0x0E8;
pub const k_ra8_drw_off_dbwer: ra8_drw_off_t = 0x100;

pub const ra8_drw_blocksize_t = u16;
pub const k_ra8_drw_block_bytes: ra8_drw_blocksize_t = 0x104;

pub const ra8_drw_status_mask_t = u32;
pub const k_ra8_drw_status_busyenum: ra8_drw_status_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_drw_status_busywrite: ra8_drw_status_mask_t = (@as(u32, 1) << 1);
pub const k_ra8_drw_status_cachedirty: ra8_drw_status_mask_t = (@as(u32, 1) << 2);
pub const k_ra8_drw_status_dlistactive: ra8_drw_status_mask_t = (@as(u32, 1) << 3);
pub const k_ra8_drw_status_enumirq: ra8_drw_status_mask_t = (@as(u32, 1) << 4);
pub const k_ra8_drw_status_dlistirq: ra8_drw_status_mask_t = (@as(u32, 1) << 5);
pub const k_ra8_drw_status_busirq: ra8_drw_status_mask_t = (@as(u32, 1) << 6);
pub const k_ra8_drw_status_buserrmfb: ra8_drw_status_mask_t = (@as(u32, 1) << 8);
pub const k_ra8_drw_status_buserrmtxmrl: ra8_drw_status_mask_t = (@as(u32, 1) << 9);
pub const k_ra8_drw_status_buserrmdl: ra8_drw_status_mask_t = (@as(u32, 1) << 10);
pub const k_ra8_drw_status_busy_mask: ra8_drw_status_mask_t = (k_ra8_drw_status_busyenum | k_ra8_drw_status_busywrite | k_ra8_drw_status_dlistactive);
pub const k_ra8_drw_status_irq_mask: ra8_drw_status_mask_t = (k_ra8_drw_status_enumirq | k_ra8_drw_status_dlistirq | k_ra8_drw_status_busirq);
pub const k_ra8_drw_status_buserr_mask: ra8_drw_status_mask_t = (k_ra8_drw_status_buserrmfb | k_ra8_drw_status_buserrmtxmrl | k_ra8_drw_status_buserrmdl);

pub const ra8_drw_irqctl_mask_t = u32;
pub const k_ra8_drw_irqctl_enumirqen: ra8_drw_irqctl_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_drw_irqctl_dlistirqen: ra8_drw_irqctl_mask_t = (@as(u32, 1) << 1);
pub const k_ra8_drw_irqctl_enumirqclr: ra8_drw_irqctl_mask_t = (@as(u32, 1) << 2);
pub const k_ra8_drw_irqctl_dlistirqclr: ra8_drw_irqctl_mask_t = (@as(u32, 1) << 3);
pub const k_ra8_drw_irqctl_busirqen: ra8_drw_irqctl_mask_t = (@as(u32, 1) << 4);
pub const k_ra8_drw_irqctl_busirqclr: ra8_drw_irqctl_mask_t = (@as(u32, 1) << 5);
pub const k_ra8_drw_irqctl_all_clr: ra8_drw_irqctl_mask_t = (k_ra8_drw_irqctl_enumirqclr | k_ra8_drw_irqctl_dlistirqclr | k_ra8_drw_irqctl_busirqclr);
pub const k_ra8_drw_irqctl_all_en: ra8_drw_irqctl_mask_t = (k_ra8_drw_irqctl_enumirqen | k_ra8_drw_irqctl_dlistirqen | k_ra8_drw_irqctl_busirqen);

pub const ra8_drw_cachectl_mask_t = u32;
pub const k_ra8_drw_cachectl_cenablefx: ra8_drw_cachectl_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_drw_cachectl_cflushfx: ra8_drw_cachectl_mask_t = (@as(u32, 1) << 1);
pub const k_ra8_drw_cachectl_cenabletx: ra8_drw_cachectl_mask_t = (@as(u32, 1) << 2);
pub const k_ra8_drw_cachectl_cflushtx: ra8_drw_cachectl_mask_t = (@as(u32, 1) << 3);
pub const k_ra8_drw_cachectl_all_en: ra8_drw_cachectl_mask_t = (k_ra8_drw_cachectl_cenablefx | k_ra8_drw_cachectl_cenabletx);
pub const k_ra8_drw_cachectl_all_flush: ra8_drw_cachectl_mask_t = (k_ra8_drw_cachectl_cflushfx | k_ra8_drw_cachectl_cflushtx);

pub const ra8_drw_control2_mask_t = u32;
pub const k_ra8_drw_control2_patternenable: ra8_drw_control2_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_drw_control2_textureenable: ra8_drw_control2_mask_t = (@as(u32, 1) << 1);
pub const k_ra8_drw_control2_patternsourcel5: ra8_drw_control2_mask_t = (@as(u32, 1) << 2);
pub const k_ra8_drw_control2_useacb: ra8_drw_control2_mask_t = (@as(u32, 1) << 3);
pub const k_ra8_drw_control2_readformath_pos: ra8_drw_control2_mask_t = 4;
pub const k_ra8_drw_control2_readformath_mask: ra8_drw_control2_mask_t = (@as(u32, 3) << 4);
pub const k_ra8_drw_control2_bsfa: ra8_drw_control2_mask_t = (@as(u32, 1) << 6);
pub const k_ra8_drw_control2_bdfa: ra8_drw_control2_mask_t = (@as(u32, 1) << 7);
pub const k_ra8_drw_control2_writeformat2_bit: ra8_drw_control2_mask_t = (@as(u32, 1) << 8);
pub const k_ra8_drw_control2_bsf: ra8_drw_control2_mask_t = (@as(u32, 1) << 9);
pub const k_ra8_drw_control2_bdf: ra8_drw_control2_mask_t = (@as(u32, 1) << 10);
pub const k_ra8_drw_control2_bsi: ra8_drw_control2_mask_t = (@as(u32, 1) << 11);
pub const k_ra8_drw_control2_bdi: ra8_drw_control2_mask_t = (@as(u32, 1) << 12);
pub const k_ra8_drw_control2_bc2: ra8_drw_control2_mask_t = (@as(u32, 1) << 13);
pub const k_ra8_drw_control2_textureclampx: ra8_drw_control2_mask_t = (@as(u32, 1) << 14);
pub const k_ra8_drw_control2_textureclampy: ra8_drw_control2_mask_t = (@as(u32, 1) << 15);
pub const k_ra8_drw_control2_texturefilterx: ra8_drw_control2_mask_t = (@as(u32, 1) << 16);
pub const k_ra8_drw_control2_texturefiltery: ra8_drw_control2_mask_t = (@as(u32, 1) << 17);
pub const k_ra8_drw_control2_readformatl_pos: ra8_drw_control2_mask_t = 18;
pub const k_ra8_drw_control2_readformatl_mask: ra8_drw_control2_mask_t = (@as(u32, 3) << 18);
pub const k_ra8_drw_control2_writeformat_pos: ra8_drw_control2_mask_t = 20;
pub const k_ra8_drw_control2_writeformat_mask: ra8_drw_control2_mask_t = (@as(u32, 3) << 20);
pub const k_ra8_drw_control2_writealpha_pos: ra8_drw_control2_mask_t = 22;
pub const k_ra8_drw_control2_writealpha_mask: ra8_drw_control2_mask_t = (@as(u32, 3) << 22);
pub const k_ra8_drw_control2_rleenable: ra8_drw_control2_mask_t = (@as(u32, 1) << 24);
pub const k_ra8_drw_control2_clutenable: ra8_drw_control2_mask_t = (@as(u32, 1) << 25);
pub const k_ra8_drw_control2_colkeyenable: ra8_drw_control2_mask_t = (@as(u32, 1) << 26);
pub const k_ra8_drw_control2_clutformat_565: ra8_drw_control2_mask_t = (@as(u32, 1) << 27);
pub const k_ra8_drw_control2_bsia: ra8_drw_control2_mask_t = (@as(u32, 1) << 28);
pub const k_ra8_drw_control2_bdia: ra8_drw_control2_mask_t = (@as(u32, 1) << 29);
pub const k_ra8_drw_control2_rlepixel_pos: ra8_drw_control2_mask_t = 30;
pub const k_ra8_drw_control2_rlepixel_mask: ra8_drw_control2_mask_t = (@as(u32, 3) << 30);

pub const ra8_drw_control_mask_t = u32;
pub const k_ra8_drw_control_lim1en: ra8_drw_control_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_drw_control_lim2en: ra8_drw_control_mask_t = (@as(u32, 1) << 1);
pub const k_ra8_drw_control_lim3en: ra8_drw_control_mask_t = (@as(u32, 1) << 2);
pub const k_ra8_drw_control_lim4en: ra8_drw_control_mask_t = (@as(u32, 1) << 3);
pub const k_ra8_drw_control_lim5en: ra8_drw_control_mask_t = (@as(u32, 1) << 4);
pub const k_ra8_drw_control_lim6en: ra8_drw_control_mask_t = (@as(u32, 1) << 5);
pub const k_ra8_drw_control_quad1en: ra8_drw_control_mask_t = (@as(u32, 1) << 6);
pub const k_ra8_drw_control_quad2en: ra8_drw_control_mask_t = (@as(u32, 1) << 7);
pub const k_ra8_drw_control_quad3en: ra8_drw_control_mask_t = (@as(u32, 1) << 8);
pub const k_ra8_drw_control_lim1threshold: ra8_drw_control_mask_t = (@as(u32, 1) << 9);
pub const k_ra8_drw_control_lim2threshold: ra8_drw_control_mask_t = (@as(u32, 1) << 10);
pub const k_ra8_drw_control_lim3threshold: ra8_drw_control_mask_t = (@as(u32, 1) << 11);
pub const k_ra8_drw_control_lim4threshold: ra8_drw_control_mask_t = (@as(u32, 1) << 12);
pub const k_ra8_drw_control_lim5threshold: ra8_drw_control_mask_t = (@as(u32, 1) << 13);
pub const k_ra8_drw_control_lim6threshold: ra8_drw_control_mask_t = (@as(u32, 1) << 14);
pub const k_ra8_drw_control_band1en: ra8_drw_control_mask_t = (@as(u32, 1) << 15);
pub const k_ra8_drw_control_band2en: ra8_drw_control_mask_t = (@as(u32, 1) << 16);
pub const k_ra8_drw_control_union12: ra8_drw_control_mask_t = (@as(u32, 1) << 17);
pub const k_ra8_drw_control_union34: ra8_drw_control_mask_t = (@as(u32, 1) << 18);
pub const k_ra8_drw_control_union56: ra8_drw_control_mask_t = (@as(u32, 1) << 19);
pub const k_ra8_drw_control_unionab: ra8_drw_control_mask_t = (@as(u32, 1) << 20);
pub const k_ra8_drw_control_unioncd: ra8_drw_control_mask_t = (@as(u32, 1) << 21);
pub const k_ra8_drw_control_spanabort: ra8_drw_control_mask_t = (@as(u32, 1) << 22);
pub const k_ra8_drw_control_spanstore: ra8_drw_control_mask_t = (@as(u32, 1) << 23);
pub const k_ra8_drw_control_quad_box: ra8_drw_control_mask_t = (k_ra8_drw_control_lim1en | k_ra8_drw_control_lim2en | k_ra8_drw_control_lim3en | k_ra8_drw_control_lim4en);
pub const k_ra8_drw_control_triangle: ra8_drw_control_mask_t = (k_ra8_drw_control_lim1en | k_ra8_drw_control_lim2en | k_ra8_drw_control_lim3en);
pub const k_ra8_drw_control_line_quad: ra8_drw_control_mask_t = (k_ra8_drw_control_lim1en | k_ra8_drw_control_lim2en | k_ra8_drw_control_lim3en | k_ra8_drw_control_lim4en | k_ra8_drw_control_union12);

pub const ra8_drw_hwrev_mask_t = u32;
pub const k_ra8_drw_hwrev_rev_mask: ra8_drw_hwrev_mask_t = 0x00000FFF;
pub const k_ra8_drw_hwrev_dlr: ra8_drw_hwrev_mask_t = (@as(u32, 1) << 17);
pub const k_ra8_drw_hwrev_fbcache: ra8_drw_hwrev_mask_t = (@as(u32, 1) << 18);
pub const k_ra8_drw_hwrev_txcache: ra8_drw_hwrev_mask_t = (@as(u32, 1) << 19);
pub const k_ra8_drw_hwrev_perfcount: ra8_drw_hwrev_mask_t = (@as(u32, 1) << 20);
pub const k_ra8_drw_hwrev_texclut: ra8_drw_hwrev_mask_t = (@as(u32, 1) << 21);
pub const k_ra8_drw_hwrev_rleunit: ra8_drw_hwrev_mask_t = (@as(u32, 1) << 23);
pub const k_ra8_drw_hwrev_texclut256: ra8_drw_hwrev_mask_t = (@as(u32, 1) << 24);
pub const k_ra8_drw_hwrev_colorkey: ra8_drw_hwrev_mask_t = (@as(u32, 1) << 25);
pub const k_ra8_drw_hwrev_acblend: ra8_drw_hwrev_mask_t = (@as(u32, 1) << 27);
pub const k_ra8_drw_hwrev_reset_value: ra8_drw_hwrev_mask_t = 0x1FBE0017;

pub const ra8_drw_writeformat_t = u8;
pub const k_ra8_drw_writefmt_a8: ra8_drw_writeformat_t = 0;
pub const k_ra8_drw_writefmt_rgb565: ra8_drw_writeformat_t = 1;
pub const k_ra8_drw_writefmt_argb8888: ra8_drw_writeformat_t = 2;
pub const k_ra8_drw_writefmt_argb4444: ra8_drw_writeformat_t = 3;

pub const ra8_drw_readformat_t = u8;
pub const k_ra8_drw_readfmt_a8: ra8_drw_readformat_t = 0x0;
pub const k_ra8_drw_readfmt_rgb565: ra8_drw_readformat_t = 0x1;
pub const k_ra8_drw_readfmt_argb8888: ra8_drw_readformat_t = 0x2;
pub const k_ra8_drw_readfmt_argb4444: ra8_drw_readformat_t = 0x3;
pub const k_ra8_drw_readfmt_argb1555: ra8_drw_readformat_t = 0x4;
pub const k_ra8_drw_readfmt_aclut44: ra8_drw_readformat_t = 0x5;
pub const k_ra8_drw_readfmt_clut8: ra8_drw_readformat_t = 0x9;
pub const k_ra8_drw_readfmt_clut4: ra8_drw_readformat_t = 0xA;
pub const k_ra8_drw_readfmt_clut2: ra8_drw_readformat_t = 0xB;
pub const k_ra8_drw_readfmt_clut1: ra8_drw_readformat_t = 0xC;

pub const ra8_drw_writealpha_t = u8;
pub const k_ra8_drw_writealpha_color2: ra8_drw_writealpha_t = 0;
pub const k_ra8_drw_writealpha_pixel_cov: ra8_drw_writealpha_t = 1;
pub const k_ra8_drw_writealpha_zero: ra8_drw_writealpha_t = 2;
pub const k_ra8_drw_writealpha_fb: ra8_drw_writealpha_t = 3;

pub const ra8_drw_rlepixel_t = u8;
pub const k_ra8_drw_rle_1byte: ra8_drw_rlepixel_t = 0;
pub const k_ra8_drw_rle_2byte: ra8_drw_rlepixel_t = 1;
pub const k_ra8_drw_rle_3byte: ra8_drw_rlepixel_t = 2;
pub const k_ra8_drw_rle_4byte: ra8_drw_rlepixel_t = 3;

pub const ra8_drw_perftrigger_t = u16;
pub const k_ra8_drw_perfev_disabled: ra8_drw_perftrigger_t = 0x0000;
pub const k_ra8_drw_perfev_active_cycles: ra8_drw_perftrigger_t = 0x0001;
pub const k_ra8_drw_perfev_fb_read: ra8_drw_perftrigger_t = 0x0002;
pub const k_ra8_drw_perfev_fb_write: ra8_drw_perftrigger_t = 0x0003;
pub const k_ra8_drw_perfev_tex_read: ra8_drw_perftrigger_t = 0x0004;
pub const k_ra8_drw_perfev_invisible: ra8_drw_perftrigger_t = 0x0005;
pub const k_ra8_drw_perfev_invisible_idle: ra8_drw_perftrigger_t = 0x0006;
pub const k_ra8_drw_perfev_dlist_active: ra8_drw_perftrigger_t = 0x0007;
pub const k_ra8_drw_perfev_fb_read_hit: ra8_drw_perftrigger_t = 0x0008;
pub const k_ra8_drw_perfev_fb_read_miss: ra8_drw_perftrigger_t = 0x0009;
pub const k_ra8_drw_perfev_fb_write_hit: ra8_drw_perftrigger_t = 0x000A;
pub const k_ra8_drw_perfev_fb_write_miss: ra8_drw_perftrigger_t = 0x000B;
pub const k_ra8_drw_perfev_tex_read_hit: ra8_drw_perftrigger_t = 0x000C;
pub const k_ra8_drw_perfev_tex_read_miss: ra8_drw_perftrigger_t = 0x000D;
pub const k_ra8_drw_perfev_every_cycle: ra8_drw_perftrigger_t = 0x001F;

pub const ra8_drw_perfcounter_id_t = u8;
pub const k_ra8_drw_perfctr_1: ra8_drw_perfcounter_id_t = 0;
pub const k_ra8_drw_perfctr_2: ra8_drw_perfcounter_id_t = 1;

pub const ra8_drw_dlr_index_t = u8;
pub const k_ra8_drw_dlr_idx_control: ra8_drw_dlr_index_t = 0;
pub const k_ra8_drw_dlr_idx_control2: ra8_drw_dlr_index_t = 1;
pub const k_ra8_drw_dlr_idx_color1: ra8_drw_dlr_index_t = 25;
pub const k_ra8_drw_dlr_idx_color2: ra8_drw_dlr_index_t = 26;
pub const k_ra8_drw_dlr_idx_size: ra8_drw_dlr_index_t = 30;
pub const k_ra8_drw_dlr_idx_pitch: ra8_drw_dlr_index_t = 31;
pub const k_ra8_drw_dlr_idx_origin: ra8_drw_dlr_index_t = 32;
pub const k_ra8_drw_dlr_idx_cachectl: ra8_drw_dlr_index_t = 49;

pub const ra8_drw_dlr_word_t = u32;
pub const k_ra8_drw_dlr_tag_one_index: ra8_drw_dlr_word_t = 0x80808000;
pub const k_ra8_drw_dlr_eol_byte: ra8_drw_dlr_word_t = 0x000000FF;
pub const k_ra8_drw_dlr_eol_arg_pos: ra8_drw_dlr_word_t = 8;
pub const k_ra8_drw_dlr_arg_wait: ra8_drw_dlr_word_t = 2;
pub const k_ra8_drw_dlr_arg_terminate: ra8_drw_dlr_word_t = 3;

pub const ra8_drw_geom_layout_t = u8;
pub const k_ra8_drw_size_height_pos: ra8_drw_geom_layout_t = 16;
pub const k_ra8_drw_pitch_ssd_pos: ra8_drw_geom_layout_t = 16;
pub const k_ra8_drw_perftrigger2_pos: ra8_drw_geom_layout_t = 16;
pub const k_ra8_drw_color_b_pos: ra8_drw_geom_layout_t = 0;
pub const k_ra8_drw_color_g_pos: ra8_drw_geom_layout_t = 8;
pub const k_ra8_drw_color_r_pos: ra8_drw_geom_layout_t = 16;
pub const k_ra8_drw_color_a_pos: ra8_drw_geom_layout_t = 24;
pub const k_ra8_drw_lvyxaddf_lvyaddf_pos: ra8_drw_geom_layout_t = 16;

pub const ra8_drw_dim_limits_t = u16;
pub const k_ra8_drw_max_width_px: ra8_drw_dim_limits_t = 1024;
pub const k_ra8_drw_max_height_px: ra8_drw_dim_limits_t = 1024;
pub const k_ra8_drw_max_texpitch_tx: ra8_drw_dim_limits_t = 2048;
pub const k_ra8_drw_max_texumask: ra8_drw_dim_limits_t = 2048;
pub const k_ra8_drw_max_texvmask: ra8_drw_dim_limits_t = 1024;
pub const k_ra8_drw_clut_entries_max: ra8_drw_dim_limits_t = 256;
pub const k_ra8_drw_min_dim_px: ra8_drw_dim_limits_t = 1;

pub const ra8_drw_pixel_stride_t = u8;
pub const k_ra8_drw_bytes_px_8bpp: ra8_drw_pixel_stride_t = 1;
pub const k_ra8_drw_bytes_px_16bpp: ra8_drw_pixel_stride_t = 2;
pub const k_ra8_drw_bytes_px_32bpp: ra8_drw_pixel_stride_t = 4;

pub const ra8_drw_dbwer_mask_t = u32;
pub const k_ra8_drw_dbwer_bwe: ra8_drw_dbwer_mask_t = (@as(u32, 1) << 2);

pub const ra8_drw_subpixel_t = u8;
pub const k_ra8_drw_subpixel_shift: ra8_drw_subpixel_t = 4;
pub const k_ra8_drw_subpixel_unit: ra8_drw_subpixel_t = 16;

pub const ra8_drw_texmask_field_t = u32;
pub const k_ra8_drw_texmask_umask_pos: ra8_drw_texmask_field_t = 0;
pub const k_ra8_drw_texmask_umask_mask: ra8_drw_texmask_field_t = 0x000007FF;
pub const k_ra8_drw_texmask_umask_max: ra8_drw_texmask_field_t = 2047;
pub const k_ra8_drw_texmask_vmask_pos: ra8_drw_texmask_field_t = 11;
pub const k_ra8_drw_texmask_vmask_mask: ra8_drw_texmask_field_t = 0x001FFFFF;
pub const k_ra8_drw_texmask_vmask_max: ra8_drw_texmask_field_t = 0x001FFFFF;

pub const ra8_drw_colorize_copy_t = u32;
pub const k_ra8_drw_colorize_copy_color1: ra8_drw_colorize_copy_t = 0x00000000;
pub const k_ra8_drw_colorize_copy_color2: ra8_drw_colorize_copy_t = 0xFFFFFFFF;

pub inline fn ra8_drw_reg32(off: ra8_drw_off_t) *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_drw_base_addr + @as(u16, off))));
}
