//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `sram` peripheral register definitions and MMIO accessors.

pub const Ra8SramAddr = usize;
pub const k_ra8_sram_base_addr: Ra8SramAddr = 0x40002000;
pub const k_ra8_sram_base_addr_ns: Ra8SramAddr = 0x50002000;
pub const k_ra8_sram_cpscu_base_addr: Ra8SramAddr = 0x40008000;
pub const k_ra8_sram_cpscu_base_ns: Ra8SramAddr = 0x50008000;
pub const k_ra8_sram_data_base_addr: Ra8SramAddr = 0x22000000;
pub const k_ra8_sram_data_base_ns: Ra8SramAddr = 0x32000000;

pub const Ra8SramBankOffset = u32;
pub const k_ra8_sram_bank0_data_off: Ra8SramBankOffset = 0x00000000;
pub const k_ra8_sram_bank1_data_off: Ra8SramBankOffset = 0x00080000;
pub const k_ra8_sram_bank2_data_off: Ra8SramBankOffset = 0x00100000;
pub const k_ra8_sram_bank3_data_off: Ra8SramBankOffset = 0x00180000;
pub const k_ra8_sram_bank012_size: Ra8SramBankOffset = 0x00080000;
pub const k_ra8_sram_bank3_size: Ra8SramBankOffset = 0x00020000;

pub const Ra8SramEccRegionOff = u32;
pub const k_ra8_sram_ecc_bank0_off: Ra8SramEccRegionOff = 0x001A0000;
pub const k_ra8_sram_ecc_bank1_off: Ra8SramEccRegionOff = 0x001B0000;
pub const k_ra8_sram_ecc_bank2_off: Ra8SramEccRegionOff = 0x001C0000;
pub const k_ra8_sram_ecc_bank3_off: Ra8SramEccRegionOff = 0x001D0000;
pub const k_ra8_sram_ecc_bank012_sz: Ra8SramEccRegionOff = 0x00010000;
pub const k_ra8_sram_ecc_bank3_sz: Ra8SramEccRegionOff = 0x00004000;

pub const Ra8SramBankCount = u8;
pub const k_ra8_sram_bank_count: Ra8SramBankCount = 4;

pub const Ra8SramEarPair = u8;
pub const k_ra8_sram_ear_pair_count: Ra8SramEarPair = 2;
pub const k_ra8_sram_ear_slot_1bit: Ra8SramEarPair = 0;
pub const k_ra8_sram_ear_slot_2bit: Ra8SramEarPair = 1;

pub const Ra8SramEccWord = u8;
pub const k_ra8_sram_ecc_word_bytes: Ra8SramEccWord = 8;
pub const k_ra8_sram_ecc_word_shift: Ra8SramEccWord = 3;

pub const Ra8SramFillPattern = u64;
pub const k_ra8_sram_zero_init_word: Ra8SramFillPattern = 0x0000000000000000;

pub const Ra8SramPrcrKey = u16;
pub const k_ra8_sram_prcr_unlock: Ra8SramPrcrKey = 0xA501;
pub const k_ra8_sram_prcr_lock: Ra8SramPrcrKey = 0xA500;
pub const k_ra8_sram_prcr_kw: Ra8SramPrcrKey = 0xA500;
pub const k_ra8_sram_prcr_pr_msk: Ra8SramPrcrKey = 0x0001;

pub const Ra8SramWtscMask = u8;
pub const k_ra8_sram_wtsc_wten: Ra8SramWtscMask = 0x01;
pub const k_ra8_sram_wtsc_msk: Ra8SramWtscMask = 0x01;

pub const Ra8SramIclkThreshold = u32;
pub const k_ra8_sram_iclk_threshold_250mhz: Ra8SramIclkThreshold = 125000000;
pub const k_ra8_sram_iclk_threshold_200mhz: Ra8SramIclkThreshold = 100000000;
pub const k_ra8_sram_iclk_threshold_150mhz: Ra8SramIclkThreshold = 75000000;
pub const k_ra8_sram_iclk_max_default: Ra8SramIclkThreshold = 250000000;

pub const Ra8SramCrBit = u8;
pub const k_ra8_sram_cr_bit_oad: Ra8SramCrBit = 0;
pub const k_ra8_sram_cr_bit_eccmod0: Ra8SramCrBit = 2;
pub const k_ra8_sram_cr_bit_eccmod1: Ra8SramCrBit = 3;
pub const k_ra8_sram_cr_bit_e1stsen: Ra8SramCrBit = 4;
pub const k_ra8_sram_cr_bit_tstbyp: Ra8SramCrBit = 7;

