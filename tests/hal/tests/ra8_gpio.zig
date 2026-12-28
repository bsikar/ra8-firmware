//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for gpio (high-level PORT + PFS GPIO driver).

const std = @import("std");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");
const fw_core = @import("fw_core");

const gpio_poison_irqcr: u8 = 0xFF;

const ra8_gpio_test_pin_valid_low: ht.Ra8PortPin = 0x0000;
const ra8_gpio_test_pin_valid_high: ht.Ra8PortPin = 0x0E0F;
const ra8_gpio_test_pin_alt: ht.Ra8PortPin = 0x0102;
const ra8_gpio_test_pin_bad_port: ht.Ra8PortPin = 0x0F00;
const ra8_gpio_test_pin_bad_pin: ht.Ra8PortPin = 0x0010;

const ra8_gpio_test_irq_num: u8 = 3;
const ra8_gpio_test_irq_bad_num: u8 = 16;
const ra8_gpio_test_irq_prio: u8 = 5;

var irq_fire_count: u32 = 0;
var last_irq_ctx: ?*anyopaque = null;

fn resetState() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
}

fn stubIrqHandler(ctx: ?*anyopaque) callconv(.c) void {
    irq_fire_count += 1;
    last_irq_ctx = ctx;
}

fn resetIrqState() void {
    resetState();
    irq_fire_count = 0;
    last_irq_ctx = null;
    _ = hal.direct.ra8_icu_init();
    _ = hal.abi.ra8_isr_init();
}

fn makeIrqCfg() ht.Ra8GpioIrqCfg {
    return .{
        .pull = ht.ra8_pull_up,
        .sense = soc.icu.ra8_icu_irqmd_falling,
        .filter_div = soc.icu.ra8_icu_fclksel_pclkb,
        .filter_en = true,
        .priority = ra8_gpio_test_irq_prio,
    };
}

test "gpio output_init low" {
    resetState();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpio_output_init(ra8_gpio_test_pin_valid_low, ht.ra8_level_low));

    const pfs = soc.pfs.ra8_pfs_pmn(ht.ra8_port_0, ht.ra8_pin_0);
    try std.testing.expect(pfs != null);
    try std.testing.expectEqual(@as(u32, soc.pfs.ra8_pfs_mask_pdr), pfs.?.*);
    try std.testing.expect(fw_core.pin_validator.isClaimed(ra8_gpio_test_pin_valid_low));
}

test "gpio output_init high" {
    resetState();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpio_output_init(ra8_gpio_test_pin_valid_high, ht.ra8_level_high));

    const pfs = soc.pfs.ra8_pfs_pmn(ht.ra8_port_14, ht.ra8_pin_15);
    try std.testing.expect(pfs != null);
    const expected: u32 = @as(u32, soc.pfs.ra8_pfs_mask_pdr) | @as(u32, soc.pfs.ra8_pfs_mask_podr);
    try std.testing.expectEqual(expected, pfs.?.*);
}

test "gpio output_init invalid port" {
    resetState();
    try std.testing.expectEqual(
        fw_core.err.gpio_invalid_port,
        hal.direct.ra8_gpio_output_init(ra8_gpio_test_pin_bad_port, ht.ra8_level_low),
    );
}

test "gpio output_init invalid pin" {
    resetState();
    try std.testing.expectEqual(
        fw_core.err.gpio_invalid_pin,
        hal.direct.ra8_gpio_output_init(ra8_gpio_test_pin_bad_pin, ht.ra8_level_low),
    );
}

test "gpio output_init conflict" {
    resetState();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpio_output_init(ra8_gpio_test_pin_alt, ht.ra8_level_low));
    try std.testing.expectEqual(
        fw_core.err.gpio_conflict,
        hal.direct.ra8_gpio_output_init(ra8_gpio_test_pin_alt, ht.ra8_level_high),
    );
}

test "gpio input_init no pull" {
    resetState();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpio_input_init(ra8_gpio_test_pin_valid_low, ht.ra8_pull_none));

    const pfs = soc.pfs.ra8_pfs_pmn(ht.ra8_port_0, ht.ra8_pin_0);
    try std.testing.expectEqual(@as(u32, 0), pfs.?.*);
}

test "gpio input_init pull up" {
    resetState();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpio_input_init(ra8_gpio_test_pin_alt, ht.ra8_pull_up));

    const pfs = soc.pfs.ra8_pfs_pmn(ht.ra8_port_1, ht.ra8_pin_2);
    try std.testing.expectEqual(@as(u32, soc.pfs.ra8_pfs_mask_pcr), pfs.?.*);
}

test "gpio input_init invalid port" {
    resetState();
    try std.testing.expectEqual(
        fw_core.err.gpio_invalid_port,
        hal.direct.ra8_gpio_input_init(ra8_gpio_test_pin_bad_port, ht.ra8_pull_none),
    );
}

test "gpio input_init invalid pin" {
    resetState();
    try std.testing.expectEqual(
        fw_core.err.gpio_invalid_pin,
        hal.direct.ra8_gpio_input_init(ra8_gpio_test_pin_bad_pin, ht.ra8_pull_none),
    );
}

