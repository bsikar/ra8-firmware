//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical RA8 Central Peripheral Security Control Unit (`R_CPSCU` @ `0x4000_8000`)
//! and companion TrustZone Security Attribution Register (SAR) definitions
//! (`SYSC.*SAR`, `PMISC.PMSAR`, `ELC.ELCSAR*`, and ARMv8-M `NVIC_ITNS0..3`).
//!
//! Verified against RA8D2/RA8P1 HUM (`R7KA8D2KF_core0.h`). All `R_CPSCU`,
//! `R_SYSTEM.*SAR`, `R_PMISC.PMSAR`, and `R_ELC.ELCSAR*` writes are Secure-only
//! and gated by `R_SYSTEM.PRCR.PRC4` (`0x4001_E3FA`, unlock `0xA510`).

const std = @import("std");

pub const Ra8CpscuAddr = usize;
/// Secure-only CPSCU base address.
pub const ra8_cpscu_base_addr: Ra8CpscuAddr = 0x4000_8000;

// CPSCU register offsets from `0x4000_8000` (R_CPSCU_Type).
pub const off_csar: usize = 0x0000;
pub const off_sramsar: usize = 0x0010;
pub const off_stbramsar: usize = 0x0014;
pub const off_dtcsar: usize = 0x0030;
pub const off_dmacsar: usize = 0x0034;
pub const off_icusara: usize = 0x0040;
pub const off_icusarb: usize = 0x0044;
pub const off_icusarc: usize = 0x0048;
pub const off_icusard: usize = 0x004C;
pub const off_icusare: usize = 0x0050;
pub const off_icusarf: usize = 0x0054;
pub const off_icusarg: usize = 0x0070;
pub const off_icusarh: usize = 0x0074;
pub const off_icusari: usize = 0x0078;
pub const off_icusarj: usize = 0x007C;
pub const off_icusark: usize = 0x0080;
pub const off_icusarl: usize = 0x0084;
pub const off_bussara: usize = 0x0100;
pub const off_bussarb: usize = 0x0104;
pub const off_bussarc: usize = 0x0110;
pub const off_busparc: usize = 0x0114;
pub const off_nmisr: usize = 0x0120;
pub const off_mmpusara: usize = 0x0130;
pub const off_mmpusarb: usize = 0x0134;
pub const off_cpusar: usize = 0x0170;
pub const off_debugsar: usize = 0x0180;
pub const off_dmacchsar: usize = 0x01A0;
pub const off_cpudsar: usize = 0x01B0;
pub const off_dmacchpar: usize = 0x01F0;
pub const off_sramsabar0: usize = 0x0400;
pub const off_sramsabar1: usize = 0x0404;
pub const off_sramsabar2: usize = 0x0408;
pub const off_sramsabar3: usize = 0x040C;
pub const off_cachesar: usize = 0x0500;
pub const off_tcmsar: usize = 0x0504;
pub const off_tcmsabarc: usize = 0x0508;
pub const off_tcmsabars: usize = 0x050C;
pub const off_sramesar: usize = 0x0510;
pub const off_tevtrcr: usize = 0x0600;
pub const off_ipcsar: usize = 0x0610;
pub const off_ipcpar: usize = 0x0614;

// Absolute Secure addresses inside R_CPSCU.
pub const csar_addr: usize = ra8_cpscu_base_addr + off_csar;
pub const sramsar_addr: usize = ra8_cpscu_base_addr + off_sramsar;
pub const stbramsar_addr: usize = ra8_cpscu_base_addr + off_stbramsar;
pub const dtcsar_addr: usize = ra8_cpscu_base_addr + off_dtcsar;
pub const dmacsar_addr: usize = ra8_cpscu_base_addr + off_dmacsar;
pub const icusara_addr: usize = ra8_cpscu_base_addr + off_icusara;
pub const icusarb_addr: usize = ra8_cpscu_base_addr + off_icusarb;
pub const icusarc_addr: usize = ra8_cpscu_base_addr + off_icusarc;
pub const icusard_addr: usize = ra8_cpscu_base_addr + off_icusard;
pub const icusare_addr: usize = ra8_cpscu_base_addr + off_icusare;
pub const icusarf_addr: usize = ra8_cpscu_base_addr + off_icusarf;
pub const icusarg_addr: usize = ra8_cpscu_base_addr + off_icusarg;
pub const icusarh_addr: usize = ra8_cpscu_base_addr + off_icusarh;
pub const icusari_addr: usize = ra8_cpscu_base_addr + off_icusari;
pub const icusarj_addr: usize = ra8_cpscu_base_addr + off_icusarj;
pub const icusark_addr: usize = ra8_cpscu_base_addr + off_icusark;
pub const icusarl_addr: usize = ra8_cpscu_base_addr + off_icusarl;
pub const bussara_addr: usize = ra8_cpscu_base_addr + off_bussara;
pub const bussarb_addr: usize = ra8_cpscu_base_addr + off_bussarb;
pub const bussarc_addr: usize = ra8_cpscu_base_addr + off_bussarc;
pub const mmpusara_addr: usize = ra8_cpscu_base_addr + off_mmpusara;
pub const mmpusarb_addr: usize = ra8_cpscu_base_addr + off_mmpusarb;
pub const cpusar_addr: usize = ra8_cpscu_base_addr + off_cpusar;
pub const dmacchsar_addr: usize = ra8_cpscu_base_addr + off_dmacchsar;
pub const sramsabar0_addr: usize = ra8_cpscu_base_addr + off_sramsabar0;
pub const cachesar_addr: usize = ra8_cpscu_base_addr + off_cachesar;
pub const tcmsar_addr: usize = ra8_cpscu_base_addr + off_tcmsar;
pub const tcmsabarc_addr: usize = ra8_cpscu_base_addr + off_tcmsabarc;
pub const tcmsabars_addr: usize = ra8_cpscu_base_addr + off_tcmsabars;
pub const sramesar_addr: usize = ra8_cpscu_base_addr + off_sramesar;
pub const ipcsar_addr: usize = ra8_cpscu_base_addr + off_ipcsar;

