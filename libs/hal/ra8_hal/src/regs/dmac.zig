//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Zig RA8 `dmac` peripheral register definitions and MMIO accessors.

pub const Ra8DmacAddr = usize;
pub const ra8_dmac0_base_addr: Ra8DmacAddr = 0x4000A000;
pub const ra8_dmac0_ns_base_addr: Ra8DmacAddr = 0x5000A000;
pub const ra8_dmac1_base_addr: Ra8DmacAddr = 0x4000A400; // CPU1 DMAC1 channels 8..15 (RA8FW-2471)
pub const ra8_dmac1_ns_base_addr: Ra8DmacAddr = 0x5000A400;
pub const ra8_dma_base_addr: Ra8DmacAddr = 0x4000A800;
pub const ra8_dma_ns_base_addr: Ra8DmacAddr = 0x5000A800;
pub const ra8_dma1_base_addr: Ra8DmacAddr = 0x4000A880; // CPU1 R_DMA1 shared control (RA8FW-2471)
pub const ra8_dma1_ns_base_addr: Ra8DmacAddr = 0x5000A880;
pub const ra8_dma1_delsr_base_addr: Ra8DmacAddr = 0x4000C2A0; // CPU1 DELSR8..15 in R_ICU
pub const ra8_dma1_delsr_ns_base_addr: Ra8DmacAddr = 0x5000C2A0;
/// DMAC Event Link Setting Registers (DELSR0..7) live in R_ICU at
/// 0x4000_6000 + 0x6280 = 0x4000_C280 (HUM R01UH1065EJ Ch 14.2), not R_DMA + 0x80.
pub const ra8_dma_delsr_base_addr: Ra8DmacAddr = 0x4000C280;
pub const ra8_dma_delsr_ns_base_addr: Ra8DmacAddr = 0x5000C280;

pub const Ra8DmacLimits = u8;
pub const ra8_dmac_channel_count: Ra8DmacLimits = 8;
pub const ra8_dmac1_channel_count: Ra8DmacLimits = 8;
pub const ra8_dmac_total_channel_count: Ra8DmacLimits = 16;
pub const ra8_dmac_channel_stride: Ra8DmacLimits = 0x40;
pub const ra8_dmac_tail_padding: Ra8DmacLimits = 0x0C;

pub const RDmacChannelRegs = extern struct {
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
    _r5: [ra8_dmac_tail_padding]u8,
};

pub const Ra8DmaSharedLimits = u8;
pub const ra8_dma_delsr_count: Ra8DmaSharedLimits = 8;
pub const ra8_dma_pad0_words: Ra8DmaSharedLimits = 3;
pub const ra8_dma_pad1_words: Ra8DmaSharedLimits = 11;

/// Shared R_DMA control block at 0x4000_A800 (HUM R01UH1065EJ Ch 17.2).
/// DELSR0..7 live in R_ICU at 0x4000_C280; access them via `ra8_dma_delsr()`.
pub const RDmaSharedRegs = extern struct {
    DMAST: u8,
    _r0: u8,
    _r1: u16,
    _r2: [ra8_dma_pad0_words]u32,
    DMCTL: u8,
    _r3: u8,
    _r4: u16,
    _r5: [ra8_dma_pad1_words]u32,
    DMECHR: u32,
};

pub const Ra8DmtmdPos = u16;
pub const ra8_dmtmd_dctg_pos: Ra8DmtmdPos = 0;
pub const ra8_dmtmd_sz_pos: Ra8DmtmdPos = 8;
pub const ra8_dmtmd_tkp_pos: Ra8DmtmdPos = 10;
pub const ra8_dmtmd_dts_pos: Ra8DmtmdPos = 12;
pub const ra8_dmtmd_md_pos: Ra8DmtmdPos = 14;

pub const Ra8DmtmdMask = u16;
pub const ra8_dmtmd_dctg_mask: Ra8DmtmdMask = (@as(u16, 0x3) << @intCast(ra8_dmtmd_dctg_pos));
pub const ra8_dmtmd_sz_mask: Ra8DmtmdMask = (@as(u16, 0x3) << @intCast(ra8_dmtmd_sz_pos));
pub const ra8_dmtmd_tkp_mask: Ra8DmtmdMask = (@as(u16, 0x1) << @intCast(ra8_dmtmd_tkp_pos));
pub const ra8_dmtmd_dts_mask: Ra8DmtmdMask = (@as(u16, 0x3) << @intCast(ra8_dmtmd_dts_pos));
pub const ra8_dmtmd_md_mask: Ra8DmtmdMask = (@as(u16, 0x3) << @intCast(ra8_dmtmd_md_pos));

pub const Ra8DmtmdDctg = u16;
pub const ra8_dmtmd_dctg_software: Ra8DmtmdDctg = 0x0;
pub const ra8_dmtmd_dctg_hardware: Ra8DmtmdDctg = 0x1;