pub const Ra8SramCrMask = u8;
pub const k_ra8_sram_cr_mask_oad: Ra8SramCrMask = 0x01;
pub const k_ra8_sram_cr_mask_eccmod: Ra8SramCrMask = 0x0C;
pub const k_ra8_sram_cr_mask_e1stsen: Ra8SramCrMask = 0x10;
pub const k_ra8_sram_cr_mask_tstbyp: Ra8SramCrMask = 0x80;
pub const k_ra8_sram_cr_mask_all: Ra8SramCrMask = 0x9D;

pub const Ra8SramCrEccmod = u8;
pub const k_ra8_sram_eccmod_disabled: Ra8SramCrEccmod = 0x00;
pub const k_ra8_sram_eccmod_no_check: Ra8SramCrEccmod = 0x08;
pub const k_ra8_sram_eccmod_with_chk: Ra8SramCrEccmod = 0x0C;

pub const Ra8SramCrSelfTest = u8;
pub const k_ra8_sram_cr_self_test_phase_write: Ra8SramCrSelfTest = 0x08;
pub const k_ra8_sram_cr_self_test_phase_bypass: Ra8SramCrSelfTest = 0x80;
pub const k_ra8_sram_cr_self_test_phase_verify: Ra8SramCrSelfTest = 0x1C;

pub const Ra8SramEccrgnValue = u8;
pub const k_ra8_sram_eccrgn_off: Ra8SramEccrgnValue = 0;
pub const k_ra8_sram_eccrgn_128kb: Ra8SramEccrgnValue = 1;
pub const k_ra8_sram_eccrgn_256kb: Ra8SramEccrgnValue = 2;
pub const k_ra8_sram_eccrgn_384kb: Ra8SramEccrgnValue = 3;
pub const k_ra8_sram_eccrgn_512kb: Ra8SramEccrgnValue = 4;
pub const k_ra8_sram_eccrgn_field_msk: Ra8SramEccrgnValue = 0x07;

pub const Ra8SramEsrBit = u16;
pub const k_ra8_sram_err_bank0_1bit: Ra8SramEsrBit = 0x0001;
pub const k_ra8_sram_err_bank0_2bit: Ra8SramEsrBit = 0x0002;
pub const k_ra8_sram_err_bank1_1bit: Ra8SramEsrBit = 0x0004;
pub const k_ra8_sram_err_bank1_2bit: Ra8SramEsrBit = 0x0008;
pub const k_ra8_sram_err_bank2_1bit: Ra8SramEsrBit = 0x0010;
pub const k_ra8_sram_err_bank2_2bit: Ra8SramEsrBit = 0x0020;
pub const k_ra8_sram_err_bank3_1bit: Ra8SramEsrBit = 0x0040;
pub const k_ra8_sram_err_bank3_2bit: Ra8SramEsrBit = 0x0080;
pub const k_ra8_sram_err_all_mask: Ra8SramEsrBit = 0x00FF;
pub const k_ra8_sram_err_all_1bit: Ra8SramEsrBit = 0x0055;
pub const k_ra8_sram_err_all_2bit: Ra8SramEsrBit = 0x00AA;

pub const Ra8SramSarBit = u32;
pub const k_ra8_sram_sar_bit_sa0: Ra8SramSarBit = 0x00000001;
pub const k_ra8_sram_sar_bit_sa1: Ra8SramSarBit = 0x00000002;
pub const k_ra8_sram_sar_bit_sa2: Ra8SramSarBit = 0x00000004;
pub const k_ra8_sram_sar_bit_sa3: Ra8SramSarBit = 0x00000008;
pub const k_ra8_sram_sar_bit_wtsa: Ra8SramSarBit = 0x00000100;
pub const k_ra8_sram_sar_bank_msk: Ra8SramSarBit = 0x0000000F;
pub const k_ra8_sram_sar_writable: Ra8SramSarBit = 0x0000010F;

pub const Ra8SramEsarBit = u32;
pub const k_ra8_sram_esar_bit_esa: Ra8SramEsarBit = 0x00000001;
pub const k_ra8_sram_esar_writable: Ra8SramEsarBit = 0x00000001;

