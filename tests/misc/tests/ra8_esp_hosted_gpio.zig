// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_esp_hosted_gpio`.
//! Drives the esp-hosted side-band GPIO slots (`ra8_esp_hosted_gpio`) and
//! software edge detector (`ra8_esp_hosted_gpio_edge`) via an injected
//! `ra8_pin_interface_t` seam plus fake-MMAP PORT/PFS/ICU blocks.

const std = @import("std");
const c = @import("misc_esp_api");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");

const gpio_test_level_rows: usize = 8;
const gpio_test_bad_port: u8 = 15;
const gpio_test_bad_pin: u32 = 16;
const gpio_test_port_zero: u8 = 0;
const gpio_test_pin_three: u8 = 3;
const gpio_test_port_six: u8 = 6;
const gpio_test_pin_eleven: u8 = 11;
const gpio_test_bad_sense: u32 = 4;
const gpio_test_bad_mode: u32 = 7;
const gpio_test_bad_pull: u32 = 9;
const gpio_test_poll_ms: u16 = 5;
const gpio_test_level_low: u8 = 0;
const gpio_test_level_high: u8 = 1;
const gpio_test_unwired: u32 = 0xFFFFFFFF;

const MockLevel = struct {
    pin: c.Ra8PortPin = 0,
    level: u8 = 0,
    used: bool = false,
};

var levels: [gpio_test_level_rows]MockLevel = @splat(.{});
var read_fails: bool = false;
var handler_calls: u32 = 0;
var handler_arg: ?*anyopaque = null;
var input_inits: u32 = 0;
var last_pull: c.Ra8PinPull = c.k_ra8_pull_none;

fn portPtr(port: u8) ?*anyopaque {
    return @ptrFromInt(@as(usize, port));
}

fn hostedGpioPin(pin: c.Ra8PortPin) u32 {
    return @bitCast(c.RA8_ESP_HOSTED_GPIO_PIN(pin));
}

fn mockRow(pin: c.Ra8PortPin) ?*MockLevel {
    for (&levels) |*row| {
        if (row.used and row.pin == pin) return row;
    }
    for (&levels) |*row| {
        if (!row.used) {
            row.used = true;
            row.pin = pin;
            return row;
        }
    }
    return null;
}

fn mockOutputInit(ctx: ?*anyopaque, pin: c.Ra8PortPin, init_level: c.Ra8Level) callconv(.c) c.Ra8Err {
    _ = ctx;
    const row = mockRow(pin) orelse return c.k_ra8_err_no_mem;
    row.level = init_level;
    return c.k_ra8_ok;
}

fn mockWrite(ctx: ?*anyopaque, pin: c.Ra8PortPin, level: c.Ra8Level) callconv(.c) c.Ra8Err {
    return mockOutputInit(ctx, pin, level);
}

fn mockRead(ctx: ?*anyopaque, pin: c.Ra8PortPin, out_level: ?*c.Ra8Level) callconv(.c) c.Ra8Err {
    _ = ctx;
    if (read_fails or out_level == null) return c.k_ra8_err_hw_timeout;
    const row = mockRow(pin) orelse return c.k_ra8_err_no_mem;
    out_level.?.* = if (row.level != 0) c.k_ra8_level_high else c.k_ra8_level_low;
    return c.k_ra8_ok;
}

fn mockToggle(ctx: ?*anyopaque, pin: c.Ra8PortPin) callconv(.c) c.Ra8Err {
    _ = ctx;
    const row = mockRow(pin) orelse return c.k_ra8_err_no_mem;
    row.level = if (row.level != gpio_test_level_low) gpio_test_level_low else gpio_test_level_high;
    return c.k_ra8_ok;
}

fn mockInputInit(ctx: ?*anyopaque, pin: c.Ra8PortPin, pull: c.Ra8PinPull) callconv(.c) c.Ra8Err {
    _ = ctx;
    _ = mockRow(pin) orelse return c.k_ra8_err_no_mem;
    input_inits += 1;
    last_pull = pull;
    return c.k_ra8_ok;
}

