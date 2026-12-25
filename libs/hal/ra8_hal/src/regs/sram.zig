//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `sram` peripheral register definitions and MMIO accessors.

pub const ra8_sram_addr_t = usize;
pub const k_ra8_sram_base_addr: ra8_sram_addr_t = 0x40002000;
pub const k_ra8_sram_base_addr_ns: ra8_sram_addr_t = 0x50002000;
pub const k_ra8_sram_cpscu_base_addr: ra8_sram_addr_t = 0x40008000;
pub const k_ra8_sram_cpscu_base_ns: ra8_sram_addr_t = 0x50008000;
pub const k_ra8_sram_data_base_addr: ra8_sram_addr_t = 0x22000000;
pub const k_ra8_sram_data_base_ns: ra8_sram_addr_t = 0x32000000;

pub const ra8_sram_bank_offset_t = u32;
pub const k_ra8_sram_bank0_data_off: ra8_sram_bank_offset_t = 0x00000000;
pub const k_ra8_sram_bank1_data_off: ra8_sram_bank_offset_t = 0x00080000;
pub const k_ra8_sram_bank2_data_off: ra8_sram_bank_offset_t = 0x00100000;
pub const k_ra8_sram_bank3_data_off: ra8_sram_bank_offset_t = 0x00180000;
pub const k_ra8_sram_bank012_size: ra8_sram_bank_offset_t = 0x00080000;
pub const k_ra8_sram_bank3_size: ra8_sram_bank_offset_t = 0x00020000;

pub const ra8_sram_ecc_region_off_t = u32;
pub const k_ra8_sram_ecc_bank0_off: ra8_sram_ecc_region_off_t = 0x001A0000;
pub const k_ra8_sram_ecc_bank1_off: ra8_sram_ecc_region_off_t = 0x001B0000;
pub const k_ra8_sram_ecc_bank2_off: ra8_sram_ecc_region_off_t = 0x001C0000;
pub const k_ra8_sram_ecc_bank3_off: ra8_sram_ecc_region_off_t = 0x001D0000;
pub const k_ra8_sram_ecc_bank012_sz: ra8_sram_ecc_region_off_t = 0x00010000;
pub const k_ra8_sram_ecc_bank3_sz: ra8_sram_ecc_region_off_t = 0x00004000;

pub const ra8_sram_bank_count_t = u8;
pub const k_ra8_sram_bank_count: ra8_sram_bank_count_t = 4;

pub const ra8_sram_ear_pair_t = u8;
pub const k_ra8_sram_ear_pair_count: ra8_sram_ear_pair_t = 2;
pub const k_ra8_sram_ear_slot_1bit: ra8_sram_ear_pair_t = 0;
pub const k_ra8_sram_ear_slot_2bit: ra8_sram_ear_pair_t = 1;

pub const ra8_sram_ecc_word_t = u8;
pub const k_ra8_sram_ecc_word_bytes: ra8_sram_ecc_word_t = 8;
pub const k_ra8_sram_ecc_word_shift: ra8_sram_ecc_word_t = 3;

pub const ra8_sram_fill_pattern_t = u64;
pub const k_ra8_sram_zero_init_word: ra8_sram_fill_pattern_t = 0x0000000000000000;

pub const ra8_sram_prcr_key_t = u16;
pub const k_ra8_sram_prcr_unlock: ra8_sram_prcr_key_t = 0xA501;
pub const k_ra8_sram_prcr_lock: ra8_sram_prcr_key_t = 0xA500;
pub const k_ra8_sram_prcr_kw: ra8_sram_prcr_key_t = 0xA500;
pub const k_ra8_sram_prcr_pr_msk: ra8_sram_prcr_key_t = 0x0001;

pub const ra8_sram_wtsc_mask_t = u8;
pub const k_ra8_sram_wtsc_wten: ra8_sram_wtsc_mask_t = 0x01;
pub const k_ra8_sram_wtsc_msk: ra8_sram_wtsc_mask_t = 0x01;

