//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for gpio.c (high-level PORT + PFS GPIO driver).

const std = @import("std");
const c = @import("hal_part1_compat");
const fw_core = @import("fw_core");

const k_gpio_poison_irqcr: u8 = 0xFF;

const k_ra8_gpio_test_pin_valid_low: c.ra8_port_pin_t = 0x0000;
const k_ra8_gpio_test_pin_valid_high: c.ra8_port_pin_t = 0x0E0F;
const k_ra8_gpio_test_pin_alt: c.ra8_port_pin_t = 0x0102;
const k_ra8_gpio_test_pin_bad_port: c.ra8_port_pin_t = 0x0F00;
const k_ra8_gpio_test_pin_bad_pin: c.ra8_port_pin_t = 0x0010;

const k_ra8_gpio_test_irq_num: u8 = 3;
const k_ra8_gpio_test_irq_bad_num: u8 = 16;
const k_ra8_gpio_test_irq_prio: u8 = 5;

var s_irq_fire_count: u32 = 0;
var s_last_irq_ctx: ?*anyopaque = null;

fn resetState() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
}

fn stubIrqHandler(ctx: ?*anyopaque) callconv(.c) void {
    s_irq_fire_count += 1;
    s_last_irq_ctx = ctx;
}

fn resetIrqState() void {
    resetState();
    s_irq_fire_count = 0;
    s_last_irq_ctx = null;
    _ = c.ra8_icu_init();
    _ = c.ra8_isr_init();
}

fn makeIrqCfg() c.ra8_gpio_irq_cfg_t {
    return .{
        .pull = c.k_ra8_pull_up,
        .sense = c.k_ra8_icu_irqmd_falling,
        .filter_div = c.k_ra8_icu_fclksel_pclkb,
        .filter_en = true,
        .priority = k_ra8_gpio_test_irq_prio,
    };
}

test "gpio output_init low" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpio_output_init(k_ra8_gpio_test_pin_valid_low, c.k_ra8_level_low));

    const pfs = c.ra8_pfs_pmn(c.k_ra8_port_0, c.k_ra8_pin_0);
    try std.testing.expect(pfs != null);
    try std.testing.expectEqual(@as(u32, c.k_ra8_pfs_mask_pdr), pfs.?.*);
    try std.testing.expect(fw_core.pin_validator.isClaimed(k_ra8_gpio_test_pin_valid_low));
}

test "gpio output_init high" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpio_output_init(k_ra8_gpio_test_pin_valid_high, c.k_ra8_level_high));

    const pfs = c.ra8_pfs_pmn(c.k_ra8_port_14, c.k_ra8_pin_15);
    try std.testing.expect(pfs != null);
    const expected: u32 = @as(u32, c.k_ra8_pfs_mask_pdr) | @as(u32, c.k_ra8_pfs_mask_podr);
    try std.testing.expectEqual(expected, pfs.?.*);
}

test "gpio output_init invalid port" {
    resetState();
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_port,
        c.ra8_gpio_output_init(k_ra8_gpio_test_pin_bad_port, c.k_ra8_level_low),
    );
}

test "gpio output_init invalid pin" {
    resetState();
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_pin,
        c.ra8_gpio_output_init(k_ra8_gpio_test_pin_bad_pin, c.k_ra8_level_low),
    );
}

test "gpio output_init conflict" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpio_output_init(k_ra8_gpio_test_pin_alt, c.k_ra8_level_low));
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_conflict,
        c.ra8_gpio_output_init(k_ra8_gpio_test_pin_alt, c.k_ra8_level_high),
    );
}

test "gpio input_init no pull" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpio_input_init(k_ra8_gpio_test_pin_valid_low, c.k_ra8_pull_none));

    const pfs = c.ra8_pfs_pmn(c.k_ra8_port_0, c.k_ra8_pin_0);
    try std.testing.expectEqual(@as(u32, 0), pfs.?.*);
}

test "gpio input_init pull up" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpio_input_init(k_ra8_gpio_test_pin_alt, c.k_ra8_pull_up));

    const pfs = c.ra8_pfs_pmn(c.k_ra8_port_1, c.k_ra8_pin_2);
    try std.testing.expectEqual(@as(u32, c.k_ra8_pfs_mask_pcr), pfs.?.*);
}

test "gpio input_init invalid port" {
    resetState();
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_port,
        c.ra8_gpio_input_init(k_ra8_gpio_test_pin_bad_port, c.k_ra8_pull_none),
    );
}

test "gpio input_init invalid pin" {
    resetState();
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_pin,
        c.ra8_gpio_input_init(k_ra8_gpio_test_pin_bad_pin, c.k_ra8_pull_none),
    );
}