test "gpio write high sets POSR" {
    resetState();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpio_write(ra8_gpio_test_pin_alt, ht.ra8_level_high));

    const port = soc.port.ra8_port(ht.ra8_port_1);
    try std.testing.expect(port != null);
    const expected: u32 = @as(u32, 1) << @intCast(ht.ra8_pin_2);
    try std.testing.expectEqual(expected, port.?.*.PCNTR3);
}

test "gpio write low sets PORR" {
    resetState();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpio_write(ra8_gpio_test_pin_alt, ht.ra8_level_low));

    const port = soc.port.ra8_port(ht.ra8_port_1);
    const expected: u32 = (@as(u32, 1) << @intCast(ht.ra8_pin_2)) << @intCast(soc.port.ra8_pcntr_high_half_shift);
    try std.testing.expectEqual(expected, port.?.*.PCNTR3);
}

test "gpio write invalid port" {
    resetState();
    try std.testing.expectEqual(
        fw_core.err.gpio_invalid_port,
        hal.direct.ra8_gpio_write(ra8_gpio_test_pin_bad_port, ht.ra8_level_low),
    );
}

test "gpio write invalid pin" {
    resetState();
    try std.testing.expectEqual(
        fw_core.err.gpio_invalid_pin,
        hal.direct.ra8_gpio_write(ra8_gpio_test_pin_bad_pin, ht.ra8_level_low),
    );
}

test "gpio toggle when low -> high" {
    resetState();
    const reg = soc.port.ra8_port(ht.ra8_port_1);
    reg.?.*.PCNTR1 = 0;

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpio_toggle(ra8_gpio_test_pin_alt));
    const expected: u32 = @as(u32, 1) << @intCast(ht.ra8_pin_2);
    try std.testing.expectEqual(expected, reg.?.*.PCNTR3);
}

test "gpio toggle when high -> low" {
    resetState();
    const reg = soc.port.ra8_port(ht.ra8_port_1);
    reg.?.*.PCNTR1 = (@as(u32, 1) << @intCast(ht.ra8_pin_2)) << @intCast(soc.port.ra8_pcntr_high_half_shift);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpio_toggle(ra8_gpio_test_pin_alt));
    const expected: u32 = (@as(u32, 1) << @intCast(ht.ra8_pin_2)) << @intCast(soc.port.ra8_pcntr_high_half_shift);
    try std.testing.expectEqual(expected, reg.?.*.PCNTR3);
}

test "gpio toggle invalid port" {
    resetState();
    try std.testing.expectEqual(fw_core.err.gpio_invalid_port, hal.direct.ra8_gpio_toggle(ra8_gpio_test_pin_bad_port));
}

test "gpio toggle invalid pin" {
    resetState();
    try std.testing.expectEqual(fw_core.err.gpio_invalid_pin, hal.direct.ra8_gpio_toggle(ra8_gpio_test_pin_bad_pin));
}

test "gpio read both levels" {
    resetState();
    const reg = soc.port.ra8_port(ht.ra8_port_1);

    reg.?.*.PCNTR2 = @as(u32, 1) << @intCast(ht.ra8_pin_2);
    var got_high: ht.Ra8Level = ht.ra8_level_low;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpio_read(ra8_gpio_test_pin_alt, &got_high));
    try std.testing.expectEqual(ht.ra8_level_high, got_high);

    reg.?.*.PCNTR2 = 0;
    var got_low: ht.Ra8Level = ht.ra8_level_high;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpio_read(ra8_gpio_test_pin_alt, &got_low));
    try std.testing.expectEqual(ht.ra8_level_low, got_low);
}

test "gpio read null out" {
    resetState();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_gpio_read(ra8_gpio_test_pin_valid_low, null));
}

test "gpio read invalid port" {
    resetState();
    var got: ht.Ra8Level = ht.ra8_level_low;
    try std.testing.expectEqual(fw_core.err.gpio_invalid_port, hal.direct.ra8_gpio_read(ra8_gpio_test_pin_bad_port, &got));
}

test "gpio read invalid pin" {
    resetState();
    var got: ht.Ra8Level = ht.ra8_level_low;
    try std.testing.expectEqual(fw_core.err.gpio_invalid_pin, hal.direct.ra8_gpio_read(ra8_gpio_test_pin_bad_pin, &got));
}

test "gpio release pin" {
    resetState();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpio_output_init(ra8_gpio_test_pin_alt, ht.ra8_level_low));
    try std.testing.expect(fw_core.pin_validator.isClaimed(ra8_gpio_test_pin_alt));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpio_release(ra8_gpio_test_pin_alt));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(ra8_gpio_test_pin_alt));
}

test "pfs route peripheral happy" {
    resetState();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pfs_route_peripheral(ra8_gpio_test_pin_alt, ht.ra8_psel_sci_async, "TEST"),
    );

    const pfs = soc.pfs.ra8_pfs_pmn(ht.ra8_port_1, ht.ra8_pin_2);
    const expected: u32 = @as(u32, soc.pfs.ra8_pfs_mask_pmr) |
        (@as(u32, ht.ra8_psel_sci_async) << @intCast(soc.pfs.ra8_pfs_bit_psel0));
    try std.testing.expectEqual(expected, pfs.?.*);
}

