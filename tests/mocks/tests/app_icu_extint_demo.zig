// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: ICU external-interrupt-on-button demo.
//! Mirrors examples/ek_ra8d2/icu_extint_demo/src/main bring-up.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const defs = @import("mock_test_defs.zig");

const test_icu_extint_irq: u8 = 13;
const test_icu_extint_irq_oor: u8 = 99;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
}

fn makeCfg() defs.Ra8IcuIrqCfg {
    var cfg: defs.Ra8IcuIrqCfg = .{};
    cfg.sense = soc.icu.ra8_icu_irqmd_falling;
    cfg.filter_div = soc.icu.ra8_icu_fclksel_pclkb_64;
    cfg.filter_en = true;
    return cfg;
}

// Golden bring-up: init + configure IRQ13 + readback IRQCR.
test "icu_extint_demo: configure IRQ13 + readback" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.direct.ra8_icu_init());
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_icu_configure_irq_pin(test_icu_extint_irq, &cfg));
    var irqcr: u8 = 0;
    try std.testing.expectEqual(err.ok, hal.direct.ra8_icu_read_irqcr(test_icu_extint_irq, &irqcr));
}

// NULL cfg rejected by `ra8_icu_configure_irq_pin`.
test "icu_extint_demo: NULL cfg rejected" {
    resetWorld();
    _ = hal.direct.ra8_icu_init();
    try std.testing.expect(hal.abi.ra8_icu_configure_irq_pin(test_icu_extint_irq, null) != err.ok);
}

// Out-of-range IRQ number rejected.
test "icu_extint_demo: out-of-range IRQ rejected" {
    resetWorld();
    _ = hal.direct.ra8_icu_init();
    const cfg = makeCfg();
    try std.testing.expect(hal.abi.ra8_icu_configure_irq_pin(test_icu_extint_irq_oor, &cfg) != err.ok);
}

// NULL `out_val` rejected by `ra8_icu_read_irqcr`.
test "icu_extint_demo: NULL out_val rejected" {
    resetWorld();
    _ = hal.direct.ra8_icu_init();
    try std.testing.expect(hal.direct.ra8_icu_read_irqcr(test_icu_extint_irq, null) != err.ok);
}
