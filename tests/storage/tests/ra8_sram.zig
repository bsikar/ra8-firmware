//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the SRAM driver init/deinit/stop lifecycle.

const std = @import("std");
const fw_core = @import("fw_core");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");

const Ra8SramEccMode = u8;
const ra8_sram_ecc_disabled: Ra8SramEccMode = 0;
const ra8_sram_ecc_no_check: Ra8SramEccMode = 1;
const ra8_sram_ecc_with_chk: Ra8SramEccMode = 2;

const Ra8SramOnError = u8;
const ra8_sram_on_error_interrupt: Ra8SramOnError = 0;
const ra8_sram_on_error_reset: Ra8SramOnError = 1;

const Ra8SramEccrgnSize = u8;
const ra8_sram_region_off: Ra8SramEccrgnSize = 0;
const ra8_sram_region_128kb: Ra8SramEccrgnSize = 1;
const ra8_sram_region_256kb: Ra8SramEccrgnSize = 2;
const ra8_sram_region_384kb: Ra8SramEccrgnSize = 3;
const ra8_sram_region_512kb: Ra8SramEccrgnSize = 4;

const Ra8SramBankCfg = extern struct {
    ecc_mode: Ra8SramEccMode = 0,
    on_error: Ra8SramOnError = 0,
    enable_1bit_latch: bool = false,
    eccrgn: Ra8SramEccrgnSize = 0,
    zero_init: bool = false,
};

const Ra8SramSecurityCfg = extern struct {
    bank_ns: [soc.sram.ra8_sram_bank_count]bool = @splat(false),
    wtsc_ns: bool = false,
    ecc_region_ns: bool = false,
    boundary_offset: [soc.sram.ra8_sram_bank_count]u32 = @splat(0),
};

const Ra8SramConfig = extern struct {
    banks: [soc.sram.ra8_sram_bank_count]Ra8SramBankCfg = @splat(.{}),
    security: Ra8SramSecurityCfg = .{},
    apply_security: bool = false,
};

const Ra8SramStatus = extern struct {
    raw_esr: u16 = 0,
    one_bit_mask: u8 = 0,
    two_bit_mask: u8 = 0,
    addr_1bit: [soc.sram.ra8_sram_bank_count]usize = @splat(0),
    addr_2bit: [soc.sram.ra8_sram_bank_count]usize = @splat(0),
};

const Ra8SramBankInfo = extern struct {
    bank: u8 = 0,
    data_base: usize = 0,
    data_size: u32 = 0,
    ecc_base: usize = 0,
    ecc_size: u32 = 0,
};

const t_ecc_mode_bad: u8 = 0xFF;
const ra8_sram_test_bank_first: u8 = 0;
const ra8_sram_test_bank_one: u8 = 1;
const ra8_sram_test_bank_mid: u8 = 2;
const ra8_sram_test_bank_last: u8 = 3;
const ra8_sram_test_bank_bad: u8 = 4;
const ra8_sram_test_sabar_off: u32 = 0x10000;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
}

fn makeDefaultCfg() Ra8SramConfig {
    var cfg: Ra8SramConfig = .{};
    for (0..soc.sram.ra8_sram_bank_count) |i| {
        cfg.banks[i].ecc_mode = ra8_sram_ecc_disabled;
        cfg.banks[i].on_error = ra8_sram_on_error_interrupt;
        cfg.banks[i].enable_1bit_latch = false;
        cfg.banks[i].eccrgn = ra8_sram_region_off;
        cfg.banks[i].zero_init = false;
    }
    cfg.apply_security = false;
    return cfg;
}

test "sram init null cfg" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_sram_init(null));
}

test "sram init happy (all banks disabled)" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_init(&cfg));

    const regs = soc.sram.ra8_sram_regs();
    for (0..soc.sram.ra8_sram_bank_count) |bank| {
        try std.testing.expectEqual(@as(u8, 0), soc.sram.ra8_sram_cr_ptr(regs, @intCast(bank)).*);
        try std.testing.expectEqual(@as(u8, 0), soc.sram.ra8_sram_eccrgn_ptr(regs, @intCast(bank)).*);
    }
    try std.testing.expectEqual(@as(u8, 0), regs.*.SRAMWTSC);
}

