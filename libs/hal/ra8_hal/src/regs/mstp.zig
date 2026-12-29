//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `mstp` peripheral register definitions and MMIO accessors.

const common = @import("common.zig");

pub const Ra8MstpAddr = usize;
pub const ra8_mstp_base_addr: Ra8MstpAddr = 0x40203000;

pub const RMstpRegs = extern struct {
    MSTPCRA: u32,
    MSTPCRB: u32,
    MSTPCRC: u32,
    MSTPCRD: u32,
    MSTPCRE: u32,
};

pub const Ra8MstpBlockSize = u8;
pub const ra8_mstp_block_bytes: Ra8MstpBlockSize = 20;

pub inline fn ra8_mstp() *volatile RMstpRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_mstp_base_addr)));
}

pub const Ra8MstpReg = u8;
pub const ra8_mstp_reg_a: Ra8MstpReg = 0;
pub const ra8_mstp_reg_b: Ra8MstpReg = 1;
pub const ra8_mstp_reg_c: Ra8MstpReg = 2;
pub const ra8_mstp_reg_d: Ra8MstpReg = 3;
pub const ra8_mstp_reg_e: Ra8MstpReg = 4;

pub const Ra8Mstp = u16;
pub const ra8_mstp_sram0: Ra8Mstp = (@as(u16, @intCast(ra8_mstp_reg_a)) << 8);
pub const ra8_mstp_sram1: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_a)) << 8) | 1);
pub const ra8_mstp_sram2: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_a)) << 8) | 2);
pub const ra8_mstp_sram3: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_a)) << 8) | 3);
pub const ra8_mstp_dmac0_dtc0: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_a)) << 8) | 22);
pub const ra8_mstp_dmac1_dtc1: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_a)) << 8) | 23);
pub const ra8_mstp_i3c: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 4);
pub const ra8_mstp_iic2: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 7);
pub const ra8_mstp_iic1: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 8);
pub const ra8_mstp_iic0: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 9);
pub const ra8_mstp_usbfs: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 11);
pub const ra8_mstp_usbhs: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 12);
pub const ra8_mstp_ospi0: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 16);
pub const ra8_mstp_ospi1: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 17);
pub const ra8_mstp_spi1: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 18);
pub const ra8_mstp_spi0: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 19);
pub const ra8_mstp_sci9: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 22);
pub const ra8_mstp_sci8: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 23);
pub const ra8_mstp_sci7: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 24);
pub const ra8_mstp_sci6: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 25);
pub const ra8_mstp_sci5: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 26);
pub const ra8_mstp_sci4: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 27);
pub const ra8_mstp_sci3: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 28);
pub const ra8_mstp_sci2: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 29);
pub const ra8_mstp_sci1: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 30);
pub const ra8_mstp_sci0: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_b)) << 8) | 31);
pub const ra8_mstp_cac: Ra8Mstp = (@as(u16, @intCast(ra8_mstp_reg_c)) << 8);
pub const ra8_mstp_crc: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_c)) << 8) | 1);
pub const ra8_mstp_glcdc: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_c)) << 8) | 4);
pub const ra8_mstp_drw: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_c)) << 8) | 6);
pub const ra8_mstp_ssie1: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_c)) << 8) | 7);
pub const ra8_mstp_ssie0: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_c)) << 8) | 8);
pub const ra8_mstp_mipi_dsi: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_c)) << 8) | 10);
pub const ra8_mstp_sdhi1: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_c)) << 8) | 11);
pub const ra8_mstp_sdhi0: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_c)) << 8) | 12);
pub const ra8_mstp_doc: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_c)) << 8) | 13);
pub const ra8_mstp_elc: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_c)) << 8) | 14);
pub const ra8_mstp_ceu: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_c)) << 8) | 16);
pub const ra8_mstp_mipi_csi: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_c)) << 8) | 17);
pub const ra8_mstp_pdmif: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_c)) << 8) | 24);
pub const ra8_mstp_canfd1: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_c)) << 8) | 26);
pub const ra8_mstp_canfd0: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_c)) << 8) | 27);
pub const ra8_mstp_ethphyclk: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_c)) << 8) | 28);
pub const ra8_mstp_eswm: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_c)) << 8) | 30);
pub const ra8_mstp_rsip: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_c)) << 8) | 31);
pub const ra8_mstp_agt1: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_d)) << 8) | 4);
pub const ra8_mstp_agt0: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_d)) << 8) | 5);
pub const ra8_mstp_pdg: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_d)) << 8) | 6);
pub const ra8_mstp_poeg_d: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_d)) << 8) | 11);
pub const ra8_mstp_poeg_c: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_d)) << 8) | 12);
pub const ra8_mstp_poeg_b: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_d)) << 8) | 13);
pub const ra8_mstp_poeg_a: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_d)) << 8) | 14);
pub const ra8_mstp_dac12_1: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_d)) << 8) | 19);
pub const ra8_mstp_dac12_0: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_d)) << 8) | 20);
pub const ra8_mstp_adc16h: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_d)) << 8) | 21);
pub const ra8_mstp_tsn: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_d)) << 8) | 22);
pub const ra8_mstp_acmphs3: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_d)) << 8) | 25);
pub const ra8_mstp_acmphs2: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_d)) << 8) | 26);
pub const ra8_mstp_acmphs1: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_d)) << 8) | 27);
pub const ra8_mstp_acmphs0: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_d)) << 8) | 28);
pub const ra8_mstp_ulpt1: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_e)) << 8) | 8);
pub const ra8_mstp_ulpt0: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_e)) << 8) | 9);
pub const ra8_mstp_gpt13: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_e)) << 8) | 18);
pub const ra8_mstp_gpt12: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_e)) << 8) | 19);
pub const ra8_mstp_gpt11: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_e)) << 8) | 20);
pub const ra8_mstp_gpt10: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_e)) << 8) | 21);
/// RA8D2/RA8P1-only shared module-stop bit MSTPE27 for GPT4..9 (HUM R01UH1065EJ Ch 11.2).
/// Do not use on RA8E1/RA4T1; prefer `ra8_mstp_gpt4_9_for` / `ra8_mstp_gpt4_9_opt`.
pub const ra8_mstp_gpt4_9: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_e)) << 8) | 27);
pub const ra8_mstp_gpt3: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_e)) << 8) | 28);
pub const ra8_mstp_gpt2: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_e)) << 8) | 29);
pub const ra8_mstp_gpt1: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_e)) << 8) | 30);
pub const ra8_mstp_gpt0: Ra8Mstp = ((@as(u16, @intCast(ra8_mstp_reg_e)) << 8) | 31);

// Non-Secure IDAU bit[28] alias bases (when targeting NS TrustZone world).
pub const ra8_mstp_ns_base_addr: usize = 0x50203000;

/// Comptime-guarded MSTPE27 accessor: fails compilation on RA8E1/RA4T1.
pub inline fn ra8_mstp_gpt4_9_for(comptime dev: common.Ra8Device) Ra8Mstp {
    common.assertRa8d2Map(dev, "MSTPE27 (ra8_mstp_gpt4_9)");
    return ra8_mstp_gpt4_9;
}

/// Runtime-guarded MSTPE27 accessor: returns `null` on RA8E1/RA4T1.
pub inline fn ra8_mstp_gpt4_9_opt(dev: common.Ra8Device) ?Ra8Mstp {
    return if (common.supportsRa8d2Map(dev)) ra8_mstp_gpt4_9 else null;
}
