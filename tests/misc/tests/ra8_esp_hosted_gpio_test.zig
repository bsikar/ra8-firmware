// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_esp_hosted_gpio.c`.
//! Drives the esp-hosted side-band GPIO slots (`ra8_esp_hosted_gpio.c`) and
//! software edge detector (`ra8_esp_hosted_gpio_edge.c`) via an injected
//! `ra8_pin_interface_t` seam plus fake-MMAP PORT/PFS/ICU blocks.

const std = @import("std");
const c = @import("misc_part2_esp_compat");
const fw_core = @import("fw_core");
const soc = @import("soc_ra8");

const k_gpio_test_level_rows: usize = 8;
const k_gpio_test_bad_port: u8 = 15;
const k_gpio_test_bad_pin: u32 = 16;
const k_gpio_test_port_zero: u8 = 0;
const k_gpio_test_pin_three: u8 = 3;
const k_gpio_test_port_six: u8 = 6;
const k_gpio_test_pin_eleven: u8 = 11;
const k_gpio_test_bad_sense: u32 = 4;
const k_gpio_test_bad_mode: u32 = 7;
const k_gpio_test_bad_pull: u32 = 9;
const k_gpio_test_poll_ms: u16 = 5;
const k_gpio_test_level_low: u8 = 0;
const k_gpio_test_level_high: u8 = 1;
const k_gpio_test_unwired: u32 = 0xFFFFFFFF;

const MockLevel = struct {
    pin: c.ra8_port_pin_t = 0,
    level: u8 = 0,
    used: bool = false,
};

var s_levels: [k_gpio_test_level_rows]MockLevel = @splat(.{});
var s_read_fails: bool = false;
var s_handler_calls: u32 = 0;
var s_handler_arg: ?*anyopaque = null;
var s_input_inits: u32 = 0;
var s_last_pull: c.ra8_pin_pull_t = c.k_ra8_pull_none;

fn portPtr(port: u8) ?*anyopaque {
    return @ptrFromInt(@as(usize, port));
}

fn hostedGpioPin(pin: c.ra8_port_pin_t) u32 {
    return @bitCast(c.RA8_ESP_HOSTED_GPIO_PIN(pin));
}

fn internalMockRow(pin: c.ra8_port_pin_t) ?*MockLevel {
    for (&s_levels) |*row| {
        if (row.used and row.pin == pin) return row;
    }
    for (&s_levels) |*row| {
        if (!row.used) {
            row.used = true;
            row.pin = pin;
            return row;
        }
    }
    return null;
}

fn internalMockOutputInit(ctx: ?*anyopaque, pin: c.ra8_port_pin_t, init_level: c.ra8_level_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    const row = internalMockRow(pin) orelse return c.k_ra8_err_no_mem;
    row.level = init_level;
    return c.k_ra8_ok;
}

fn internalMockWrite(ctx: ?*anyopaque, pin: c.ra8_port_pin_t, level: c.ra8_level_t) callconv(.c) c.ra8_err_t {
    return internalMockOutputInit(ctx, pin, level);
}

fn internalMockRead(ctx: ?*anyopaque, pin: c.ra8_port_pin_t, out_level: [*c]c.ra8_level_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    if (s_read_fails or out_level == null) return c.k_ra8_err_hw_timeout;
    const row = internalMockRow(pin) orelse return c.k_ra8_err_no_mem;
    out_level.* = if (row.level != 0) c.k_ra8_level_high else c.k_ra8_level_low;
    return c.k_ra8_ok;
}

fn internalMockToggle(ctx: ?*anyopaque, pin: c.ra8_port_pin_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    const row = internalMockRow(pin) orelse return c.k_ra8_err_no_mem;
    row.level = if (row.level != k_gpio_test_level_low) k_gpio_test_level_low else k_gpio_test_level_high;
    return c.k_ra8_ok;
}

fn internalMockInputInit(ctx: ?*anyopaque, pin: c.ra8_port_pin_t, pull: c.ra8_pin_pull_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = internalMockRow(pin) orelse return c.k_ra8_err_no_mem;
    s_input_inits += 1;
    s_last_pull = pull;
    return c.k_ra8_ok;
}