test "sram init with ECC checking on bank 0" {
    prep();
    var cfg = makeDefaultCfg();
    cfg.banks[ra8_sram_test_bank_first].ecc_mode = ra8_sram_ecc_with_chk;
    cfg.banks[ra8_sram_test_bank_first].on_error = ra8_sram_on_error_interrupt;
    cfg.banks[ra8_sram_test_bank_first].enable_1bit_latch = true;
    cfg.banks[ra8_sram_test_bank_first].eccrgn = ra8_sram_region_512kb;
    cfg.banks[ra8_sram_test_bank_first].zero_init = true;

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_init(&cfg));

    const regs = soc.sram.ra8_sram_regs();
    const cr = soc.sram.ra8_sram_cr_ptr(regs, ra8_sram_test_bank_first).*;
    const expect: u8 = soc.sram.ra8_sram_eccmod_with_chk | soc.sram.ra8_sram_cr_mask_e1stsen;
    try std.testing.expectEqual(expect, cr);
    try std.testing.expectEqual(
        @as(u8, soc.sram.ra8_sram_eccrgn_512kb),
        soc.sram.ra8_sram_eccrgn_ptr(regs, ra8_sram_test_bank_first).*,
    );
    try std.testing.expectEqual(@as(u8, 0), soc.sram.ra8_sram_cr_ptr(regs, ra8_sram_test_bank_mid).*);
    try std.testing.expectEqual(@as(u16, soc.sram.ra8_sram_prcr_lock), regs.*.SRAMPRCR_S);
}

test "sram init invalid ecc_mode" {
    prep();
    var cfg = makeDefaultCfg();
    cfg.banks[ra8_sram_test_bank_first].ecc_mode = t_ecc_mode_bad;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_init(&cfg));
}

test "sram init bank3 cannot exceed 128 KB region" {
    prep();
    var cfg = makeDefaultCfg();
    cfg.banks[ra8_sram_test_bank_last].eccrgn = ra8_sram_region_256kb;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_init(&cfg));
}

test "sram init preserves the wait state cgc_init set" {
    prep();
    const regs = soc.sram.ra8_sram_regs();
    regs.*.SRAMWTSC = soc.sram.ra8_sram_wtsc_wten;

    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_init(&cfg));
    try std.testing.expectEqual(@as(u8, soc.sram.ra8_sram_wtsc_wten), regs.*.SRAMWTSC);
}

test "sram init applies SRAMSAR / SRAMESAR / SRAMSABARn" {
    prep();
    var cfg = makeDefaultCfg();
    cfg.apply_security = true;
    cfg.security.bank_ns[ra8_sram_test_bank_one] = true;
    cfg.security.wtsc_ns = true;
    cfg.security.ecc_region_ns = true;
    cfg.security.boundary_offset[ra8_sram_test_bank_first] = 0;
    cfg.security.boundary_offset[ra8_sram_test_bank_one] = ra8_sram_test_sabar_off;
    cfg.security.boundary_offset[ra8_sram_test_bank_mid] = 0;
    cfg.security.boundary_offset[ra8_sram_test_bank_last] = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_init(&cfg));

    const cpscu = soc.sram.ra8_sram_cpscu_regs();
    const expected_sar: u32 = soc.sram.ra8_sram_sar_bit_sa1 | soc.sram.ra8_sram_sar_bit_wtsa;
    try std.testing.expectEqual(expected_sar, cpscu.*.SRAMSAR);
    try std.testing.expectEqual(@as(u32, soc.sram.ra8_sram_esar_bit_esa), cpscu.*.SRAMESAR);
    try std.testing.expectEqual(ra8_sram_test_sabar_off, cpscu.*.SRAMSABAR[ra8_sram_test_bank_one]);
    try std.testing.expectEqual(@as(u16, soc.system.ra8_prcr_lock_all), soc.system.ra8_sys_prcr().*);
}

test "sram deinit clears SRAMCRn" {
    prep();
    var cfg = makeDefaultCfg();
    cfg.banks[ra8_sram_test_bank_first].ecc_mode = ra8_sram_ecc_no_check;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_deinit());

    const regs = soc.sram.ra8_sram_regs();
    for (0..soc.sram.ra8_sram_bank_count) |bank| {
        try std.testing.expectEqual(@as(u8, 0), soc.sram.ra8_sram_cr_ptr(regs, @intCast(bank)).*);
        try std.testing.expectEqual(@as(u8, 0), soc.sram.ra8_sram_eccrgn_ptr(regs, @intCast(bank)).*);
    }
    try std.testing.expectEqual(@as(u8, 0), regs.*.SRAMWTSC);
}

test "sram enter_stop / exit_stop ok" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_enter_stop(ra8_sram_test_bank_mid));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_exit_stop(ra8_sram_test_bank_mid));

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_enter_stop(ra8_sram_test_bank_bad));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_exit_stop(ra8_sram_test_bank_bad));
}