pub const Ra8DmtmdSz = u16;
pub const ra8_dmtmd_sz_byte: Ra8DmtmdSz = 0x0;
pub const ra8_dmtmd_sz_half: Ra8DmtmdSz = 0x1;
pub const ra8_dmtmd_sz_word: Ra8DmtmdSz = 0x2;
pub const ra8_dmtmd_sz_long: Ra8DmtmdSz = 0x3;

pub const Ra8DmtmdDts = u16;
pub const ra8_dmtmd_dts_dest_repeat: Ra8DmtmdDts = 0x0;
pub const ra8_dmtmd_dts_src_repeat: Ra8DmtmdDts = 0x1;
pub const ra8_dmtmd_dts_none: Ra8DmtmdDts = 0x2;

pub const Ra8DmtmdMd = u16;
pub const ra8_dmtmd_md_normal: Ra8DmtmdMd = 0x0;
pub const ra8_dmtmd_md_repeat: Ra8DmtmdMd = 0x1;
pub const ra8_dmtmd_md_block: Ra8DmtmdMd = 0x2;
pub const ra8_dmtmd_md_repeat_block: Ra8DmtmdMd = 0x3;

pub const Ra8DmintPos = u8;
pub const ra8_dmint_darie_pos: Ra8DmintPos = 0;
pub const ra8_dmint_sarie_pos: Ra8DmintPos = 1;
pub const ra8_dmint_rptie_pos: Ra8DmintPos = 2;
pub const ra8_dmint_esie_pos: Ra8DmintPos = 3;
pub const ra8_dmint_dtie_pos: Ra8DmintPos = 4;

pub const Ra8DmintMask = u8;
pub const ra8_dmint_darie_mask: Ra8DmintMask = (@as(u8, 0x1) << @intCast(ra8_dmint_darie_pos));
pub const ra8_dmint_sarie_mask: Ra8DmintMask = (@as(u8, 0x1) << @intCast(ra8_dmint_sarie_pos));
pub const ra8_dmint_rptie_mask: Ra8DmintMask = (@as(u8, 0x1) << @intCast(ra8_dmint_rptie_pos));
pub const ra8_dmint_esie_mask: Ra8DmintMask = (@as(u8, 0x1) << @intCast(ra8_dmint_esie_pos));
pub const ra8_dmint_dtie_mask: Ra8DmintMask = (@as(u8, 0x1) << @intCast(ra8_dmint_dtie_pos));

pub const Ra8DmamdPos = u16;
pub const ra8_dmamd_dara_pos: Ra8DmamdPos = 0;
pub const ra8_dmamd_dadr_pos: Ra8DmamdPos = 5;
pub const ra8_dmamd_dm_pos: Ra8DmamdPos = 6;
pub const ra8_dmamd_sara_pos: Ra8DmamdPos = 8;
pub const ra8_dmamd_sadr_pos: Ra8DmamdPos = 13;
pub const ra8_dmamd_sm_pos: Ra8DmamdPos = 14;

pub const Ra8DmamdMask = u16;
pub const ra8_dmamd_dara_mask: Ra8DmamdMask = (@as(u16, 0x1F) << @intCast(ra8_dmamd_dara_pos));
pub const ra8_dmamd_dadr_mask: Ra8DmamdMask = (@as(u16, 0x1) << @intCast(ra8_dmamd_dadr_pos));
pub const ra8_dmamd_dm_mask: Ra8DmamdMask = (@as(u16, 0x3) << @intCast(ra8_dmamd_dm_pos));
pub const ra8_dmamd_sara_mask: Ra8DmamdMask = (@as(u16, 0x1F) << @intCast(ra8_dmamd_sara_pos));
pub const ra8_dmamd_sadr_mask: Ra8DmamdMask = (@as(u16, 0x1) << @intCast(ra8_dmamd_sadr_pos));
pub const ra8_dmamd_sm_mask: Ra8DmamdMask = (@as(u16, 0x3) << @intCast(ra8_dmamd_sm_pos));

pub const Ra8DmamdAddrMode = u16;
pub const ra8_dmamd_addr_fixed: Ra8DmamdAddrMode = 0x0;
pub const ra8_dmamd_addr_offset: Ra8DmamdAddrMode = 0x1;
pub const ra8_dmamd_addr_increment: Ra8DmamdAddrMode = 0x2;
pub const ra8_dmamd_addr_decrement: Ra8DmamdAddrMode = 0x3;

pub const Ra8DmcntBits = u8;
pub const ra8_dmcnt_dte_pos: Ra8DmcntBits = 0;
pub const ra8_dmcnt_dte_mask: Ra8DmcntBits = 0x1;