fn internalMockRelease(ctx: ?*anyopaque, pin: c.ra8_port_pin_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    for (&s_levels) |*row| {
        if (row.used and row.pin == pin) {
            row.used = false;
            return c.k_ra8_ok;
        }
    }
    return c.k_ra8_ok;
}

const s_mock_pin_if: c.ra8_pin_interface_t = .{
    .output_init = internalMockOutputInit,
    .input_init = internalMockInputInit,
    .write = internalMockWrite,
    .read = internalMockRead,
    .toggle = internalMockToggle,
    .release = internalMockRelease,
    .ctx = null,
};

fn internalCountHandler(arg: ?*anyopaque) callconv(.c) void {
    s_handler_calls += 1;
    s_handler_arg = arg;
}

fn internalSetLevel(pin: c.ra8_port_pin_t, level: u8) !void {
    const row = internalMockRow(pin) orelse return error.OutOfMockRows;
    row.level = level;
}

fn internalGetLevel(pin: c.ra8_port_pin_t) !u8 {
    const row = internalMockRow(pin) orelse return error.OutOfMockRows;
    return row.level;
}

fn internalBoundVtable() !c.hosted_osi_funcs_t {
    var funcs = std.mem.zeroes(c.hosted_osi_funcs_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_gpio_bind(&funcs));
    return funcs;
}

fn internalResetState() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = c.ra8_icu_init();
    _ = c.ra8_isr_init();
    c.ra8_reset_test_only_reset_state();
    s_levels = @splat(.{});
    s_read_fails = false;
    s_handler_calls = 0;
    s_handler_arg = null;
    s_input_inits = 0;
    s_last_pull = c.k_ra8_pull_none;
    c.priv_ra8_esp_hosted_gpio_set_pin_interface(&s_mock_pin_if);
}

test "esp_hosted gpio: port/pin decode round trip and rejections" {
    internalResetState();
    var pin: c.ra8_port_pin_t = c.k_ra8_pin_none;

    // Port 0 encodes as a null pointer, which is valid rather than absent.
    try std.testing.expect(c.priv_ra8_esp_hosted_gpio_decode_pin(
        portPtr(k_gpio_test_port_zero),
        k_gpio_test_pin_three,
        &pin,
    ));
    try std.testing.expectEqual(c.RA8_PIN(k_gpio_test_port_zero, k_gpio_test_pin_three), pin);

    const src = c.RA8_PIN(k_gpio_test_port_six, k_gpio_test_pin_eleven);
    try std.testing.expect(c.priv_ra8_esp_hosted_gpio_decode_pin(
        c.RA8_ESP_HOSTED_GPIO_PORT(src),
        hostedGpioPin(src),
        &pin,
    ));
    try std.testing.expectEqual(src, pin);

    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_decode_pin(
        portPtr(k_gpio_test_port_zero),
        k_gpio_test_unwired,
        &pin,
    ));
    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_decode_pin(
        portPtr(k_gpio_test_bad_port),
        k_gpio_test_pin_three,
        &pin,
    ));
    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_decode_pin(
        portPtr(k_gpio_test_port_zero),
        k_gpio_test_bad_pin,
        &pin,
    ));
    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_decode_pin(
        portPtr(k_gpio_test_port_zero),
        k_gpio_test_pin_three,
        null,
    ));
}

test "esp_hosted gpio: bind populates the eight GPIO rows" {
    internalResetState();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_ra8_esp_hosted_gpio_bind(null));

    var funcs = std.mem.zeroes(c.hosted_osi_funcs_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_gpio_bind(&funcs));
    try std.testing.expect(funcs._h_config_gpio != null);
    try std.testing.expect(funcs._h_config_gpio_as_interrupt != null);
    try std.testing.expect(funcs._h_teardown_gpio_interrupt != null);
    try std.testing.expect(funcs._h_read_gpio != null);
    try std.testing.expect(funcs._h_write_gpio != null);
    try std.testing.expect(funcs._h_pull_gpio != null);
    try std.testing.expect(funcs._h_hold_gpio != null);
    try std.testing.expect(funcs._h_get_host_wakeup_or_reboot_reason != null);
    try std.testing.expect(funcs._h_do_bus_transfer == null);
}