// Companion R_SYSTEM SAR addresses (Secure-only, PRC4-gated).
pub const sysc_base_addr: usize = 0x4001_E000;
pub const sysc_cgfsar_addr: usize = sysc_base_addr + 0x03C0;
pub const sysc_rstsar_addr: usize = sysc_base_addr + 0x03C4;
pub const sysc_lpmsar_addr: usize = sysc_base_addr + 0x03C8;
pub const sysc_lvdsar_addr: usize = sysc_base_addr + 0x03CC;
pub const sysc_bbfsar_addr: usize = sysc_base_addr + 0x03D0;
pub const sysc_pgcsar_addr: usize = sysc_base_addr + 0x03D8;
pub const sysc_dpfsar_addr: usize = sysc_base_addr + 0x03E0;
pub const sysc_rscsar_addr: usize = sysc_base_addr + 0x03E4;
pub const sysc_dpfsar1_addr: usize = sysc_base_addr + 0x03E8;
pub const sysc_prcr_s_addr: usize = sysc_base_addr + 0x03FA;
pub const prcr_key: u16 = 0xA500;
pub const prcr_prc4_sar: u16 = 0x0010;
pub const prcr_unlock_sar: u16 = prcr_key | prcr_prc4_sar;
pub const prcr_lock_all: u16 = prcr_key;

// Companion R_PMISC.PMSAR[0..14] (16-bit register, 4-byte stride).
pub const pmisc_pmsar_base_addr: usize = 0x4040_0D30;
pub const pmisc_pmsar_stride: usize = 4;
pub const pmisc_pmsar_count: u8 = 15;

// Companion R_ELC.ELCSARA..ELCSARC.
pub const elc_elcsara_addr: usize = 0x4020_1100;
pub const elc_elcsarb_addr: usize = 0x4020_1104;
pub const elc_elcsarc_addr: usize = 0x4020_1108;

// ARMv8-M Secure NVIC_ITNS0..3 (`0xE000_E380..0xE000_E38C`, up to 128 IRQs).
pub const nvic_itns_base_addr: usize = 0xE000_E380;
pub const nvic_itns_word_count: u8 = 4;

// Canonical bit masks (R7KA8D2KF_core0.h).
pub const sramsar_sa0_mask: u32 = 0x0000_0001;
pub const sramsar_sa1_mask: u32 = 0x0000_0002;
pub const sramsar_sa2_mask: u32 = 0x0000_0004;
pub const sramsar_sa3_mask: u32 = 0x0000_0008;
pub const sramsar_wtsa_mask: u32 = 0x0000_0100;
pub const dtcsar_dtcstsa_mask: u32 = 0x0000_0001;
pub const dmacsar_dmastsa_mask: u32 = 0x0000_0001;
pub const tcmsar_tcmsa_mask: u32 = 0x0000_0001;
pub const bussara_bussa0_mask: u32 = 0x0000_0001;
pub const bussarb_bussb0_mask: u32 = 0x0000_0001;
pub const bussarc_bussc0_mask: u32 = 0x0000_0001;
pub const mmpusara_mmpuasa_mask: u32 = 0x0000_0001;
pub const mmpusarb_mmpubsa_mask: u32 = 0x0000_0001;
pub const cpusar_cpusa0_mask: u32 = 0x0000_0001;
pub const icusara_sairqcr_mask: u32 = 0x0000_0001;
pub const icusarb_sanmi_mask: u32 = 0x0000_0001;
pub const icusarc_sadmac_mask: u32 = 0x0000_00FF;
pub const icusard_saselsr0_mask: u32 = 0x0000_0001;