fn mockRelease(ctx: ?*anyopaque, pin: c.Ra8PortPin) callconv(.c) c.Ra8Err {
    _ = ctx;
    for (&levels) |*row| {
        if (row.used and row.pin == pin) {
            row.used = false;
            return c.k_ra8_ok;
        }
    }
    return c.k_ra8_ok;
}

const mock_pin_if: c.Ra8PinInterface = .{
    .output_init = mockOutputInit,
    .input_init = mockInputInit,
    .write = mockWrite,
    .read = mockRead,
    .toggle = mockToggle,
    .release = mockRelease,
    .ctx = null,
};

fn countHandler(arg: ?*anyopaque) callconv(.c) void {
    handler_calls += 1;
    handler_arg = arg;
}

fn setLevel(pin: c.Ra8PortPin, level: u8) !void {
    const row = mockRow(pin) orelse return error.OutOfMockRows;
    row.level = level;
}

fn getLevel(pin: c.Ra8PortPin) !u8 {
    const row = mockRow(pin) orelse return error.OutOfMockRows;
    return row.level;
}

fn boundVtable() !c.HostedOsiFuncs {
    var funcs = std.mem.zeroes(c.HostedOsiFuncs);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_gpio_bind(&funcs));
    return funcs;
}

fn resetState() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = c.ra8_icu_init();
    _ = c.ra8_isr_init();
    c.ra8_reset_test_only_reset_state();
    levels = @splat(.{});
    read_fails = false;
    handler_calls = 0;
    handler_arg = null;
    input_inits = 0;
    last_pull = c.k_ra8_pull_none;
    c.priv_ra8_esp_hosted_gpio_set_pin_interface(&mock_pin_if);
}

test "esp_hosted gpio: port/pin decode round trip and rejections" {
    resetState();
    var pin: c.Ra8PortPin = c.k_ra8_pin_none;

    // Port 0 encodes as a null pointer, which is valid rather than absent.
    try std.testing.expect(c.priv_ra8_esp_hosted_gpio_decode_pin(
        portPtr(gpio_test_port_zero),
        gpio_test_pin_three,
        &pin,
    ));
    try std.testing.expectEqual(c.RA8_PIN(gpio_test_port_zero, gpio_test_pin_three), pin);

    const src = c.RA8_PIN(gpio_test_port_six, gpio_test_pin_eleven);
    try std.testing.expect(c.priv_ra8_esp_hosted_gpio_decode_pin(
        c.RA8_ESP_HOSTED_GPIO_PORT(src),
        hostedGpioPin(src),
        &pin,
    ));
    try std.testing.expectEqual(src, pin);

    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_decode_pin(
        portPtr(gpio_test_port_zero),
        gpio_test_unwired,
        &pin,
    ));
    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_decode_pin(
        portPtr(gpio_test_bad_port),
        gpio_test_pin_three,
        &pin,
    ));
    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_decode_pin(
        portPtr(gpio_test_port_zero),
        gpio_test_bad_pin,
        &pin,
    ));
    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_decode_pin(
        portPtr(gpio_test_port_zero),
        gpio_test_pin_three,
        null,
    ));
}

test "esp_hosted gpio: bind populates the eight GPIO rows" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_ra8_esp_hosted_gpio_bind(null));

    var funcs = std.mem.zeroes(c.HostedOsiFuncs);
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
    resetState();
    const f = try boundVtable();
    const pin = c.RA8_PIN(gpio_test_port_six, gpio_test_pin_eleven);
    const prt = c.RA8_ESP_HOSTED_GPIO_PORT(pin);
    const num = hostedGpioPin(pin);

    try std.testing.expectEqual(c.RET_OK, f._h_config_gpio.?(prt, num, c.H_GPIO_MODE_DEF_OUTPUT));
    try std.testing.expectEqual(@as(u8, c.H_RESET_VAL_INACTIVE), try getLevel(pin));

    try std.testing.expectEqual(c.RET_OK, f._h_config_gpio.?(prt, num, c.H_GPIO_MODE_DEF_INPUT));
    try std.testing.expectEqual(@as(u32, 1), input_inits);
    try std.testing.expectEqual(c.k_ra8_pull_none, last_pull);

    try std.testing.expectEqual(c.RET_INVALID, f._h_config_gpio.?(prt, num, gpio_test_bad_mode));
    try std.testing.expectEqual(
        c.RET_INVALID,
        f._h_config_gpio.?(prt, gpio_test_unwired, c.H_GPIO_MODE_DEF_INPUT),
    );
}