pub const Ra8SramSabarLimit = u32;
pub const k_ra8_sram_sabar_align_mask: Ra8SramSabarLimit = 0x00001FFF;
pub const k_ra8_sram_sabar_field_mask: Ra8SramSabarLimit = 0x001FE000;
pub const k_ra8_sram_sabar_bank0_full: Ra8SramSabarLimit = 0x00080000;
pub const k_ra8_sram_sabar_bank1_full: Ra8SramSabarLimit = 0x00100000;
pub const k_ra8_sram_sabar_bank2_full: Ra8SramSabarLimit = 0x00180000;
pub const k_ra8_sram_sabar_bank3_full: Ra8SramSabarLimit = 0x001A0000;

pub const Ra8SramPad = u16;
pub const k_ra8_sram_pad_wtsc_to_cr: Ra8SramPad = 7;
pub const k_ra8_sram_pad_cr_sparse_bytes: Ra8SramPad = 12;
pub const k_ra8_sram_pad_eccrgn_sparse: Ra8SramPad = 12;
pub const k_ra8_sram_cpscu_pad_sramsar: Ra8SramPad = 0x3EC;
pub const k_ra8_sram_cpscu_pad_after_sabar: Ra8SramPad = 0x100;

pub const Ra8SramIndexed = u8;
pub const k_ra8_sram_cr_base_off: Ra8SramIndexed = 0x10;
pub const k_ra8_sram_eccrgn_base_off: Ra8SramIndexed = 0x30;
pub const k_ra8_sram_sparse_stride: Ra8SramIndexed = 4;

pub const RSramRegs = extern struct {
    SRAMPRCR_S: u16,
    _r0: u16,
    SRAMPRCR_NS: u16,
    _r1: u16,
    SRAMWTSC: u8,
    _r2: [k_ra8_sram_pad_wtsc_to_cr]u8,
    SRAMCR: [k_ra8_sram_bank_count]u8,
    _r3: [k_ra8_sram_pad_cr_sparse_bytes]u8,
    _r4: [16]u8,
    SRAMECCRGN: [k_ra8_sram_bank_count]u8,
    _r5: [k_ra8_sram_pad_eccrgn_sparse]u8,
    SRAMESR: u16,
    _r6: u16,
    _r7: [4]u8,
    SRAMESCLR: u16,
    _r8: u16,
    _r9: [4]u8,
    SRAMEAR: [k_ra8_sram_bank_count][k_ra8_sram_ear_pair_count]u32,
};

pub const RSramCpscuRegs = extern struct {
    _r0: [0x010]u8,
    SRAMSAR: u32,
    _r1: [k_ra8_sram_cpscu_pad_sramsar]u8,
    SRAMSABAR: [k_ra8_sram_bank_count]u32,
    _r2: [k_ra8_sram_cpscu_pad_after_sabar]u8,
    SRAMESAR: u32,
    _r3: u32,
};

pub inline fn ra8_sram_regs() *volatile RSramRegs {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_sram_base_addr)));
}

pub inline fn ra8_sram_cpscu_regs() *volatile RSramCpscuRegs {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_sram_cpscu_base_addr)));
}

pub inline fn ra8_sram_cr_ptr(regs: *volatile RSramRegs, bank: u8) *volatile u8 {
    const base: usize = @intFromPtr(regs);
    return @ptrFromInt(base + @as(usize, k_ra8_sram_cr_base_off) + (@as(usize, bank) * @as(usize, k_ra8_sram_sparse_stride)));
}

pub inline fn ra8_sram_eccrgn_ptr(regs: *volatile RSramRegs, bank: u8) *volatile u8 {
    const base: usize = @intFromPtr(regs);
    return @ptrFromInt(base + @as(usize, k_ra8_sram_eccrgn_base_off) + (@as(usize, bank) * @as(usize, k_ra8_sram_sparse_stride)));
}

pub inline fn ra8_sram_bank_data_ptr(bank: u8) *volatile u64 {
    return @ptrFromInt(k_ra8_sram_data_base_addr + (@as(usize, bank) * @as(usize, k_ra8_sram_bank012_size)));
}

pub inline fn ra8_sram_bank_size_bytes(bank: u8) u32 {
    return if (bank == 3) k_ra8_sram_bank3_size else k_ra8_sram_bank012_size;
}

pub inline fn ra8_sram_bank_ecc_size_bytes(bank: u8) u32 {
    return if (bank == 3) k_ra8_sram_ecc_bank3_sz else k_ra8_sram_ecc_bank012_sz;
}

// Phase B compat aliases for external callers outside libs/hal.
pub const r_sram_cpscu_regs_t = RSramCpscuRegs;
pub const r_sram_regs_t = RSramRegs;