test "esp_hosted gpio: config_gpio directions and refusals" {
    internalResetState();
    const f = try internalBoundVtable();
    const pin = c.RA8_PIN(k_gpio_test_port_six, k_gpio_test_pin_eleven);
    const prt = c.RA8_ESP_HOSTED_GPIO_PORT(pin);
    const num = hostedGpioPin(pin);

    try std.testing.expectEqual(c.RET_OK, f._h_config_gpio.?(prt, num, c.H_GPIO_MODE_DEF_OUTPUT));
    try std.testing.expectEqual(@as(u8, c.H_RESET_VAL_INACTIVE), try internalGetLevel(pin));

    try std.testing.expectEqual(c.RET_OK, f._h_config_gpio.?(prt, num, c.H_GPIO_MODE_DEF_INPUT));
    try std.testing.expectEqual(@as(u32, 1), s_input_inits);
    try std.testing.expectEqual(c.k_ra8_pull_none, s_last_pull);

    try std.testing.expectEqual(c.RET_INVALID, f._h_config_gpio.?(prt, num, k_gpio_test_bad_mode));
    try std.testing.expectEqual(
        c.RET_INVALID,
        f._h_config_gpio.?(prt, k_gpio_test_unwired, c.H_GPIO_MODE_DEF_INPUT),
    );
}

test "esp_hosted gpio: read returns the raw level, write drives it" {
    internalResetState();
    const f = try internalBoundVtable();
    const pin = c.RA8_PIN(k_gpio_test_port_six, k_gpio_test_pin_eleven);
    const prt = c.RA8_ESP_HOSTED_GPIO_PORT(pin);
    const num = hostedGpioPin(pin);

    try internalSetLevel(pin, c.H_DR_VAL_INACTIVE);
    try std.testing.expectEqual(c.H_DR_VAL_INACTIVE, f._h_read_gpio.?(prt, num));
    try internalSetLevel(pin, c.H_DR_VAL_ACTIVE);
    try std.testing.expectEqual(c.H_DR_VAL_ACTIVE, f._h_read_gpio.?(prt, num));

    try std.testing.expect(f._h_read_gpio.?(prt, k_gpio_test_unwired) < 0);
    s_read_fails = true;
    try std.testing.expect(f._h_read_gpio.?(prt, num) < 0);
    s_read_fails = false;

    try std.testing.expectEqual(c.RET_OK, f._h_write_gpio.?(prt, num, c.H_RESET_VAL_ACTIVE));
    try std.testing.expectEqual(@as(u8, c.H_RESET_VAL_ACTIVE), try internalGetLevel(pin));
    try std.testing.expectEqual(c.RET_OK, f._h_write_gpio.?(prt, num, c.H_RESET_VAL_INACTIVE));
    try std.testing.expectEqual(@as(u8, c.H_RESET_VAL_INACTIVE), try internalGetLevel(pin));
    try std.testing.expectEqual(
        c.RET_INVALID,
        f._h_write_gpio.?(prt, k_gpio_test_unwired, c.H_RESET_VAL_INACTIVE),
    );
}

test "esp_hosted gpio: pull-up is real, pull-down is refused" {
    internalResetState();
    const f = try internalBoundVtable();
    const pin = c.RA8_PIN(k_gpio_test_port_six, k_gpio_test_pin_eleven);
    const prt = c.RA8_ESP_HOSTED_GPIO_PORT(pin);
    const num = hostedGpioPin(pin);

    try std.testing.expect(f._h_pull_gpio.?(prt, num, c.H_GPIO_PULL_DOWN, c.H_ENABLE) != c.RET_OK);
    try std.testing.expectEqual(@as(u32, 0), s_input_inits);

    try std.testing.expectEqual(
        c.RET_INVALID,
        f._h_pull_gpio.?(prt, num, k_gpio_test_bad_pull, c.H_ENABLE),
    );
    try std.testing.expectEqual(c.RET_OK, f._h_pull_gpio.?(prt, num, c.H_GPIO_PULL_UP, c.H_ENABLE));
    try std.testing.expectEqual(@as(u32, 1), s_input_inits);
    try std.testing.expectEqual(c.k_ra8_pull_up, s_last_pull);

    try std.testing.expectEqual(c.RET_OK, f._h_pull_gpio.?(prt, num, c.H_GPIO_PULL_UP, c.H_DISABLE));
    try std.testing.expectEqual(@as(u32, 2), s_input_inits);
    try std.testing.expectEqual(c.k_ra8_pull_none, s_last_pull);

    try std.testing.expectEqual(
        c.RET_INVALID,
        f._h_pull_gpio.?(prt, k_gpio_test_unwired, c.H_GPIO_PULL_UP, c.H_ENABLE),
    );
}