pub const Ra8DmreqBits = u8;
pub const ra8_dmreq_swreq_pos: Ra8DmreqBits = 0;
pub const ra8_dmreq_clrs_pos: Ra8DmreqBits = 4;
pub const ra8_dmreq_swreq_mask: Ra8DmreqBits = (@as(u8, 0x1) << @intCast(ra8_dmreq_swreq_pos));
pub const ra8_dmreq_clrs_mask: Ra8DmreqBits = (@as(u8, 0x1) << @intCast(ra8_dmreq_clrs_pos));

pub const Ra8DmstsBits = u8;
pub const ra8_dmsts_esif_pos: Ra8DmstsBits = 0;
pub const ra8_dmsts_dtif_pos: Ra8DmstsBits = 4;
pub const ra8_dmsts_act_pos: Ra8DmstsBits = 7;
pub const ra8_dmsts_esif_mask: Ra8DmstsBits = (@as(u8, 0x1) << @intCast(ra8_dmsts_esif_pos));
pub const ra8_dmsts_dtif_mask: Ra8DmstsBits = (@as(u8, 0x1) << @intCast(ra8_dmsts_dtif_pos));
pub const ra8_dmsts_act_mask: Ra8DmstsBits = (@as(u8, 0x1) << @intCast(ra8_dmsts_act_pos));

pub const Ra8DmastBits = u8;
pub const ra8_dmast_dmst_pos: Ra8DmastBits = 0;
pub const ra8_dmast_dmst_mask: Ra8DmastBits = 0x1;

pub const Ra8DmcraBits = u32;
pub const ra8_dmcra_low_pos: Ra8DmcraBits = 0;
pub const ra8_dmcra_low_mask: Ra8DmcraBits = @as(u32, 0x3FF) << @intCast(ra8_dmcra_low_pos);
pub const ra8_dmcra_high_pos: Ra8DmcraBits = 16;
pub const ra8_dmcra_high_mask: Ra8DmcraBits = @as(u32, 0x3FF) << @intCast(ra8_dmcra_high_pos);

pub const Ra8DmbsBits = u32;
pub const ra8_dmbs_low_pos: Ra8DmbsBits = 0;
pub const ra8_dmbs_low_mask: Ra8DmbsBits = @as(u32, 0xFFFF) << @intCast(ra8_dmbs_low_pos);
pub const ra8_dmbs_high_pos: Ra8DmbsBits = 16;
pub const ra8_dmbs_high_mask: Ra8DmbsBits = @as(u32, 0xFFFF) << @intCast(ra8_dmbs_high_pos);

pub inline fn ra8_dmac(channel: u8) ?*volatile RDmacChannelRegs {
    if (@as(u32, @intCast(channel)) >= @as(u32, @intCast(ra8_dmac_channel_count))) return null;
    return @ptrFromInt((@as(usize, ra8_dmac0_base_addr + (channel) * @as(usize, @intCast(ra8_dmac_channel_stride)))));
}

pub inline fn ra8_dma_shared() *volatile RDmaSharedRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_dma_base_addr)));
}

/// R_ICU DELSRn (0x4000_C280 + 4*n, HUM R01UH1065EJ Ch 14.2).
pub inline fn ra8_dma_delsr(channel: u8) ?*volatile u32 {
    if (channel >= ra8_dma_delsr_count) return null;
    return @ptrFromInt(ra8_dma_delsr_base_addr + (@as(usize, channel) * @sizeOf(u32)));
}

/// CPU1 DMAC1 channel registers (local channel 0..7 -> global 8..15, `RA8FW-2471`).
pub inline fn ra8_dmac1(channel: u8) ?*volatile RDmacChannelRegs {
    if (channel >= ra8_dmac1_channel_count) return null;
    return @ptrFromInt(ra8_dmac1_base_addr + (@as(usize, channel) * @as(usize, ra8_dmac_channel_stride)));
}

/// Unified CPU0+CPU1 DMAC channel lookup (0..7 = DMAC0, 8..15 = DMAC1, `RA8FW-2471`).
pub inline fn ra8_dmac_any(channel: u8) ?*volatile RDmacChannelRegs {
    if (channel < ra8_dmac_channel_count) return ra8_dmac(channel);
    if (channel < ra8_dmac_total_channel_count) return ra8_dmac1(channel - ra8_dmac_channel_count);
    return null;
}

/// CPU1 R_DMA1 shared control block (`RA8FW-2471`).
pub inline fn ra8_dma1_shared() *volatile RDmaSharedRegs {
    return @ptrFromInt(ra8_dma1_base_addr);
}

/// CPU1 R_ICU DELSR8..15 (`0x4000_C2A0 + 4*n`, `RA8FW-2471`).
pub inline fn ra8_dma1_delsr(channel: u8) ?*volatile u32 {
    if (channel >= ra8_dmac1_channel_count) return null;
    return @ptrFromInt(ra8_dma1_delsr_base_addr + (@as(usize, channel) * @sizeOf(u32)));
}