test "esp_hosted gpio: read returns the raw level, write drives it" {
    resetState();
    const f = try boundVtable();
    const pin = c.RA8_PIN(gpio_test_port_six, gpio_test_pin_eleven);
    const prt = c.RA8_ESP_HOSTED_GPIO_PORT(pin);
    const num = hostedGpioPin(pin);

    try setLevel(pin, c.H_DR_VAL_INACTIVE);
    try std.testing.expectEqual(c.H_DR_VAL_INACTIVE, f._h_read_gpio.?(prt, num));
    try setLevel(pin, c.H_DR_VAL_ACTIVE);
    try std.testing.expectEqual(c.H_DR_VAL_ACTIVE, f._h_read_gpio.?(prt, num));

    try std.testing.expect(f._h_read_gpio.?(prt, gpio_test_unwired) < 0);
    read_fails = true;
    try std.testing.expect(f._h_read_gpio.?(prt, num) < 0);
    read_fails = false;

    try std.testing.expectEqual(c.RET_OK, f._h_write_gpio.?(prt, num, c.H_RESET_VAL_ACTIVE));
    try std.testing.expectEqual(@as(u8, c.H_RESET_VAL_ACTIVE), try getLevel(pin));
    try std.testing.expectEqual(c.RET_OK, f._h_write_gpio.?(prt, num, c.H_RESET_VAL_INACTIVE));
    try std.testing.expectEqual(@as(u8, c.H_RESET_VAL_INACTIVE), try getLevel(pin));
    try std.testing.expectEqual(
        c.RET_INVALID,
        f._h_write_gpio.?(prt, gpio_test_unwired, c.H_RESET_VAL_INACTIVE),
    );
}

test "esp_hosted gpio: pull-up is real, pull-down is refused" {
    resetState();
    const f = try boundVtable();
    const pin = c.RA8_PIN(gpio_test_port_six, gpio_test_pin_eleven);
    const prt = c.RA8_ESP_HOSTED_GPIO_PORT(pin);
    const num = hostedGpioPin(pin);

    try std.testing.expect(f._h_pull_gpio.?(prt, num, c.H_GPIO_PULL_DOWN, c.H_ENABLE) != c.RET_OK);
    try std.testing.expectEqual(@as(u32, 0), input_inits);

    try std.testing.expectEqual(
        c.RET_INVALID,
        f._h_pull_gpio.?(prt, num, gpio_test_bad_pull, c.H_ENABLE),
    );
    try std.testing.expectEqual(c.RET_OK, f._h_pull_gpio.?(prt, num, c.H_GPIO_PULL_UP, c.H_ENABLE));
    try std.testing.expectEqual(@as(u32, 1), input_inits);
    try std.testing.expectEqual(c.k_ra8_pull_up, last_pull);

    try std.testing.expectEqual(c.RET_OK, f._h_pull_gpio.?(prt, num, c.H_GPIO_PULL_UP, c.H_DISABLE));
    try std.testing.expectEqual(@as(u32, 2), input_inits);
    try std.testing.expectEqual(c.k_ra8_pull_none, last_pull);

    try std.testing.expectEqual(
        c.RET_INVALID,
        f._h_pull_gpio.?(prt, gpio_test_unwired, c.H_GPIO_PULL_UP, c.H_ENABLE),
    );
}

