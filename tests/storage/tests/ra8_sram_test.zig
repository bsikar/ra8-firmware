//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the SRAM driver init/deinit/stop lifecycle.

const std = @import("std");
const c = @import("storage_test_compat");

const k_t_ecc_mode_bad: u8 = 0xFF;
const k_ra8_sram_test_bank_first: u8 = 0;
const k_ra8_sram_test_bank_one: u8 = 1;
const k_ra8_sram_test_bank_mid: u8 = 2;
const k_ra8_sram_test_bank_last: u8 = 3;
const k_ra8_sram_test_bank_bad: u8 = 4;
const k_ra8_sram_test_sabar_off: u32 = 0x10000;

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

fn makeDefaultCfg() c.ra8_sram_config_t {
    var cfg: c.ra8_sram_config_t = .{};
    for (0..c.k_ra8_sram_bank_count) |i| {
        cfg.banks[i].ecc_mode = c.k_ra8_sram_ecc_disabled;
        cfg.banks[i].on_error = c.k_ra8_sram_on_error_interrupt;
        cfg.banks[i].enable_1bit_latch = false;
        cfg.banks[i].eccrgn = c.k_ra8_sram_region_off;
        cfg.banks[i].zero_init = false;
    }
    cfg.apply_security = false;
    return cfg;
}

test "sram init null cfg" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sram_init(null));
}

test "sram init happy (all banks disabled)" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_init(&cfg));

    const regs = c.ra8_sram_regs();
    for (0..c.k_ra8_sram_bank_count) |bank| {
        try std.testing.expectEqual(@as(u8, 0), c.ra8_sram_cr_ptr(regs, @intCast(bank)).*);
        try std.testing.expectEqual(@as(u8, 0), c.ra8_sram_eccrgn_ptr(regs, @intCast(bank)).*);
    }
    try std.testing.expectEqual(@as(u8, 0), regs.*.SRAMWTSC);
}

test "sram init with ECC checking on bank 0" {
    prep();
    var cfg = makeDefaultCfg();
    cfg.banks[k_ra8_sram_test_bank_first].ecc_mode = c.k_ra8_sram_ecc_with_chk;
    cfg.banks[k_ra8_sram_test_bank_first].on_error = c.k_ra8_sram_on_error_interrupt;
    cfg.banks[k_ra8_sram_test_bank_first].enable_1bit_latch = true;
    cfg.banks[k_ra8_sram_test_bank_first].eccrgn = c.k_ra8_sram_region_512kb;
    cfg.banks[k_ra8_sram_test_bank_first].zero_init = true;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_init(&cfg));

    const regs = c.ra8_sram_regs();
    const cr = c.ra8_sram_cr_ptr(regs, k_ra8_sram_test_bank_first).*;
    const expect: u8 = c.k_ra8_sram_eccmod_with_chk | c.k_ra8_sram_cr_mask_e1stsen;
    try std.testing.expectEqual(expect, cr);
    try std.testing.expectEqual(
        @as(u8, c.k_ra8_sram_eccrgn_512kb),
        c.ra8_sram_eccrgn_ptr(regs, k_ra8_sram_test_bank_first).*,
    );
    try std.testing.expectEqual(@as(u8, 0), c.ra8_sram_cr_ptr(regs, k_ra8_sram_test_bank_mid).*);
    try std.testing.expectEqual(@as(u16, c.k_ra8_sram_prcr_lock), regs.*.SRAMPRCR_S);
}

test "sram init invalid ecc_mode" {
    prep();
    var cfg = makeDefaultCfg();
    cfg.banks[k_ra8_sram_test_bank_first].ecc_mode = k_t_ecc_mode_bad;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_init(&cfg));
}

test "sram init bank3 cannot exceed 128 KB region" {
    prep();
    var cfg = makeDefaultCfg();
    cfg.banks[k_ra8_sram_test_bank_last].eccrgn = c.k_ra8_sram_region_256kb;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_init(&cfg));
}

test "sram init preserves the wait state cgc_init set" {
    prep();
    const regs = c.ra8_sram_regs();
    regs.*.SRAMWTSC = c.k_ra8_sram_wtsc_wten;

    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_init(&cfg));
    try std.testing.expectEqual(@as(u8, c.k_ra8_sram_wtsc_wten), regs.*.SRAMWTSC);
}

test "sram init applies SRAMSAR / SRAMESAR / SRAMSABARn" {
    prep();
    var cfg = makeDefaultCfg();
    cfg.apply_security = true;
    cfg.security.bank_ns[k_ra8_sram_test_bank_one] = true;
    cfg.security.wtsc_ns = true;
    cfg.security.ecc_region_ns = true;
    cfg.security.boundary_offset[k_ra8_sram_test_bank_first] = 0;
    cfg.security.boundary_offset[k_ra8_sram_test_bank_one] = k_ra8_sram_test_sabar_off;
    cfg.security.boundary_offset[k_ra8_sram_test_bank_mid] = 0;
    cfg.security.boundary_offset[k_ra8_sram_test_bank_last] = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_init(&cfg));

    const cpscu = c.ra8_sram_cpscu_regs();
    const expected_sar: u32 = c.k_ra8_sram_sar_bit_sa1 | c.k_ra8_sram_sar_bit_wtsa;
    try std.testing.expectEqual(expected_sar, cpscu.*.SRAMSAR);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sram_esar_bit_esa), cpscu.*.SRAMESAR);
    try std.testing.expectEqual(k_ra8_sram_test_sabar_off, cpscu.*.SRAMSABAR[k_ra8_sram_test_bank_one]);
    try std.testing.expectEqual(@as(u16, c.k_ra8_prcr_lock_all), c.ra8_sys_prcr().*);
}

test "sram deinit clears SRAMCRn" {
    prep();
    var cfg = makeDefaultCfg();
    cfg.banks[k_ra8_sram_test_bank_first].ecc_mode = c.k_ra8_sram_ecc_no_check;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_deinit());

    const regs = c.ra8_sram_regs();
    for (0..c.k_ra8_sram_bank_count) |bank| {
        try std.testing.expectEqual(@as(u8, 0), c.ra8_sram_cr_ptr(regs, @intCast(bank)).*);
        try std.testing.expectEqual(@as(u8, 0), c.ra8_sram_eccrgn_ptr(regs, @intCast(bank)).*);
    }
    try std.testing.expectEqual(@as(u8, 0), regs.*.SRAMWTSC);
}

test "sram enter_stop / exit_stop ok" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_enter_stop(k_ra8_sram_test_bank_mid));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_exit_stop(k_ra8_sram_test_bank_mid));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_enter_stop(k_ra8_sram_test_bank_bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_exit_stop(k_ra8_sram_test_bank_bad));
}