pub const RCpscuRegs = extern struct {
    CSAR: u32 = 0,
    _r0: [3]u32 = @splat(0),
    SRAMSAR: u32 = 0,
    STBRAMSAR: u32 = 0,
    _r1: [6]u32 = @splat(0),
    DTCSAR: u32 = 0,
    DMACSAR: u32 = 0,
    _r2: [2]u32 = @splat(0),
    ICUSARA: u32 = 0,
    ICUSARB: u32 = 0,
    ICUSARC: u32 = 0,
    ICUSARD: u32 = 0,
    ICUSARE: u32 = 0,
    ICUSARF: u32 = 0,
    _r3: [6]u32 = @splat(0),
    ICUSARG: u32 = 0,
    ICUSARH: u32 = 0,
    ICUSARI: u32 = 0,
    ICUSARJ: u32 = 0,
    ICUSARK: u32 = 0,
    ICUSARL: u32 = 0,
    _r4: [30]u32 = @splat(0),
    BUSSARA: u32 = 0,
    BUSSARB: u32 = 0,
    _r5: [2]u32 = @splat(0),
    BUSSARC: u32 = 0,
    BUSPARC: u32 = 0,
    _r6: [2]u32 = @splat(0),
    NMISR: u32 = 0,
    _r7: [3]u32 = @splat(0),
    MMPUSARA: u32 = 0,
    MMPUSARB: u32 = 0,
    _r8: [14]u32 = @splat(0),
    CPUSAR: u32 = 0,
    _r9: [3]u32 = @splat(0),
    DEBUGSAR: u32 = 0,
    _r10: [7]u32 = @splat(0),
    DMACCHSAR: u32 = 0,
    _r11: [3]u32 = @splat(0),
    CPUDSAR: u32 = 0,
    _r12: [15]u32 = @splat(0),
    DMACCHPAR: u32 = 0,
    _r13: [131]u32 = @splat(0),
    SRAMSABAR: [4]u32 = @splat(0),
    _r14: [60]u32 = @splat(0),
    CACHESAR: u32 = 0,
    TCMSAR: u32 = 0,
    TCMSABARC: u32 = 0,
    TCMSABARS: u32 = 0,
    SRAMESAR: u32 = 0,
    _r15: [59]u32 = @splat(0),
    TEVTRCR: u32 = 0,
    _r16: [3]u32 = @splat(0),
    IPCSAR: u32 = 0,
    IPCPAR: u32 = 0,
};

comptime {
    if (@offsetOf(RCpscuRegs, "CSAR") != off_csar) @compileError("CSAR offset mismatch");
    if (@offsetOf(RCpscuRegs, "SRAMSAR") != off_sramsar) @compileError("SRAMSAR offset mismatch");
    if (@offsetOf(RCpscuRegs, "STBRAMSAR") != off_stbramsar) @compileError("STBRAMSAR offset mismatch");
    if (@offsetOf(RCpscuRegs, "DTCSAR") != off_dtcsar) @compileError("DTCSAR offset mismatch");
    if (@offsetOf(RCpscuRegs, "DMACSAR") != off_dmacsar) @compileError("DMACSAR offset mismatch");
    if (@offsetOf(RCpscuRegs, "ICUSARA") != off_icusara) @compileError("ICUSARA offset mismatch");
    if (@offsetOf(RCpscuRegs, "ICUSARF") != off_icusarf) @compileError("ICUSARF offset mismatch");
    if (@offsetOf(RCpscuRegs, "ICUSARG") != off_icusarg) @compileError("ICUSARG offset mismatch");
    if (@offsetOf(RCpscuRegs, "ICUSARL") != off_icusarl) @compileError("ICUSARL offset mismatch");
    if (@offsetOf(RCpscuRegs, "BUSSARA") != off_bussara) @compileError("BUSSARA offset mismatch");
    if (@offsetOf(RCpscuRegs, "BUSSARB") != off_bussarb) @compileError("BUSSARB offset mismatch");
    if (@offsetOf(RCpscuRegs, "BUSSARC") != off_bussarc) @compileError("BUSSARC offset mismatch");
    if (@offsetOf(RCpscuRegs, "NMISR") != off_nmisr) @compileError("NMISR offset mismatch");
    if (@offsetOf(RCpscuRegs, "MMPUSARA") != off_mmpusara) @compileError("MMPUSARA offset mismatch");
    if (@offsetOf(RCpscuRegs, "MMPUSARB") != off_mmpusarb) @compileError("MMPUSARB offset mismatch");
    if (@offsetOf(RCpscuRegs, "CPUSAR") != off_cpusar) @compileError("CPUSAR offset mismatch");
    if (@offsetOf(RCpscuRegs, "DEBUGSAR") != off_debugsar) @compileError("DEBUGSAR offset mismatch");
    if (@offsetOf(RCpscuRegs, "DMACCHSAR") != off_dmacchsar) @compileError("DMACCHSAR offset mismatch");
    if (@offsetOf(RCpscuRegs, "CPUDSAR") != off_cpudsar) @compileError("CPUDSAR offset mismatch");
    if (@offsetOf(RCpscuRegs, "DMACCHPAR") != off_dmacchpar) @compileError("DMACCHPAR offset mismatch");
    if (@offsetOf(RCpscuRegs, "SRAMSABAR") != off_sramsabar0) @compileError("SRAMSABAR0 offset mismatch");
    if (@offsetOf(RCpscuRegs, "CACHESAR") != off_cachesar) @compileError("CACHESAR offset mismatch");
    if (@offsetOf(RCpscuRegs, "TCMSAR") != off_tcmsar) @compileError("TCMSAR offset mismatch");
    if (@offsetOf(RCpscuRegs, "SRAMESAR") != off_sramesar) @compileError("SRAMESAR offset mismatch");
    if (@offsetOf(RCpscuRegs, "TEVTRCR") != off_tevtrcr) @compileError("TEVTRCR offset mismatch");
    if (@offsetOf(RCpscuRegs, "IPCSAR") != off_ipcsar) @compileError("IPCSAR offset mismatch");
    if (@offsetOf(RCpscuRegs, "IPCPAR") != off_ipcpar) @compileError("IPCPAR offset mismatch");
}