test "esp_hosted gpio: hold refuses honestly, wakeup reason is real" {
    internalResetState();
    const f = try internalBoundVtable();
    const pin = c.RA8_PIN(k_gpio_test_port_six, k_gpio_test_pin_eleven);
    const prt = c.RA8_ESP_HOSTED_GPIO_PORT(pin);
    const num = hostedGpioPin(pin);

    try std.testing.expect(f._h_hold_gpio.?(prt, num, c.H_ENABLE) != c.RET_OK);
    try std.testing.expectEqual(
        c.RET_INVALID,
        f._h_hold_gpio.?(prt, k_gpio_test_unwired, c.H_DISABLE),
    );

    try std.testing.expectEqual(c.HOSTED_WAKEUP_NORMAL_REBOOT, f._h_get_host_wakeup_or_reboot_reason.?());

    // HUM Ch 6.2.2 "RSTSR0" p 257-258
    soc.reset.ra8_reset_rstsr0().* = soc.reset.k_ra8_reset_rstsr0_dpsrstf_msk;
    c.ra8_reset_test_only_reset_state();
    try std.testing.expectEqual(c.HOSTED_WAKEUP_DEEP_SLEEP, f._h_get_host_wakeup_or_reboot_reason.?());
}

test "esp_hosted gpio: edge detection across every sense and pair" {
    internalResetState();

    // Falling: only 1 -> 0 counts.
    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_edge_seen(0, 0, soc.icu.k_ra8_icu_irqmd_falling));
    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_edge_seen(0, 1, soc.icu.k_ra8_icu_irqmd_falling));
    try std.testing.expect(c.priv_ra8_esp_hosted_gpio_edge_seen(1, 0, soc.icu.k_ra8_icu_irqmd_falling));
    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_edge_seen(1, 1, soc.icu.k_ra8_icu_irqmd_falling));

    // Rising: only 0 -> 1 counts.
    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_edge_seen(0, 0, soc.icu.k_ra8_icu_irqmd_rising));
    try std.testing.expect(c.priv_ra8_esp_hosted_gpio_edge_seen(0, 1, soc.icu.k_ra8_icu_irqmd_rising));
    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_edge_seen(1, 0, soc.icu.k_ra8_icu_irqmd_rising));
    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_edge_seen(1, 1, soc.icu.k_ra8_icu_irqmd_rising));

    // Both: any transition counts.
    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_edge_seen(0, 0, soc.icu.k_ra8_icu_irqmd_both));
    try std.testing.expect(c.priv_ra8_esp_hosted_gpio_edge_seen(0, 1, soc.icu.k_ra8_icu_irqmd_both));
    try std.testing.expect(c.priv_ra8_esp_hosted_gpio_edge_seen(1, 0, soc.icu.k_ra8_icu_irqmd_both));
    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_edge_seen(1, 1, soc.icu.k_ra8_icu_irqmd_both));

    // Low level: current sample alone decides.
    try std.testing.expect(c.priv_ra8_esp_hosted_gpio_edge_seen(0, 0, soc.icu.k_ra8_icu_irqmd_low));
    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_edge_seen(0, 1, soc.icu.k_ra8_icu_irqmd_low));
    try std.testing.expect(c.priv_ra8_esp_hosted_gpio_edge_seen(1, 0, soc.icu.k_ra8_icu_irqmd_low));
    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_edge_seen(1, 1, soc.icu.k_ra8_icu_irqmd_low));

    // Out-of-range sense reports no event.
    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_edge_seen(0, 1, @intCast(k_gpio_test_bad_sense)));
}