test "esp_hosted gpio: hold refuses honestly, wakeup reason is real" {
    resetState();
    const f = try boundVtable();
    const pin = c.RA8_PIN(gpio_test_port_six, gpio_test_pin_eleven);
    const prt = c.RA8_ESP_HOSTED_GPIO_PORT(pin);
    const num = hostedGpioPin(pin);

    try std.testing.expect(f._h_hold_gpio.?(prt, num, c.H_ENABLE) != c.RET_OK);
    try std.testing.expectEqual(
        c.RET_INVALID,
        f._h_hold_gpio.?(prt, gpio_test_unwired, c.H_DISABLE),
    );

    try std.testing.expectEqual(c.HOSTED_WAKEUP_NORMAL_REBOOT, f._h_get_host_wakeup_or_reboot_reason.?());

    // HUM Ch 6.2.2 "RSTSR0" p 257-258
    soc.reset.ra8_reset_rstsr0().* = soc.reset.k_ra8_reset_rstsr0_dpsrstf_msk;
    c.ra8_reset_test_only_reset_state();
    try std.testing.expectEqual(c.HOSTED_WAKEUP_DEEP_SLEEP, f._h_get_host_wakeup_or_reboot_reason.?());
}

test "esp_hosted gpio: edge detection across every sense and pair" {
    resetState();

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
    try std.testing.expect(!c.priv_ra8_esp_hosted_gpio_edge_seen(0, 1, @intCast(gpio_test_bad_sense)));
}

test "esp_hosted gpio: a pin with an ICU channel takes the hardware path" {
    resetState();
    const f = try boundVtable();
    const pin: c.Ra8PortPin = c.k_ra8_esp_hosted_pin_handshake;
    const prt = c.RA8_ESP_HOSTED_GPIO_PORT(pin);
    const num = hostedGpioPin(pin);
    const spare: c.Ra8PortPin = c.k_ra8_esp_hosted_pin_data_ready;
    const spare_prt = c.RA8_ESP_HOSTED_GPIO_PORT(spare);
    const spare_num = hostedGpioPin(spare);

    try std.testing.expect(c.ra8_esp_hosted_pin_irq_num(pin) != c.k_ra8_esp_hosted_irq_none);
    try std.testing.expectEqual(
        c.RET_OK,
        f._h_config_gpio_as_interrupt.?(prt, num, c.H_DR_INTR_EDGE, countHandler, &levels[0]),
    );
    try std.testing.expectEqual(@as(u8, 0), c.priv_ra8_esp_hosted_gpio_edge_count());
    try std.testing.expect(fw_core.pin_validator.isClaimed(pin));

    try std.testing.expectEqual(
        c.RET_FAIL,
        f._h_config_gpio_as_interrupt.?(prt, num, c.H_DR_INTR_EDGE, countHandler, null),
    );
    try std.testing.expectEqual(c.RET_FAIL, f._h_teardown_gpio_interrupt.?(spare_prt, spare_num));

    try std.testing.expectEqual(c.RET_OK, f._h_teardown_gpio_interrupt.?(prt, num));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(pin));
    try std.testing.expectEqual(c.RET_FAIL, f._h_teardown_gpio_interrupt.?(prt, num));
}

test "esp_hosted gpio: interrupt configuration rejects bad arguments" {
    resetState();
    const f = try boundVtable();
    const pin: c.Ra8PortPin = c.k_ra8_esp_hosted_pin_data_ready;
    const prt = c.RA8_ESP_HOSTED_GPIO_PORT(pin);
    const num = hostedGpioPin(pin);

    try std.testing.expectEqual(
        c.RET_INVALID,
        f._h_config_gpio_as_interrupt.?(
            prt,
            gpio_test_unwired,
            c.H_DR_INTR_EDGE,
            countHandler,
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
            gpio_test_bad_sense,
            countHandler,
            null,
        ),
    );
    try std.testing.expectEqual(c.RET_INVALID, f._h_teardown_gpio_interrupt.?(prt, gpio_test_unwired));
    try std.testing.expectEqual(@as(u8, 0), c.priv_ra8_esp_hosted_gpio_edge_count());
}

