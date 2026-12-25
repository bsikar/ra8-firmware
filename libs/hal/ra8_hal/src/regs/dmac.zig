//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `dmac` peripheral register definitions and MMIO accessors.

pub const ra8_dmac_addr_t = usize;
pub const k_ra8_dmac0_base_addr: ra8_dmac_addr_t = 0x4000A000;
pub const k_ra8_dma_base_addr: ra8_dmac_addr_t = 0x4000A800;

pub const ra8_dmac_limits_t = u8;
pub const k_ra8_dmac_channel_count: ra8_dmac_limits_t = 8;
pub const k_ra8_dmac_channel_stride: ra8_dmac_limits_t = 0x40;
pub const k_ra8_dmac_tail_padding: ra8_dmac_limits_t = 0x0C;

pub const r_dmac_channel_regs_t = extern struct {
    DMSAR: u32,
    DMDAR: u32,
    DMCRA: u32,
    DMCRB: u32,
    DMTMD: u16,
    _r0: u8,
    DMINT: u8,
    DMAMD: u16,
    _r1: u16,
    DMOFR: u32,
    DMCNT: u8,
    DMREQ: u8,
    DMSTS: u8,
    _r2: u8,
    DMSRR: u32,
    DMDRR: u32,
    DMSBS: u32,
    DMDBS: u32,
    DMBWR: u8,
    _r3: u8,
    _r4: u16,
    _r5: [k_ra8_dmac_tail_padding]u8,
};

pub const ra8_dma_shared_limits_t = u8;
pub const k_ra8_dma_delsr_count: ra8_dma_shared_limits_t = 8;
pub const k_ra8_dma_pad0_words: ra8_dma_shared_limits_t = 3;
pub const k_ra8_dma_pad1_words: ra8_dma_shared_limits_t = 11;
pub const k_ra8_dma_pad2_words: ra8_dma_shared_limits_t = 15;

pub const r_dma_shared_regs_t = extern struct {
    DMAST: u8,
    _r0: u8,
    _r1: u16,
    _r2: [k_ra8_dma_pad0_words]u32,
    DMCTL: u8,
    _r3: u8,
    _r4: u16,
    _r5: [k_ra8_dma_pad1_words]u32,
    DMECHR: u32,
    _r6: [k_ra8_dma_pad2_words]u32,
    DELSR: [k_ra8_dma_delsr_count]u32,
};

pub const ra8_dmtmd_pos_t = u16;
pub const k_ra8_dmtmd_dctg_pos: ra8_dmtmd_pos_t = 0;
pub const k_ra8_dmtmd_sz_pos: ra8_dmtmd_pos_t = 8;
pub const k_ra8_dmtmd_tkp_pos: ra8_dmtmd_pos_t = 10;
pub const k_ra8_dmtmd_dts_pos: ra8_dmtmd_pos_t = 12;
pub const k_ra8_dmtmd_md_pos: ra8_dmtmd_pos_t = 14;

pub const ra8_dmtmd_mask_t = u16;
pub const k_ra8_dmtmd_dctg_mask: ra8_dmtmd_mask_t = (@as(u16, 0x3) << @intCast(k_ra8_dmtmd_dctg_pos));
pub const k_ra8_dmtmd_sz_mask: ra8_dmtmd_mask_t = (@as(u16, 0x3) << @intCast(k_ra8_dmtmd_sz_pos));
pub const k_ra8_dmtmd_tkp_mask: ra8_dmtmd_mask_t = (@as(u16, 0x1) << @intCast(k_ra8_dmtmd_tkp_pos));
pub const k_ra8_dmtmd_dts_mask: ra8_dmtmd_mask_t = (@as(u16, 0x3) << @intCast(k_ra8_dmtmd_dts_pos));
pub const k_ra8_dmtmd_md_mask: ra8_dmtmd_mask_t = (@as(u16, 0x3) << @intCast(k_ra8_dmtmd_md_pos));

pub const ra8_dmtmd_dctg_t = u16;
pub const k_ra8_dmtmd_dctg_software: ra8_dmtmd_dctg_t = 0x0;
pub const k_ra8_dmtmd_dctg_hardware: ra8_dmtmd_dctg_t = 0x1;

