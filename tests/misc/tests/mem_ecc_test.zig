// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_mem_ecc.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const soc = @import("soc_ra8");

const k_mecc_t_bank: u8 = 1;
const k_mecc_t_probe: u32 = 0x100;
const k_mecc_t_bank_bit: u8 = 0x02;

fn meccTestCfg() c.ra8_sram_config_t {
    var cfg = std.mem.zeroes(c.ra8_sram_config_t);
    cfg.banks[k_mecc_t_bank].ecc_mode = c.k_ra8_sram_ecc_with_chk;
    cfg.banks[k_mecc_t_bank].on_error = c.k_ra8_sram_on_error_interrupt;
    cfg.banks[k_mecc_t_bank].enable_1bit_latch = true;
    cfg.banks[k_mecc_t_bank].eccrgn = c.k_ra8_sram_region_128kb;
    cfg.banks[k_mecc_t_bank].zero_init = false;
    return cfg;
}

test "mem_ecc: 1-bit injection decodes as correctable" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    const cfg = meccTestCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_init(&cfg));

    const regs: *volatile soc.sram.r_sram_regs_t = @ptrCast(soc.sram.ra8_sram_regs());
    regs.SRAMESR = @intCast(soc.sram.k_ra8_sram_err_bank1_1bit);

    var caught: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_sram_self_test(k_mecc_t_bank, k_mecc_t_probe, false, &caught),
    );
    try std.testing.expect(caught);

    var st = std.mem.zeroes(c.ra8_sram_status_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_get_status(&st));
    try std.testing.expect((st.one_bit_mask & k_mecc_t_bank_bit) != 0);
    try std.testing.expect((st.two_bit_mask & k_mecc_t_bank_bit) == 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_clear_status(st.raw_esr));
}

test "mem_ecc: 2-bit injection decodes as uncorrectable" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    const cfg = meccTestCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_init(&cfg));

    const regs: *volatile soc.sram.r_sram_regs_t = @ptrCast(soc.sram.ra8_sram_regs());
    regs.SRAMESR = @intCast(soc.sram.k_ra8_sram_err_bank1_2bit);

    var caught: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_sram_self_test(k_mecc_t_bank, k_mecc_t_probe, true, &caught),
    );
    try std.testing.expect(caught);

    var st = std.mem.zeroes(c.ra8_sram_status_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_get_status(&st));
    try std.testing.expect((st.two_bit_mask & k_mecc_t_bank_bit) != 0);
    try std.testing.expect((st.one_bit_mask & k_mecc_t_bank_bit) == 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_clear_status(st.raw_esr));
}