test "esp_hosted gpio: a pin with no ICU channel is sampled in software" {
    resetState();
    const f = try boundVtable();
    const pin: c.Ra8PortPin = c.k_ra8_esp_hosted_pin_data_ready;
    const prt = c.RA8_ESP_HOSTED_GPIO_PORT(pin);
    const num = hostedGpioPin(pin);

    try std.testing.expectEqual(c.k_ra8_esp_hosted_irq_none, c.ra8_esp_hosted_pin_irq_num(pin));
    try setLevel(pin, c.H_DR_VAL_INACTIVE);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.priv_ra8_esp_hosted_gpio_set_edge_poll_ms(gpio_test_poll_ms),
    );
    try std.testing.expectEqual(
        c.RET_OK,
        f._h_config_gpio_as_interrupt.?(prt, num, c.H_DR_INTR_EDGE, countHandler, &levels[1]),
    );
    try std.testing.expectEqual(@as(u8, 1), c.priv_ra8_esp_hosted_gpio_edge_count());

    c.priv_ra8_esp_hosted_gpio_edge_poll_once();
    try std.testing.expectEqual(@as(u32, 0), handler_calls);

    try setLevel(pin, c.H_HS_VAL_ACTIVE);
    c.priv_ra8_esp_hosted_gpio_edge_poll_once();
    try std.testing.expectEqual(@as(u32, 1), handler_calls);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&levels[1])), handler_arg);
    c.priv_ra8_esp_hosted_gpio_edge_poll_once();
    try std.testing.expectEqual(@as(u32, 1), handler_calls);

    try setLevel(pin, c.H_HS_VAL_INACTIVE);
    read_fails = true;
    c.priv_ra8_esp_hosted_gpio_edge_poll_once();
    try std.testing.expectEqual(@as(u32, 1), handler_calls);
    read_fails = false;

    try std.testing.expectEqual(c.RET_OK, f._h_teardown_gpio_interrupt.?(prt, num));
    try std.testing.expectEqual(@as(u8, 0), c.priv_ra8_esp_hosted_gpio_edge_count());
}

test "esp_hosted gpio: the polled table fills up and then refuses" {
    resetState();
    const sense: u8 = soc.icu.k_ra8_icu_irqmd_rising;

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.priv_ra8_esp_hosted_gpio_edge_register(c.RA8_PIN(c.k_ra8_port_4, c.k_ra8_pin_0), sense, null, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.priv_ra8_esp_hosted_gpio_edge_register(
            c.RA8_PIN(c.k_ra8_port_4, c.k_ra8_pin_0),
            @intCast(gpio_test_bad_sense),
            countHandler,
            null,
        ),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_esp_hosted_gpio_set_edge_poll_ms(0));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_gpio_set_edge_poll_ms(gpio_test_poll_ms));

    for (0..c.k_ra8_esp_hosted_gpio_row_max) |i| {
        const pin = c.RA8_PIN(c.k_ra8_port_4, @as(u8, @intCast(i)));
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.priv_ra8_esp_hosted_gpio_edge_register(pin, sense, countHandler, null),
        );
        try std.testing.expectEqual(
            c.k_ra8_err_exists,
            c.priv_ra8_esp_hosted_gpio_edge_register(pin, sense, countHandler, null),
        );
    }
    try std.testing.expectEqual(c.k_ra8_esp_hosted_gpio_row_max, c.priv_ra8_esp_hosted_gpio_edge_count());

    const overflow = c.RA8_PIN(c.k_ra8_port_4, c.k_ra8_esp_hosted_gpio_row_max);
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.priv_ra8_esp_hosted_gpio_edge_register(overflow, sense, countHandler, null),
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
    resetState();
    try std.testing.expectEqual(
        @as(?*const c.Ra8PinInterface, &mock_pin_if),
        c.priv_ra8_esp_hosted_gpio_pin_interface(),
    );
    c.priv_ra8_esp_hosted_gpio_set_pin_interface(null);
    const fallback = c.priv_ra8_esp_hosted_gpio_pin_interface();
    try std.testing.expect(fallback != @as(?*const c.Ra8PinInterface, &mock_pin_if));
    try std.testing.expect(fallback.*.read != null);
    c.priv_ra8_esp_hosted_gpio_set_pin_interface(&mock_pin_if);
}