pub const ra8_dmtmd_sz_t = u16;
pub const k_ra8_dmtmd_sz_byte: ra8_dmtmd_sz_t = 0x0;
pub const k_ra8_dmtmd_sz_half: ra8_dmtmd_sz_t = 0x1;
pub const k_ra8_dmtmd_sz_word: ra8_dmtmd_sz_t = 0x2;
pub const k_ra8_dmtmd_sz_long: ra8_dmtmd_sz_t = 0x3;

pub const ra8_dmtmd_dts_t = u16;
pub const k_ra8_dmtmd_dts_dest_repeat: ra8_dmtmd_dts_t = 0x0;
pub const k_ra8_dmtmd_dts_src_repeat: ra8_dmtmd_dts_t = 0x1;
pub const k_ra8_dmtmd_dts_none: ra8_dmtmd_dts_t = 0x2;

pub const ra8_dmtmd_md_t = u16;
pub const k_ra8_dmtmd_md_normal: ra8_dmtmd_md_t = 0x0;
pub const k_ra8_dmtmd_md_repeat: ra8_dmtmd_md_t = 0x1;
pub const k_ra8_dmtmd_md_block: ra8_dmtmd_md_t = 0x2;
pub const k_ra8_dmtmd_md_repeat_block: ra8_dmtmd_md_t = 0x3;

pub const ra8_dmint_pos_t = u8;
pub const k_ra8_dmint_darie_pos: ra8_dmint_pos_t = 0;
pub const k_ra8_dmint_sarie_pos: ra8_dmint_pos_t = 1;
pub const k_ra8_dmint_rptie_pos: ra8_dmint_pos_t = 2;
pub const k_ra8_dmint_esie_pos: ra8_dmint_pos_t = 3;
pub const k_ra8_dmint_dtie_pos: ra8_dmint_pos_t = 4;

pub const ra8_dmint_mask_t = u8;
pub const k_ra8_dmint_darie_mask: ra8_dmint_mask_t = (@as(u8, 0x1) << @intCast(k_ra8_dmint_darie_pos));
pub const k_ra8_dmint_sarie_mask: ra8_dmint_mask_t = (@as(u8, 0x1) << @intCast(k_ra8_dmint_sarie_pos));
pub const k_ra8_dmint_rptie_mask: ra8_dmint_mask_t = (@as(u8, 0x1) << @intCast(k_ra8_dmint_rptie_pos));
pub const k_ra8_dmint_esie_mask: ra8_dmint_mask_t = (@as(u8, 0x1) << @intCast(k_ra8_dmint_esie_pos));
pub const k_ra8_dmint_dtie_mask: ra8_dmint_mask_t = (@as(u8, 0x1) << @intCast(k_ra8_dmint_dtie_pos));

pub const ra8_dmamd_pos_t = u16;
pub const k_ra8_dmamd_dara_pos: ra8_dmamd_pos_t = 0;
pub const k_ra8_dmamd_dadr_pos: ra8_dmamd_pos_t = 5;
pub const k_ra8_dmamd_dm_pos: ra8_dmamd_pos_t = 6;
pub const k_ra8_dmamd_sara_pos: ra8_dmamd_pos_t = 8;
pub const k_ra8_dmamd_sadr_pos: ra8_dmamd_pos_t = 13;
pub const k_ra8_dmamd_sm_pos: ra8_dmamd_pos_t = 14;

pub const ra8_dmamd_mask_t = u16;
pub const k_ra8_dmamd_dara_mask: ra8_dmamd_mask_t = (@as(u16, 0x1F) << @intCast(k_ra8_dmamd_dara_pos));
pub const k_ra8_dmamd_dadr_mask: ra8_dmamd_mask_t = (@as(u16, 0x1) << @intCast(k_ra8_dmamd_dadr_pos));
pub const k_ra8_dmamd_dm_mask: ra8_dmamd_mask_t = (@as(u16, 0x3) << @intCast(k_ra8_dmamd_dm_pos));
pub const k_ra8_dmamd_sara_mask: ra8_dmamd_mask_t = (@as(u16, 0x1F) << @intCast(k_ra8_dmamd_sara_pos));
pub const k_ra8_dmamd_sadr_mask: ra8_dmamd_mask_t = (@as(u16, 0x1) << @intCast(k_ra8_dmamd_sadr_pos));
pub const k_ra8_dmamd_sm_mask: ra8_dmamd_mask_t = (@as(u16, 0x3) << @intCast(k_ra8_dmamd_sm_pos));

