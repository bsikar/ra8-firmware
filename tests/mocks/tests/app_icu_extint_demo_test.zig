// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: ICU external-interrupt-on-button demo.
//! Mirrors examples/ek_ra8d2/hw_validated/hil/icu_extint_demo/src/main.c bring-up.

const std = @import("std");
const c = @import("mocks_part1_compat");

const k_test_icu_extint_irq: u8 = 13;
const k_test_icu_extint_irq_oor: u8 = 99;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

fn makeCfg() c.ra8_icu_irq_cfg_t {
    var cfg = std.mem.zeroes(c.ra8_icu_irq_cfg_t);
    cfg.sense = c.k_ra8_icu_irqmd_falling;
    cfg.filter_div = c.k_ra8_icu_fclksel_pclkb_64;
    cfg.filter_en = true;
    return cfg;
}

// Golden bring-up: init + configure IRQ13 + readback IRQCR.
test "icu_extint_demo: configure IRQ13 + readback" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_icu_init());
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_icu_configure_irq_pin(k_test_icu_extint_irq, &cfg));
    var irqcr: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_icu_read_irqcr(k_test_icu_extint_irq, &irqcr));
}

// NULL cfg rejected by `ra8_icu_configure_irq_pin`.
test "icu_extint_demo: NULL cfg rejected" {
    resetWorld();
    _ = c.ra8_icu_init();
    try std.testing.expect(c.ra8_icu_configure_irq_pin(k_test_icu_extint_irq, null) != c.k_ra8_ok);
}

// Out-of-range IRQ number rejected.
test "icu_extint_demo: out-of-range IRQ rejected" {
    resetWorld();
    _ = c.ra8_icu_init();
    const cfg = makeCfg();
    try std.testing.expect(c.ra8_icu_configure_irq_pin(k_test_icu_extint_irq_oor, &cfg) != c.k_ra8_ok);
}

// NULL `out_val` rejected by `ra8_icu_read_irqcr`.
test "icu_extint_demo: NULL out_val rejected" {
    resetWorld();
    _ = c.ra8_icu_init();
    try std.testing.expect(c.ra8_icu_read_irqcr(k_test_icu_extint_irq, null) != c.k_ra8_ok);
}