test "pfs route peripheral null owner" {
    resetState();
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_pfs_route_peripheral(ra8_gpio_test_pin_alt, ht.ra8_psel_sci_async, null),
    );
}

test "pfs route peripheral invalid port" {
    resetState();
    try std.testing.expectEqual(
        fw_core.err.gpio_invalid_port,
        hal.direct.ra8_pfs_route_peripheral(ra8_gpio_test_pin_bad_port, ht.ra8_psel_sci_async, "TEST"),
    );
}

test "pfs route peripheral invalid pin" {
    resetState();
    try std.testing.expectEqual(
        fw_core.err.gpio_invalid_pin,
        hal.direct.ra8_pfs_route_peripheral(ra8_gpio_test_pin_bad_pin, ht.ra8_psel_sci_async, "TEST"),
    );
}

test "pfs route peripheral conflict" {
    resetState();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pfs_route_peripheral(ra8_gpio_test_pin_alt, ht.ra8_psel_sci_async, "FIRST"),
    );
    try std.testing.expectEqual(
        fw_core.err.gpio_conflict,
        hal.direct.ra8_pfs_route_peripheral(ra8_gpio_test_pin_alt, ht.ra8_psel_sci_async, "SECOND"),
    );
}

test "vtable output_init + write" {
    resetState();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pin_interface_default().output_init(hal.direct.ra8_pin_interface_default().ctx, ra8_gpio_test_pin_alt, ht.ra8_level_low),
    );
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pin_interface_default().write(hal.direct.ra8_pin_interface_default().ctx, ra8_gpio_test_pin_alt, ht.ra8_level_high),
    );
}

test "vtable read + toggle" {
    resetState();
    var got: ht.Ra8Level = ht.ra8_level_low;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pin_interface_default().read(hal.direct.ra8_pin_interface_default().ctx, ra8_gpio_test_pin_alt, &got),
    );
    try std.testing.expectEqual(ht.ra8_level_low, got);
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pin_interface_default().toggle(hal.direct.ra8_pin_interface_default().ctx, ra8_gpio_test_pin_alt),
    );
}

test "gpio attach_irq happy" {
    resetIrqState();
    const cfg = makeIrqCfg();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_gpio_attach_irq(ra8_gpio_test_pin_alt, ra8_gpio_test_irq_num, &cfg, stubIrqHandler, @ptrFromInt(0xC0DE)),
    );

    var irqcr: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_icu_read_irqcr(ra8_gpio_test_irq_num, &irqcr));
    try std.testing.expect(irqcr != 0);
    try std.testing.expect(fw_core.pin_validator.isClaimed(ra8_gpio_test_pin_alt));
}

test "gpio attach_irq null cfg" {
    resetIrqState();
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_gpio_attach_irq(ra8_gpio_test_pin_alt, ra8_gpio_test_irq_num, null, stubIrqHandler, null),
    );
}

test "gpio attach_irq null handler" {
    resetIrqState();
    const cfg = makeIrqCfg();
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_gpio_attach_irq(ra8_gpio_test_pin_alt, ra8_gpio_test_irq_num, &cfg, null, null),
    );
}

test "gpio attach_irq bad irq num" {
    resetIrqState();
    const cfg = makeIrqCfg();
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_gpio_attach_irq(ra8_gpio_test_pin_alt, ra8_gpio_test_irq_bad_num, &cfg, stubIrqHandler, null),
    );
}

test "gpio attach_irq bad pin" {
    resetIrqState();
    const cfg = makeIrqCfg();
    try std.testing.expectEqual(
        fw_core.err.gpio_invalid_port,
        hal.direct.ra8_gpio_attach_irq(ra8_gpio_test_pin_bad_port, ra8_gpio_test_irq_num, &cfg, stubIrqHandler, null),
    );
}

test "gpio detach_irq happy" {
    resetIrqState();
    const cfg = makeIrqCfg();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_gpio_attach_irq(ra8_gpio_test_pin_alt, ra8_gpio_test_irq_num, &cfg, stubIrqHandler, null),
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpio_detach_irq(ra8_gpio_test_pin_alt, ra8_gpio_test_irq_num));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(ra8_gpio_test_pin_alt));

    var irqcr: u8 = gpio_poison_irqcr;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_icu_read_irqcr(ra8_gpio_test_irq_num, &irqcr));
    try std.testing.expectEqual(@as(u8, 0), irqcr);
}

test "gpio detach_irq bad irq num" {
    resetIrqState();
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_gpio_detach_irq(ra8_gpio_test_pin_alt, ra8_gpio_test_irq_bad_num),
    );
}

test "gpio detach_irq not attached" {
    resetIrqState();
    try std.testing.expectEqual(
        fw_core.err.not_found,
        hal.direct.ra8_gpio_detach_irq(ra8_gpio_test_pin_alt, ra8_gpio_test_irq_num),
    );
}