pub const ra8_dmamd_addr_mode_t = u16;
pub const k_ra8_dmamd_addr_fixed: ra8_dmamd_addr_mode_t = 0x0;
pub const k_ra8_dmamd_addr_offset: ra8_dmamd_addr_mode_t = 0x1;
pub const k_ra8_dmamd_addr_increment: ra8_dmamd_addr_mode_t = 0x2;
pub const k_ra8_dmamd_addr_decrement: ra8_dmamd_addr_mode_t = 0x3;

pub const ra8_dmcnt_bits_t = u8;
pub const k_ra8_dmcnt_dte_pos: ra8_dmcnt_bits_t = 0;
pub const k_ra8_dmcnt_dte_mask: ra8_dmcnt_bits_t = 0x1;

pub const ra8_dmreq_bits_t = u8;
pub const k_ra8_dmreq_swreq_pos: ra8_dmreq_bits_t = 0;
pub const k_ra8_dmreq_clrs_pos: ra8_dmreq_bits_t = 4;
pub const k_ra8_dmreq_swreq_mask: ra8_dmreq_bits_t = (@as(u8, 0x1) << @intCast(k_ra8_dmreq_swreq_pos));
pub const k_ra8_dmreq_clrs_mask: ra8_dmreq_bits_t = (@as(u8, 0x1) << @intCast(k_ra8_dmreq_clrs_pos));

pub const ra8_dmsts_bits_t = u8;
pub const k_ra8_dmsts_esif_pos: ra8_dmsts_bits_t = 0;
pub const k_ra8_dmsts_dtif_pos: ra8_dmsts_bits_t = 4;
pub const k_ra8_dmsts_act_pos: ra8_dmsts_bits_t = 7;
pub const k_ra8_dmsts_esif_mask: ra8_dmsts_bits_t = (@as(u8, 0x1) << @intCast(k_ra8_dmsts_esif_pos));
pub const k_ra8_dmsts_dtif_mask: ra8_dmsts_bits_t = (@as(u8, 0x1) << @intCast(k_ra8_dmsts_dtif_pos));
pub const k_ra8_dmsts_act_mask: ra8_dmsts_bits_t = (@as(u8, 0x1) << @intCast(k_ra8_dmsts_act_pos));

pub const ra8_dmast_bits_t = u8;
pub const k_ra8_dmast_dmst_pos: ra8_dmast_bits_t = 0;
pub const k_ra8_dmast_dmst_mask: ra8_dmast_bits_t = 0x1;

pub const ra8_dmcra_bits_t = u32;
pub const k_ra8_dmcra_low_pos: ra8_dmcra_bits_t = 0;
pub const k_ra8_dmcra_low_mask: ra8_dmcra_bits_t = @as(u32, 0x3FF) << @intCast(k_ra8_dmcra_low_pos);
pub const k_ra8_dmcra_high_pos: ra8_dmcra_bits_t = 16;
pub const k_ra8_dmcra_high_mask: ra8_dmcra_bits_t = @as(u32, 0x3FF) << @intCast(k_ra8_dmcra_high_pos);

pub const ra8_dmbs_bits_t = u32;
pub const k_ra8_dmbs_low_pos: ra8_dmbs_bits_t = 0;
pub const k_ra8_dmbs_low_mask: ra8_dmbs_bits_t = @as(u32, 0xFFFF) << @intCast(k_ra8_dmbs_low_pos);
pub const k_ra8_dmbs_high_pos: ra8_dmbs_bits_t = 16;
pub const k_ra8_dmbs_high_mask: ra8_dmbs_bits_t = @as(u32, 0xFFFF) << @intCast(k_ra8_dmbs_high_pos);

pub inline fn ra8_dmac(channel: u8) ?*volatile r_dmac_channel_regs_t {
    if (@as(u32, @intCast(channel)) >= @as(u32, @intCast(k_ra8_dmac_channel_count))) return null;
    return @ptrFromInt((@as(usize, k_ra8_dmac0_base_addr + (channel) * @as(usize, @intCast(k_ra8_dmac_channel_stride)))));
}

pub inline fn ra8_dma_shared() *volatile r_dma_shared_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_dma_base_addr)));
}