test "esp_hosted gpio: a pin with an ICU channel takes the hardware path" {
    internalResetState();
    const f = try internalBoundVtable();
    const pin: c.ra8_port_pin_t = c.k_ra8_esp_hosted_pin_handshake;
    const prt = c.RA8_ESP_HOSTED_GPIO_PORT(pin);
    const num = hostedGpioPin(pin);
    const spare: c.ra8_port_pin_t = c.k_ra8_esp_hosted_pin_data_ready;
    const spare_prt = c.RA8_ESP_HOSTED_GPIO_PORT(spare);
    const spare_num = hostedGpioPin(spare);

    try std.testing.expect(c.ra8_esp_hosted_pin_irq_num(pin) != c.k_ra8_esp_hosted_irq_none);
    try std.testing.expectEqual(
        c.RET_OK,
        f._h_config_gpio_as_interrupt.?(prt, num, c.H_DR_INTR_EDGE, internalCountHandler, &s_levels[0]),
    );
    try std.testing.expectEqual(@as(u8, 0), c.priv_ra8_esp_hosted_gpio_edge_count());
    try std.testing.expect(fw_core.pin_validator.isClaimed(pin));

    try std.testing.expectEqual(
        c.RET_FAIL,
        f._h_config_gpio_as_interrupt.?(prt, num, c.H_DR_INTR_EDGE, internalCountHandler, null),
    );
    try std.testing.expectEqual(c.RET_FAIL, f._h_teardown_gpio_interrupt.?(spare_prt, spare_num));

    try std.testing.expectEqual(c.RET_OK, f._h_teardown_gpio_interrupt.?(prt, num));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(pin));
    try std.testing.expectEqual(c.RET_FAIL, f._h_teardown_gpio_interrupt.?(prt, num));
}

test "esp_hosted gpio: interrupt configuration rejects bad arguments" {
    internalResetState();
    const f = try internalBoundVtable();
    const pin: c.ra8_port_pin_t = c.k_ra8_esp_hosted_pin_data_ready;
    const prt = c.RA8_ESP_HOSTED_GPIO_PORT(pin);
    const num = hostedGpioPin(pin);

    try std.testing.expectEqual(
        c.RET_INVALID,
        f._h_config_gpio_as_interrupt.?(
            prt,
            k_gpio_test_unwired,
            c.H_DR_INTR_EDGE,
            internalCountHandler,
            null,
        ),
    );
    try std.testing.expectEqual(
        c.RET_INVALID,
        f._h_config_gpio_as_interrupt.?(prt, num, c.H_DR_INTR_EDGE, null, null),
    );
    try std.testing.expectEqual(
        c.RET_INVALID,
        f._h_config_gpio_as_interrupt.?(
            prt,
            num,
            k_gpio_test_bad_sense,
            internalCountHandler,
            null,
        ),
    );
    try std.testing.expectEqual(c.RET_INVALID, f._h_teardown_gpio_interrupt.?(prt, k_gpio_test_unwired));
    try std.testing.expectEqual(@as(u8, 0), c.priv_ra8_esp_hosted_gpio_edge_count());
}

