// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: KINT (IRQ pin) input demo bring-up.
//! Mirrors examples/ek_ra8d2/kint_demo/src/main bring-up flow.

const std = @import("std");
const c = @import("mocks_part1_api");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");

const test_kint_app_irq_chan: u8 = 13;
const test_kint_app_irq_chan_bad: u8 = 33;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
}

fn makeCfg() c.Ra8IcuIrqCfg {
    var cfg: c.Ra8IcuIrqCfg = .{};
    cfg.sense = c.k_ra8_icu_irqmd_falling;
    cfg.filter_div = c.k_ra8_icu_fclksel_pclkb_64;
    cfg.filter_en = true;
    return cfg;
}

// Golden bring-up: icu_init + sw_init + configure_irq_pin.
test "kint_demo: arm SW1 falling-edge IRQ" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_icu_init());
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_sw_init(c.k_ra8_board_sw1));
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_icu_configure_irq_pin(test_kint_app_irq_chan, &cfg));
}

// NULL cfg rejected by ra8_icu_configure_irq_pin.
test "kint_demo: NULL cfg rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_icu_init());
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_icu_configure_irq_pin(test_kint_app_irq_chan, null),
    );
}

// Out-of-range IRQ channel rejected.
test "kint_demo: bad IRQ chan rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_icu_init());
    const cfg = makeCfg();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_icu_configure_irq_pin(test_kint_app_irq_chan_bad, &cfg),
    );
}

// NULL out_pressed rejected by ra8_board_sw_read.
test "kint_demo: sw_read NULL rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_sw_init(c.k_ra8_board_sw1));
    try std.testing.expect(c.ra8_board_sw_read(c.k_ra8_board_sw1, null) != c.k_ra8_ok);
}