/// Secure-only pointer to `R_CPSCU`.
pub inline fn ra8_cpscu() *volatile RCpscuRegs {
    return @ptrFromInt(ra8_cpscu_base_addr);
}

/// Secure address of `R_PMISC.PMSAR[port]` (ports 0..14).
pub inline fn pmsarAddr(port: u8) ?usize {
    if (port >= pmisc_pmsar_count) return null;
    return pmisc_pmsar_base_addr + @as(usize, port) * pmisc_pmsar_stride;
}

/// Secure address of `R_CPSCU.SRAMSABAR[bank]` (banks 0..3).
pub inline fn sramsabarAddr(bank: u8) ?usize {
    if (bank >= 4) return null;
    return sramsabar0_addr + @as(usize, bank) * @sizeOf(u32);
}

/// Secure address of ARMv8-M `NVIC_ITNS[word]` (`word` in `0..3`).
pub inline fn nvicItnsAddr(word: u8) ?usize {
    if (word >= nvic_itns_word_count) return null;
    return nvic_itns_base_addr + @as(usize, word) * @sizeOf(u32);
}

test "CPSCU register offsets and helper addresses match RA8D2/RA8P1 HUM" {
    try std.testing.expectEqual(@as(usize, 0x4000_8000), ra8_cpscu_base_addr);
    try std.testing.expectEqual(@as(usize, 0x4000_8010), sramsar_addr);
    try std.testing.expectEqual(@as(usize, 0x4000_8030), dtcsar_addr);
    try std.testing.expectEqual(@as(usize, 0x4000_8034), dmacsar_addr);
    try std.testing.expectEqual(@as(usize, 0x4000_8040), icusara_addr);
    try std.testing.expectEqual(@as(usize, 0x4000_8070), icusarg_addr);
    try std.testing.expectEqual(@as(usize, 0x4000_8100), bussara_addr);
    try std.testing.expectEqual(@as(usize, 0x4000_8130), mmpusara_addr);
    try std.testing.expectEqual(@as(usize, 0x4000_8170), cpusar_addr);
    try std.testing.expectEqual(@as(usize, 0x4000_8504), tcmsar_addr);
    try std.testing.expectEqual(@as(usize, 0x4000_8610), ipcsar_addr);
    try std.testing.expectEqual(@as(?usize, 0x4040_0D30), pmsarAddr(0));
    try std.testing.expectEqual(@as(?usize, 0x4040_0D68), pmsarAddr(14));
    try std.testing.expectEqual(@as(?usize, null), pmsarAddr(15));
    try std.testing.expectEqual(@as(?usize, 0xE000_E380), nvicItnsAddr(0));
    try std.testing.expectEqual(@as(?usize, 0xE000_E38C), nvicItnsAddr(3));
    try std.testing.expectEqual(@as(?usize, null), nvicItnsAddr(4));
}