test "esp_hosted gpio: a pin with no ICU channel is sampled in software" {
    internalResetState();
    const f = try internalBoundVtable();
    const pin: c.ra8_port_pin_t = c.k_ra8_esp_hosted_pin_data_ready;
    const prt = c.RA8_ESP_HOSTED_GPIO_PORT(pin);
    const num = hostedGpioPin(pin);

    try std.testing.expectEqual(c.k_ra8_esp_hosted_irq_none, c.ra8_esp_hosted_pin_irq_num(pin));
    try internalSetLevel(pin, c.H_DR_VAL_INACTIVE);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.priv_ra8_esp_hosted_gpio_set_edge_poll_ms(k_gpio_test_poll_ms),
    );
    try std.testing.expectEqual(
        c.RET_OK,
        f._h_config_gpio_as_interrupt.?(prt, num, c.H_DR_INTR_EDGE, internalCountHandler, &s_levels[1]),
    );
    try std.testing.expectEqual(@as(u8, 1), c.priv_ra8_esp_hosted_gpio_edge_count());

    c.priv_ra8_esp_hosted_gpio_edge_poll_once();
    try std.testing.expectEqual(@as(u32, 0), s_handler_calls);

    try internalSetLevel(pin, c.H_HS_VAL_ACTIVE);
    c.priv_ra8_esp_hosted_gpio_edge_poll_once();
    try std.testing.expectEqual(@as(u32, 1), s_handler_calls);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&s_levels[1])), s_handler_arg);
    c.priv_ra8_esp_hosted_gpio_edge_poll_once();
    try std.testing.expectEqual(@as(u32, 1), s_handler_calls);

    try internalSetLevel(pin, c.H_HS_VAL_INACTIVE);
    s_read_fails = true;
    c.priv_ra8_esp_hosted_gpio_edge_poll_once();
    try std.testing.expectEqual(@as(u32, 1), s_handler_calls);
    s_read_fails = false;

    try std.testing.expectEqual(c.RET_OK, f._h_teardown_gpio_interrupt.?(prt, num));
    try std.testing.expectEqual(@as(u8, 0), c.priv_ra8_esp_hosted_gpio_edge_count());
}

test "esp_hosted gpio: the polled table fills up and then refuses" {
    internalResetState();
    const sense: u8 = soc.icu.k_ra8_icu_irqmd_rising;

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.priv_ra8_esp_hosted_gpio_edge_register(c.RA8_PIN(c.k_ra8_port_4, c.k_ra8_pin_0), sense, null, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.priv_ra8_esp_hosted_gpio_edge_register(
            c.RA8_PIN(c.k_ra8_port_4, c.k_ra8_pin_0),
            @intCast(k_gpio_test_bad_sense),
            internalCountHandler,
            null,
        ),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_esp_hosted_gpio_set_edge_poll_ms(0));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_gpio_set_edge_poll_ms(k_gpio_test_poll_ms));

    for (0..c.k_ra8_esp_hosted_gpio_row_max) |i| {
        const pin = c.RA8_PIN(c.k_ra8_port_4, @as(u8, @intCast(i)));
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.priv_ra8_esp_hosted_gpio_edge_register(pin, sense, internalCountHandler, null),
        );
        try std.testing.expectEqual(
            c.k_ra8_err_exists,
            c.priv_ra8_esp_hosted_gpio_edge_register(pin, sense, internalCountHandler, null),
        );
    }
    try std.testing.expectEqual(c.k_ra8_esp_hosted_gpio_row_max, c.priv_ra8_esp_hosted_gpio_edge_count());

    const overflow = c.RA8_PIN(c.k_ra8_port_4, c.k_ra8_esp_hosted_gpio_row_max);
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.priv_ra8_esp_hosted_gpio_edge_register(overflow, sense, internalCountHandler, null),
    );

    try std.testing.expectEqual(c.k_ra8_err_not_found, c.priv_ra8_esp_hosted_gpio_edge_unregister(overflow));
    for (0..c.k_ra8_esp_hosted_gpio_row_max) |i| {
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.priv_ra8_esp_hosted_gpio_edge_unregister(c.RA8_PIN(c.k_ra8_port_4, @as(u8, @intCast(i)))),
        );
    }
    try std.testing.expectEqual(@as(u8, 0), c.priv_ra8_esp_hosted_gpio_edge_count());
}

test "esp_hosted gpio: the pin-driver seam falls back on the HAL" {
    internalResetState();
    try std.testing.expectEqual(
        @as([*c]const c.ra8_pin_interface_t, &s_mock_pin_if),
        c.priv_ra8_esp_hosted_gpio_pin_interface(),
    );
    c.priv_ra8_esp_hosted_gpio_set_pin_interface(null);
    const fallback = c.priv_ra8_esp_hosted_gpio_pin_interface();
    try std.testing.expect(fallback != null);
    try std.testing.expect(fallback != @as([*c]const c.ra8_pin_interface_t, &s_mock_pin_if));
    try std.testing.expect(fallback.*.read != null);
    c.priv_ra8_esp_hosted_gpio_set_pin_interface(&s_mock_pin_if);
}
