//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `mstp` peripheral register definitions and MMIO accessors.

pub const ra8_mstp_addr_t = usize;
pub const k_ra8_mstp_base_addr: ra8_mstp_addr_t = 0x40203000;

pub const r_mstp_regs_t = extern struct {
    MSTPCRA: u32,
    MSTPCRB: u32,
    MSTPCRC: u32,
    MSTPCRD: u32,
    MSTPCRE: u32,
};

pub const ra8_mstp_block_size_t = u8;
pub const k_ra8_mstp_block_bytes: ra8_mstp_block_size_t = 20;

pub inline fn ra8_mstp() *volatile r_mstp_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_mstp_base_addr)));
}

pub const ra8_mstp_reg_t = u8;
pub const k_ra8_mstp_reg_a: ra8_mstp_reg_t = 0;
pub const k_ra8_mstp_reg_b: ra8_mstp_reg_t = 1;
pub const k_ra8_mstp_reg_c: ra8_mstp_reg_t = 2;
pub const k_ra8_mstp_reg_d: ra8_mstp_reg_t = 3;
pub const k_ra8_mstp_reg_e: ra8_mstp_reg_t = 4;

pub const ra8_mstp_t = u16;
pub const k_ra8_mstp_sram0: ra8_mstp_t = (@as(u16, @intCast(k_ra8_mstp_reg_a)) << 8);
pub const k_ra8_mstp_sram1: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_a)) << 8) | 1);
pub const k_ra8_mstp_sram2: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_a)) << 8) | 2);
pub const k_ra8_mstp_sram3: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_a)) << 8) | 3);
pub const k_ra8_mstp_dmac0_dtc0: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_a)) << 8) | 22);
pub const k_ra8_mstp_dmac1_dtc1: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_a)) << 8) | 23);
pub const k_ra8_mstp_i3c: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 4);
pub const k_ra8_mstp_iic2: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 7);
pub const k_ra8_mstp_iic1: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 8);
pub const k_ra8_mstp_iic0: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 9);
pub const k_ra8_mstp_usbfs: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 11);
pub const k_ra8_mstp_usbhs: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 12);
pub const k_ra8_mstp_ospi0: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 16);
pub const k_ra8_mstp_ospi1: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 17);
pub const k_ra8_mstp_spi1: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 18);
pub const k_ra8_mstp_spi0: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 19);
pub const k_ra8_mstp_sci9: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 22);
pub const k_ra8_mstp_sci8: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 23);
pub const k_ra8_mstp_sci7: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 24);
pub const k_ra8_mstp_sci6: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 25);
pub const k_ra8_mstp_sci5: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 26);
pub const k_ra8_mstp_sci4: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 27);
pub const k_ra8_mstp_sci3: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 28);
pub const k_ra8_mstp_sci2: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 29);
pub const k_ra8_mstp_sci1: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 30);
pub const k_ra8_mstp_sci0: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_b)) << 8) | 31);
pub const k_ra8_mstp_cac: ra8_mstp_t = (@as(u16, @intCast(k_ra8_mstp_reg_c)) << 8);
pub const k_ra8_mstp_crc: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_c)) << 8) | 1);
pub const k_ra8_mstp_glcdc: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_c)) << 8) | 4);
pub const k_ra8_mstp_drw: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_c)) << 8) | 6);
pub const k_ra8_mstp_ssie1: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_c)) << 8) | 7);
pub const k_ra8_mstp_ssie0: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_c)) << 8) | 8);
pub const k_ra8_mstp_mipi_dsi: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_c)) << 8) | 10);
pub const k_ra8_mstp_sdhi1: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_c)) << 8) | 11);
pub const k_ra8_mstp_sdhi0: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_c)) << 8) | 12);
pub const k_ra8_mstp_doc: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_c)) << 8) | 13);
pub const k_ra8_mstp_elc: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_c)) << 8) | 14);
pub const k_ra8_mstp_ceu: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_c)) << 8) | 16);
pub const k_ra8_mstp_mipi_csi: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_c)) << 8) | 17);
pub const k_ra8_mstp_pdmif: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_c)) << 8) | 24);
pub const k_ra8_mstp_canfd1: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_c)) << 8) | 26);
pub const k_ra8_mstp_canfd0: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_c)) << 8) | 27);
pub const k_ra8_mstp_ethphyclk: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_c)) << 8) | 28);
pub const k_ra8_mstp_eswm: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_c)) << 8) | 30);
pub const k_ra8_mstp_rsip: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_c)) << 8) | 31);
pub const k_ra8_mstp_agt1: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_d)) << 8) | 4);
pub const k_ra8_mstp_agt0: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_d)) << 8) | 5);
pub const k_ra8_mstp_pdg: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_d)) << 8) | 6);
pub const k_ra8_mstp_poeg_d: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_d)) << 8) | 11);
pub const k_ra8_mstp_poeg_c: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_d)) << 8) | 12);
pub const k_ra8_mstp_poeg_b: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_d)) << 8) | 13);
pub const k_ra8_mstp_poeg_a: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_d)) << 8) | 14);
pub const k_ra8_mstp_dac12_1: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_d)) << 8) | 19);
pub const k_ra8_mstp_dac12_0: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_d)) << 8) | 20);
pub const k_ra8_mstp_adc16h: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_d)) << 8) | 21);
pub const k_ra8_mstp_tsn: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_d)) << 8) | 22);
pub const k_ra8_mstp_acmphs3: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_d)) << 8) | 25);
pub const k_ra8_mstp_acmphs2: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_d)) << 8) | 26);
pub const k_ra8_mstp_acmphs1: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_d)) << 8) | 27);
pub const k_ra8_mstp_acmphs0: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_d)) << 8) | 28);
pub const k_ra8_mstp_ulpt1: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_e)) << 8) | 8);
pub const k_ra8_mstp_ulpt0: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_e)) << 8) | 9);
pub const k_ra8_mstp_gpt13: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_e)) << 8) | 18);
pub const k_ra8_mstp_gpt12: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_e)) << 8) | 19);
pub const k_ra8_mstp_gpt11: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_e)) << 8) | 20);
pub const k_ra8_mstp_gpt10: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_e)) << 8) | 21);
pub const k_ra8_mstp_gpt4_9: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_e)) << 8) | 27);
pub const k_ra8_mstp_gpt3: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_e)) << 8) | 28);
pub const k_ra8_mstp_gpt2: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_e)) << 8) | 29);
pub const k_ra8_mstp_gpt1: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_e)) << 8) | 30);
pub const k_ra8_mstp_gpt0: ra8_mstp_t = ((@as(u16, @intCast(k_ra8_mstp_reg_e)) << 8) | 31);

// Non-Secure IDAU bit[28] alias bases (when targeting NS TrustZone world).
pub const k_ra8_mstp_ns_base_addr: usize = 0x50203000;
