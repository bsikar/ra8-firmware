//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_icu (Interrupt Control Unit).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const icu_irqcr_all_bits: u8 = 0xFF;
const icu_probe_wupen0: u32 = 0xCAFEBABE;
const icu_probe_wupen1: u32 = 0xDEADBEEF;
const icu_nmisr_mixed: u32 = 0x1F007A;
const icu_nmier_all_sources: u32 = 0x1FFFFF;

test "ra8_icu_init: IRQCR + NMIER + WUPEN cleared" {
    mocks.ra8_fake_mmap_reset();

    soc.icu.ra8_icu_irqcr(0).?.* = icu_irqcr_all_bits;
    soc.icu.ra8_icu_irqcr(16).?.* = icu_irqcr_all_bits;
    soc.icu.ra8_icu_nmier().* = icu_nmier_all_sources;
    soc.icu.ra8_icu_wupen0().* = icu_probe_wupen0;
    soc.icu.ra8_icu_wupen1().* = icu_probe_wupen1;

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_icu_init());
    try std.testing.expectEqual(@as(u8, 0), soc.icu.ra8_icu_irqcr(0).?.*);
    try std.testing.expectEqual(@as(u8, 0), soc.icu.ra8_icu_irqcr(16).?.*);
    try std.testing.expectEqual(@as(u32, 0), soc.icu.ra8_icu_nmier().*);
    try std.testing.expectEqual(@as(u32, 0), soc.icu.ra8_icu_wupen0().*);
    try std.testing.expectEqual(@as(u32, 0), soc.icu.ra8_icu_wupen1().*);
}

test "ra8_icu_configure_irq_pin: rising-edge w/ filter" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.direct.ra8_icu_init();

    const cfg: ht.Ra8IcuIrqCfg = .{
        .sense = soc.icu.ra8_icu_irqmd_rising,
        .filter_div = soc.icu.ra8_icu_fclksel_pclkb_32,
        .filter_en = true,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_icu_configure_irq_pin(3, &cfg));

    var val: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_icu_read_irqcr(3, &val));
    try std.testing.expectEqual(@as(u8, (1 << 0) | (2 << 4) | (1 << 7)), val);
}

test "ra8_icu_configure_irq_pin: bad inputs rejected" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.direct.ra8_icu_init();

    const cfg: ht.Ra8IcuIrqCfg = .{
        .sense = soc.icu.ra8_icu_irqmd_falling,
        .filter_div = soc.icu.ra8_icu_fclksel_pclkb,
        .filter_en = false,
    };
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_icu_configure_irq_pin(0, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_icu_configure_irq_pin(33, &cfg));

    var val: u8 = 0;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_icu_read_irqcr(0, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_icu_read_irqcr(33, &val));
}

test "ra8_icu_configure_irq_pin: IRQCRb channel 20" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.direct.ra8_icu_init();

    const cfg: ht.Ra8IcuIrqCfg = .{
        .sense = soc.icu.ra8_icu_irqmd_both,
        .filter_div = soc.icu.ra8_icu_fclksel_pclkb_64,
        .filter_en = true,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_icu_configure_irq_pin(20, &cfg));

    var val: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_icu_read_irqcr(20, &val));
    try std.testing.expectEqual(@as(u8, (2 << 0) | (3 << 4) | (1 << 7)), val);
}

test "ra8_icu_nmi_enable / disable / clear" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.direct.ra8_icu_init();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_icu_nmi_enable(0x00105));
    try std.testing.expectEqual(@as(u32, 0x00105), soc.icu.ra8_icu_nmier().*);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_icu_nmi_enable(0x10010));
    try std.testing.expectEqual(@as(u32, 0x10115), soc.icu.ra8_icu_nmier().*);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_icu_nmi_disable(0x00004));
    try std.testing.expectEqual(@as(u32, 0x10111), soc.icu.ra8_icu_nmier().*);

    soc.icu.ra8_icu_nmisr().* = icu_nmisr_mixed;
    var status: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_icu_nmi_status(&status));
    try std.testing.expectEqual(@as(u32, 0x1F007A), status);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_icu_nmi_clear(0x1FFFFF));
    try std.testing.expectEqual(@as(u32, 0x1FFFFF), soc.icu.ra8_icu_nmiclr().*);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_icu_nmi_status(null));
}

test "ielsr IELS mask is 10 bits (FSP cross-check)" {
    try std.testing.expectEqual(@as(u32, 0x3FF), soc.icu.ra8_ielsr_iels_mask);
}