pub const ra8_sram_iclk_threshold_t = u32;
pub const k_ra8_sram_iclk_threshold_250mhz: ra8_sram_iclk_threshold_t = 125000000;
pub const k_ra8_sram_iclk_threshold_200mhz: ra8_sram_iclk_threshold_t = 100000000;
pub const k_ra8_sram_iclk_threshold_150mhz: ra8_sram_iclk_threshold_t = 75000000;
pub const k_ra8_sram_iclk_max_default: ra8_sram_iclk_threshold_t = 250000000;

pub const ra8_sram_cr_bit_t = u8;
pub const k_ra8_sram_cr_bit_oad: ra8_sram_cr_bit_t = 0;
pub const k_ra8_sram_cr_bit_eccmod0: ra8_sram_cr_bit_t = 2;
pub const k_ra8_sram_cr_bit_eccmod1: ra8_sram_cr_bit_t = 3;
pub const k_ra8_sram_cr_bit_e1stsen: ra8_sram_cr_bit_t = 4;
pub const k_ra8_sram_cr_bit_tstbyp: ra8_sram_cr_bit_t = 7;

pub const ra8_sram_cr_mask_t = u8;
pub const k_ra8_sram_cr_mask_oad: ra8_sram_cr_mask_t = 0x01;
pub const k_ra8_sram_cr_mask_eccmod: ra8_sram_cr_mask_t = 0x0C;
pub const k_ra8_sram_cr_mask_e1stsen: ra8_sram_cr_mask_t = 0x10;
pub const k_ra8_sram_cr_mask_tstbyp: ra8_sram_cr_mask_t = 0x80;
pub const k_ra8_sram_cr_mask_all: ra8_sram_cr_mask_t = 0x9D;

pub const ra8_sram_cr_eccmod_t = u8;
pub const k_ra8_sram_eccmod_disabled: ra8_sram_cr_eccmod_t = 0x00;
pub const k_ra8_sram_eccmod_no_check: ra8_sram_cr_eccmod_t = 0x08;
pub const k_ra8_sram_eccmod_with_chk: ra8_sram_cr_eccmod_t = 0x0C;

pub const ra8_sram_cr_self_test_t = u8;
pub const k_ra8_sram_cr_self_test_phase_write: ra8_sram_cr_self_test_t = 0x08;
pub const k_ra8_sram_cr_self_test_phase_bypass: ra8_sram_cr_self_test_t = 0x80;
pub const k_ra8_sram_cr_self_test_phase_verify: ra8_sram_cr_self_test_t = 0x1C;

pub const ra8_sram_eccrgn_value_t = u8;
pub const k_ra8_sram_eccrgn_off: ra8_sram_eccrgn_value_t = 0;
pub const k_ra8_sram_eccrgn_128kb: ra8_sram_eccrgn_value_t = 1;
pub const k_ra8_sram_eccrgn_256kb: ra8_sram_eccrgn_value_t = 2;
pub const k_ra8_sram_eccrgn_384kb: ra8_sram_eccrgn_value_t = 3;
pub const k_ra8_sram_eccrgn_512kb: ra8_sram_eccrgn_value_t = 4;
pub const k_ra8_sram_eccrgn_field_msk: ra8_sram_eccrgn_value_t = 0x07;

pub const ra8_sram_esr_bit_t = u16;
pub const k_ra8_sram_err_bank0_1bit: ra8_sram_esr_bit_t = 0x0001;
pub const k_ra8_sram_err_bank0_2bit: ra8_sram_esr_bit_t = 0x0002;
pub const k_ra8_sram_err_bank1_1bit: ra8_sram_esr_bit_t = 0x0004;
pub const k_ra8_sram_err_bank1_2bit: ra8_sram_esr_bit_t = 0x0008;
pub const k_ra8_sram_err_bank2_1bit: ra8_sram_esr_bit_t = 0x0010;
pub const k_ra8_sram_err_bank2_2bit: ra8_sram_esr_bit_t = 0x0020;
pub const k_ra8_sram_err_bank3_1bit: ra8_sram_esr_bit_t = 0x0040;
pub const k_ra8_sram_err_bank3_2bit: ra8_sram_esr_bit_t = 0x0080;
pub const k_ra8_sram_err_all_mask: ra8_sram_esr_bit_t = 0x00FF;
pub const k_ra8_sram_err_all_1bit: ra8_sram_esr_bit_t = 0x0055;
pub const k_ra8_sram_err_all_2bit: ra8_sram_esr_bit_t = 0x00AA;