test "gpio write high sets POSR" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpio_write(k_ra8_gpio_test_pin_alt, c.k_ra8_level_high));

    const port = c.ra8_port(c.k_ra8_port_1);
    try std.testing.expect(port != null);
    const expected: u32 = @as(u32, 1) << @intCast(c.k_ra8_pin_2);
    try std.testing.expectEqual(expected, port.?.*.PCNTR3);
}

test "gpio write low sets PORR" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpio_write(k_ra8_gpio_test_pin_alt, c.k_ra8_level_low));

    const port = c.ra8_port(c.k_ra8_port_1);
    const expected: u32 = (@as(u32, 1) << @intCast(c.k_ra8_pin_2)) << @intCast(c.k_ra8_pcntr_high_half_shift);
    try std.testing.expectEqual(expected, port.?.*.PCNTR3);
}

test "gpio write invalid port" {
    resetState();
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_port,
        c.ra8_gpio_write(k_ra8_gpio_test_pin_bad_port, c.k_ra8_level_low),
    );
}

test "gpio write invalid pin" {
    resetState();
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_pin,
        c.ra8_gpio_write(k_ra8_gpio_test_pin_bad_pin, c.k_ra8_level_low),
    );
}

test "gpio toggle when low -> high" {
    resetState();
    const reg = c.ra8_port(c.k_ra8_port_1);
    reg.?.*.PCNTR1 = 0;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpio_toggle(k_ra8_gpio_test_pin_alt));
    const expected: u32 = @as(u32, 1) << @intCast(c.k_ra8_pin_2);
    try std.testing.expectEqual(expected, reg.?.*.PCNTR3);
}

test "gpio toggle when high -> low" {
    resetState();
    const reg = c.ra8_port(c.k_ra8_port_1);
    reg.?.*.PCNTR1 = (@as(u32, 1) << @intCast(c.k_ra8_pin_2)) << @intCast(c.k_ra8_pcntr_high_half_shift);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpio_toggle(k_ra8_gpio_test_pin_alt));
    const expected: u32 = (@as(u32, 1) << @intCast(c.k_ra8_pin_2)) << @intCast(c.k_ra8_pcntr_high_half_shift);
    try std.testing.expectEqual(expected, reg.?.*.PCNTR3);
}

test "gpio toggle invalid port" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_err_gpio_invalid_port, c.ra8_gpio_toggle(k_ra8_gpio_test_pin_bad_port));
}

test "gpio toggle invalid pin" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_err_gpio_invalid_pin, c.ra8_gpio_toggle(k_ra8_gpio_test_pin_bad_pin));
}

test "gpio read both levels" {
    resetState();
    const reg = c.ra8_port(c.k_ra8_port_1);

    reg.?.*.PCNTR2 = @as(u32, 1) << @intCast(c.k_ra8_pin_2);
    var got_high: c.ra8_level_t = c.k_ra8_level_low;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpio_read(k_ra8_gpio_test_pin_alt, &got_high));
    try std.testing.expectEqual(c.k_ra8_level_high, got_high);

    reg.?.*.PCNTR2 = 0;
    var got_low: c.ra8_level_t = c.k_ra8_level_high;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpio_read(k_ra8_gpio_test_pin_alt, &got_low));
    try std.testing.expectEqual(c.k_ra8_level_low, got_low);
}

test "gpio read null out" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_gpio_read(k_ra8_gpio_test_pin_valid_low, null));
}

test "gpio read invalid port" {
    resetState();
    var got: c.ra8_level_t = c.k_ra8_level_low;
    try std.testing.expectEqual(c.k_ra8_err_gpio_invalid_port, c.ra8_gpio_read(k_ra8_gpio_test_pin_bad_port, &got));
}

test "gpio read invalid pin" {
    resetState();
    var got: c.ra8_level_t = c.k_ra8_level_low;
    try std.testing.expectEqual(c.k_ra8_err_gpio_invalid_pin, c.ra8_gpio_read(k_ra8_gpio_test_pin_bad_pin, &got));
}

test "gpio release pin" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpio_output_init(k_ra8_gpio_test_pin_alt, c.k_ra8_level_low));
    try std.testing.expect(fw_core.pin_validator.isClaimed(k_ra8_gpio_test_pin_alt));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpio_release(k_ra8_gpio_test_pin_alt));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(k_ra8_gpio_test_pin_alt));
}

test "pfs route peripheral happy" {
    resetState();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_pfs_route_peripheral(k_ra8_gpio_test_pin_alt, c.k_ra8_psel_sci_async, "TEST"),
    );

    const pfs = c.ra8_pfs_pmn(c.k_ra8_port_1, c.k_ra8_pin_2);
    const expected: u32 = @as(u32, c.k_ra8_pfs_mask_pmr) |
        (@as(u32, c.k_ra8_psel_sci_async) << @intCast(c.k_ra8_pfs_bit_psel0));
    try std.testing.expectEqual(expected, pfs.?.*);
}

