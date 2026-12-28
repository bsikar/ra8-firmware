// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `mem_ecc`.

const std = @import("std");
const err = @import("fw_core").err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");

const ra8_sram_ecc_with_chk: u8 = 2;
const ra8_sram_on_error_interrupt: u8 = 0;
const ra8_sram_region_128kb: u8 = 1;
const Ra8SramBankCfg = extern struct {
    ecc_mode: u8 = 0,
    on_error: u8 = 0,
    enable_1bit_latch: bool = false,
    eccrgn: u8 = 0,
    zero_init: bool = false,
};
const Ra8SramSecurityCfg = extern struct {
    bank_ns: [4]bool = @splat(false),
    wtsc_ns: bool = false,
    ecc_region_ns: bool = false,
    boundary_offset: [4]u32 = @splat(0),
};
const Ra8SramConfig = extern struct {
    banks: [4]Ra8SramBankCfg = @splat(.{}),
    security: Ra8SramSecurityCfg = .{},
    apply_security: bool = false,
};
const Ra8SramStatus = extern struct {
    raw_esr: u16 = 0,
    one_bit_mask: u8 = 0,
    two_bit_mask: u8 = 0,
    addr_1bit: [4]usize = @splat(0),
    addr_2bit: [4]usize = @splat(0),
};
const soc = @import("ra8_regs");

const mecc_t_bank: u8 = 1;
const mecc_t_probe: u32 = 0x100;
const mecc_t_bank_bit: u8 = 0x02;

fn meccTestCfg() Ra8SramConfig {
    var cfg: Ra8SramConfig = .{};
    cfg.banks[mecc_t_bank].ecc_mode = ra8_sram_ecc_with_chk;
    cfg.banks[mecc_t_bank].on_error = ra8_sram_on_error_interrupt;
    cfg.banks[mecc_t_bank].enable_1bit_latch = true;
    cfg.banks[mecc_t_bank].eccrgn = ra8_sram_region_128kb;
    cfg.banks[mecc_t_bank].zero_init = false;
    return cfg;
}

test "mem_ecc: 1-bit injection decodes as correctable" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    const cfg = meccTestCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_sram_init(&cfg));

    const regs: *volatile soc.sram.RSramRegs = @ptrCast(soc.sram.ra8_sram_regs());
    regs.SRAMESR = @intCast(soc.sram.ra8_sram_err_bank1_1bit);

    var caught: bool = false;
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_sram_self_test(mecc_t_bank, mecc_t_probe, false, &caught),
    );
    try std.testing.expect(caught);

    var st: Ra8SramStatus = .{};
    try std.testing.expectEqual(err.ok, hal.abi.ra8_sram_get_status(&st));
    try std.testing.expect((st.one_bit_mask & mecc_t_bank_bit) != 0);
    try std.testing.expect((st.two_bit_mask & mecc_t_bank_bit) == 0);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_sram_clear_status(st.raw_esr));
}

test "mem_ecc: 2-bit injection decodes as uncorrectable" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    const cfg = meccTestCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_sram_init(&cfg));

    const regs: *volatile soc.sram.RSramRegs = @ptrCast(soc.sram.ra8_sram_regs());
    regs.SRAMESR = @intCast(soc.sram.ra8_sram_err_bank1_2bit);

    var caught: bool = false;
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_sram_self_test(mecc_t_bank, mecc_t_probe, true, &caught),
    );
    try std.testing.expect(caught);

    var st: Ra8SramStatus = .{};
    try std.testing.expectEqual(err.ok, hal.abi.ra8_sram_get_status(&st));
    try std.testing.expect((st.two_bit_mask & mecc_t_bank_bit) != 0);
    try std.testing.expect((st.one_bit_mask & mecc_t_bank_bit) == 0);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_sram_clear_status(st.raw_esr));
}