pub const ra8_sram_sar_bit_t = u32;
pub const k_ra8_sram_sar_bit_sa0: ra8_sram_sar_bit_t = 0x00000001;
pub const k_ra8_sram_sar_bit_sa1: ra8_sram_sar_bit_t = 0x00000002;
pub const k_ra8_sram_sar_bit_sa2: ra8_sram_sar_bit_t = 0x00000004;
pub const k_ra8_sram_sar_bit_sa3: ra8_sram_sar_bit_t = 0x00000008;
pub const k_ra8_sram_sar_bit_wtsa: ra8_sram_sar_bit_t = 0x00000100;
pub const k_ra8_sram_sar_bank_msk: ra8_sram_sar_bit_t = 0x0000000F;
pub const k_ra8_sram_sar_writable: ra8_sram_sar_bit_t = 0x0000010F;

pub const ra8_sram_esar_bit_t = u32;
pub const k_ra8_sram_esar_bit_esa: ra8_sram_esar_bit_t = 0x00000001;
pub const k_ra8_sram_esar_writable: ra8_sram_esar_bit_t = 0x00000001;

pub const ra8_sram_sabar_limit_t = u32;
pub const k_ra8_sram_sabar_align_mask: ra8_sram_sabar_limit_t = 0x00001FFF;
pub const k_ra8_sram_sabar_field_mask: ra8_sram_sabar_limit_t = 0x001FE000;
pub const k_ra8_sram_sabar_bank0_full: ra8_sram_sabar_limit_t = 0x00080000;
pub const k_ra8_sram_sabar_bank1_full: ra8_sram_sabar_limit_t = 0x00100000;
pub const k_ra8_sram_sabar_bank2_full: ra8_sram_sabar_limit_t = 0x00180000;
pub const k_ra8_sram_sabar_bank3_full: ra8_sram_sabar_limit_t = 0x001A0000;

pub const ra8_sram_pad_t = u16;
pub const k_ra8_sram_pad_wtsc_to_cr: ra8_sram_pad_t = 7;
pub const k_ra8_sram_pad_cr_sparse_bytes: ra8_sram_pad_t = 12;
pub const k_ra8_sram_pad_eccrgn_sparse: ra8_sram_pad_t = 12;
pub const k_ra8_sram_cpscu_pad_sramsar: ra8_sram_pad_t = 0x3EC;
pub const k_ra8_sram_cpscu_pad_after_sabar: ra8_sram_pad_t = 0x100;

pub const ra8_sram_indexed_t = u8;
pub const k_ra8_sram_cr_base_off: ra8_sram_indexed_t = 0x10;
pub const k_ra8_sram_eccrgn_base_off: ra8_sram_indexed_t = 0x30;
pub const k_ra8_sram_sparse_stride: ra8_sram_indexed_t = 4;

pub const r_sram_regs_t = extern struct {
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

pub const r_sram_cpscu_regs_t = extern struct {
    _r0: [0x010]u8,
    SRAMSAR: u32,
    _r1: [k_ra8_sram_cpscu_pad_sramsar]u8,
    SRAMSABAR: [k_ra8_sram_bank_count]u32,
    _r2: [k_ra8_sram_cpscu_pad_after_sabar]u8,
    SRAMESAR: u32,
    _r3: u32,
};

pub inline fn ra8_sram_regs() *volatile r_sram_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_sram_base_addr)));
}

pub inline fn ra8_sram_cpscu_regs() *volatile r_sram_cpscu_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_sram_cpscu_base_addr)));
}

pub inline fn ra8_sram_cr_ptr(regs: *volatile r_sram_regs_t, bank: u8) *volatile u8 {
    const base: usize = @intFromPtr(regs);
    return @ptrFromInt(base + @as(usize, k_ra8_sram_cr_base_off) + (@as(usize, bank) * @as(usize, k_ra8_sram_sparse_stride)));
}

pub inline fn ra8_sram_eccrgn_ptr(regs: *volatile r_sram_regs_t, bank: u8) *volatile u8 {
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