test "pfs route peripheral null owner" {
    resetState();
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_pfs_route_peripheral(k_ra8_gpio_test_pin_alt, c.k_ra8_psel_sci_async, null),
    );
}

test "pfs route peripheral invalid port" {
    resetState();
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_port,
        c.ra8_pfs_route_peripheral(k_ra8_gpio_test_pin_bad_port, c.k_ra8_psel_sci_async, "TEST"),
    );
}

test "pfs route peripheral invalid pin" {
    resetState();
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_pin,
        c.ra8_pfs_route_peripheral(k_ra8_gpio_test_pin_bad_pin, c.k_ra8_psel_sci_async, "TEST"),
    );
}

test "pfs route peripheral conflict" {
    resetState();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_pfs_route_peripheral(k_ra8_gpio_test_pin_alt, c.k_ra8_psel_sci_async, "FIRST"),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_conflict,
        c.ra8_pfs_route_peripheral(k_ra8_gpio_test_pin_alt, c.k_ra8_psel_sci_async, "SECOND"),
    );
}

test "vtable output_init + write" {
    resetState();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.g_ra8_gpio_pin_interface.output_init.?(c.g_ra8_gpio_pin_interface.ctx, k_ra8_gpio_test_pin_alt, c.k_ra8_level_low),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.g_ra8_gpio_pin_interface.write.?(c.g_ra8_gpio_pin_interface.ctx, k_ra8_gpio_test_pin_alt, c.k_ra8_level_high),
    );
}

test "vtable read + toggle" {
    resetState();
    var got: c.ra8_level_t = c.k_ra8_level_low;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.g_ra8_gpio_pin_interface.read.?(c.g_ra8_gpio_pin_interface.ctx, k_ra8_gpio_test_pin_alt, &got),
    );
    try std.testing.expectEqual(c.k_ra8_level_low, got);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.g_ra8_gpio_pin_interface.toggle.?(c.g_ra8_gpio_pin_interface.ctx, k_ra8_gpio_test_pin_alt),
    );
}

test "gpio attach_irq happy" {
    resetIrqState();
    const cfg = makeIrqCfg();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gpio_attach_irq(k_ra8_gpio_test_pin_alt, k_ra8_gpio_test_irq_num, &cfg, stubIrqHandler, @ptrFromInt(0xC0DE)),
    );

    var irqcr: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_icu_read_irqcr(k_ra8_gpio_test_irq_num, &irqcr));
    try std.testing.expect(irqcr != 0);
    try std.testing.expect(fw_core.pin_validator.isClaimed(k_ra8_gpio_test_pin_alt));
}

test "gpio attach_irq null cfg" {
    resetIrqState();
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_gpio_attach_irq(k_ra8_gpio_test_pin_alt, k_ra8_gpio_test_irq_num, null, stubIrqHandler, null),
    );
}

test "gpio attach_irq null handler" {
    resetIrqState();
    const cfg = makeIrqCfg();
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_gpio_attach_irq(k_ra8_gpio_test_pin_alt, k_ra8_gpio_test_irq_num, &cfg, null, null),
    );
}

test "gpio attach_irq bad irq num" {
    resetIrqState();
    const cfg = makeIrqCfg();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_gpio_attach_irq(k_ra8_gpio_test_pin_alt, k_ra8_gpio_test_irq_bad_num, &cfg, stubIrqHandler, null),
    );
}

test "gpio attach_irq bad pin" {
    resetIrqState();
    const cfg = makeIrqCfg();
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_port,
        c.ra8_gpio_attach_irq(k_ra8_gpio_test_pin_bad_port, k_ra8_gpio_test_irq_num, &cfg, stubIrqHandler, null),
    );
}

test "gpio detach_irq happy" {
    resetIrqState();
    const cfg = makeIrqCfg();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gpio_attach_irq(k_ra8_gpio_test_pin_alt, k_ra8_gpio_test_irq_num, &cfg, stubIrqHandler, null),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpio_detach_irq(k_ra8_gpio_test_pin_alt, k_ra8_gpio_test_irq_num));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(k_ra8_gpio_test_pin_alt));

    var irqcr: u8 = k_gpio_poison_irqcr;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_icu_read_irqcr(k_ra8_gpio_test_irq_num, &irqcr));
    try std.testing.expectEqual(@as(u8, 0), irqcr);
}

test "gpio detach_irq bad irq num" {
    resetIrqState();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_gpio_detach_irq(k_ra8_gpio_test_pin_alt, k_ra8_gpio_test_irq_bad_num),
    );
}

test "gpio detach_irq not attached" {
    resetIrqState();
    try std.testing.expectEqual(
        c.k_ra8_err_not_found,
        c.ra8_gpio_detach_irq(k_ra8_gpio_test_pin_alt, k_ra8_gpio_test_irq_num),
    );
}
