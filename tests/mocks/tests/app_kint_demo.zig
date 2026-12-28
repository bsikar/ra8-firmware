// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: KINT (IRQ pin) input demo bring-up.
//! Mirrors examples/ek_ra8d2/kint_demo/src/main bring-up flow.

const std = @import("std");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const defs = @import("mock_test_defs.zig");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");

const test_kint_app_irq_chan: u8 = 13;
const test_kint_app_irq_chan_bad: u8 = 33;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
}

fn makeCfg() defs.Ra8IcuIrqCfg {
    var cfg: defs.Ra8IcuIrqCfg = .{};
    cfg.sense = soc.icu.ra8_icu_irqmd_falling;
    cfg.filter_div = soc.icu.ra8_icu_fclksel_pclkb_64;
    cfg.filter_en = true;
    return cfg;
}

// Golden bring-up: icu_init + sw_init + configure_irq_pin.
test "kint_demo: arm SW1 falling-edge IRQ" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.direct.ra8_icu_init());
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_sw_init(defs.ra8_board_sw1));
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_icu_configure_irq_pin(test_kint_app_irq_chan, &cfg));
}

// NULL cfg rejected by ra8_icu_configure_irq_pin.
test "kint_demo: NULL cfg rejected" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.direct.ra8_icu_init());
    try std.testing.expectEqual(
        err.null_ptr,
        hal.abi.ra8_icu_configure_irq_pin(test_kint_app_irq_chan, null),
    );
}

// Out-of-range IRQ channel rejected.
test "kint_demo: bad IRQ chan rejected" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.direct.ra8_icu_init());
    const cfg = makeCfg();
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.abi.ra8_icu_configure_irq_pin(test_kint_app_irq_chan_bad, &cfg),
    );
}

// NULL out_pressed rejected by ra8_board_sw_read.
test "kint_demo: sw_read NULL rejected" {
    resetWorld();
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_sw_init(defs.ra8_board_sw1));
    try std.testing.expect(board.abi.ra8_board_sw_read(defs.ra8_board_sw1, null) != err.ok);
}
