// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_board_ra8p1_cov.c`.

const std = @import("std");
const c = @import("misc_part1_ra8p1_compat");
const soc = @import("soc_ra8");

const k_fixture_baud: u32 = 115200;
const k_fixture_pclka_hz: u32 = 120000000;
const k_fixture_low_pclka: u32 = 8000000;
const k_fixture_read_cap: usize = 3;
const k_fixture_isr_slot: u16 = 7;
const k_fixture_unwritten_slot: u16 = 0xFFFF;
const k_fixture_context: usize = 0x5A;
const k_fixture_invalid_id: u8 = 99;

const Ra8p1Mock = struct {
    cgc_result: c.ra8_err_t = 0,
    cgc_hz: u32 = k_fixture_pclka_hz,
    gpio_output_result: c.ra8_err_t = 0,
    gpio_input_result: c.ra8_err_t = 0,
    gpio_write_result: c.ra8_err_t = 0,
    gpio_toggle_result: c.ra8_err_t = 0,
    gpio_read_result: c.ra8_err_t = 0,
    gpio_read_level: c.ra8_level_t = 0,
    icu_result: c.ra8_err_t = 0,
    isr_result: c.ra8_err_t = 0,
    pfs_fail_result: c.ra8_err_t = 0,
    pfs_fail_call: u32 = 0,
    sci_init_result: c.ra8_err_t = 0,
    sci_write_result: c.ra8_err_t = 0,
    sci_flush_result: c.ra8_err_t = 0,
    sci_getc_terminal: c.ra8_err_t = 0,
    sci_rx: [k_fixture_read_cap]u8 = @splat(0),
    sci_rx_count: usize = 0,
    sci_rx_index: usize = 0,
    last_pin: c.ra8_port_pin_t = 0,
    last_level: c.ra8_level_t = 0,
    last_pull: c.ra8_pin_pull_t = 0,
    icu_irq: u8 = 0,
    icu_cfg: c.ra8_icu_irq_cfg_t = std.mem.zeroes(c.ra8_icu_irq_cfg_t),
    isr_event: soc.elc.ra8_elc_event_t = 0,
    isr_handler: c.ra8_isr_handler_t = null,
    isr_ctx: ?*anyopaque = null,
    isr_priority: u8 = 0,
    pfs_calls: u32 = 0,
    pfs_pins: [2]c.ra8_port_pin_t = @splat(0),
    pfs_psels: [2]c.ra8_psel_t = @splat(0),
    pfs_owners: [2][*c]const u8 = @splat(null),
    sci_channel: u8 = 0,
    sci_cfg: c.ra8_sci_cfg_t = std.mem.zeroes(c.ra8_sci_cfg_t),
    sci_write_data: [*c]const u8 = null,
    sci_write_len: u32 = 0,
};

var s_mock: Ra8p1Mock = .{};

fn resetMock() void {
    s_mock = .{
        .cgc_result = c.k_ra8_ok,
        .cgc_hz = k_fixture_pclka_hz,
        .sci_getc_terminal = c.k_ra8_err_not_found,
    };
}

fn switchCallback(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
}

export fn __wrap_ra8_cgc_get_clock_hz(id: c.ra8_clock_id_t, out_hz: [*c]u32) callconv(.c) c.ra8_err_t {
    std.testing.expectEqual(c.k_ra8_clock_id_pclka, id) catch @panic("unexpected clock id");
    if (s_mock.cgc_result == c.k_ra8_ok) {
        out_hz[0] = s_mock.cgc_hz;
    }
    return s_mock.cgc_result;
}

export fn __wrap_ra8_gpio_output_init(pin: c.ra8_port_pin_t, level: c.ra8_level_t) callconv(.c) c.ra8_err_t {
    s_mock.last_pin = pin;
    s_mock.last_level = level;
    return s_mock.gpio_output_result;
}

export fn __wrap_ra8_gpio_input_init(pin: c.ra8_port_pin_t, pull: c.ra8_pin_pull_t) callconv(.c) c.ra8_err_t {
    s_mock.last_pin = pin;
    s_mock.last_pull = pull;
    return s_mock.gpio_input_result;
}

export fn __wrap_ra8_gpio_write(pin: c.ra8_port_pin_t, level: c.ra8_level_t) callconv(.c) c.ra8_err_t {
    s_mock.last_pin = pin;
    s_mock.last_level = level;
    return s_mock.gpio_write_result;
}

export fn __wrap_ra8_gpio_toggle(pin: c.ra8_port_pin_t) callconv(.c) c.ra8_err_t {
    s_mock.last_pin = pin;
    return s_mock.gpio_toggle_result;
}

export fn __wrap_ra8_gpio_read(pin: c.ra8_port_pin_t, out_level: [*c]c.ra8_level_t) callconv(.c) c.ra8_err_t {
    s_mock.last_pin = pin;
    if (s_mock.gpio_read_result == c.k_ra8_ok) {
        out_level[0] = s_mock.gpio_read_level;
    }
    return s_mock.gpio_read_result;
}

export fn __wrap_ra8_icu_configure_irq_pin(irq_num: u8, cfg: [*c]const c.ra8_icu_irq_cfg_t) callconv(.c) c.ra8_err_t {
    s_mock.icu_irq = irq_num;
    s_mock.icu_cfg = cfg[0];
    return s_mock.icu_result;
}

export fn __wrap_ra8_isr_register(
    event: soc.elc.ra8_elc_event_t,
    handler: c.ra8_isr_handler_t,
    ctx: ?*anyopaque,
    priority: u8,
    out_slot: [*c]u16,
) callconv(.c) c.ra8_err_t {
    s_mock.isr_event = event;
    s_mock.isr_handler = handler;
    s_mock.isr_ctx = ctx;
    s_mock.isr_priority = priority;
    if (s_mock.isr_result != c.k_ra8_ok) {
        return s_mock.isr_result;
    }
    if (out_slot != null) {
        out_slot[0] = k_fixture_isr_slot;
    }
    return s_mock.isr_result;
}

export fn __wrap_ra8_pfs_route_peripheral(
    pin: c.ra8_port_pin_t,
    psel: c.ra8_psel_t,
    owner: [*c]const u8,
) callconv(.c) c.ra8_err_t {
    if (s_mock.pfs_calls < 2) {
        s_mock.pfs_pins[s_mock.pfs_calls] = pin;
        s_mock.pfs_psels[s_mock.pfs_calls] = psel;
        s_mock.pfs_owners[s_mock.pfs_calls] = owner;
    }
    s_mock.pfs_calls += 1;
    return if (s_mock.pfs_fail_call == s_mock.pfs_calls) s_mock.pfs_fail_result else c.k_ra8_ok;
}

export fn __wrap_ra8_sci_init(channel: u8, cfg: [*c]const c.ra8_sci_cfg_t) callconv(.c) c.ra8_err_t {
    s_mock.sci_channel = channel;
    s_mock.sci_cfg = cfg[0];
    return s_mock.sci_init_result;
}

export fn __wrap_ra8_sci_write_polling(channel: u8, data: [*c]const u8, len: u32) callconv(.c) c.ra8_err_t {
    s_mock.sci_channel = channel;
    s_mock.sci_write_data = data;
    s_mock.sci_write_len = len;
    return s_mock.sci_write_result;
}

export fn __wrap_ra8_sci_getc_polling(channel: u8, out_byte: [*c]u8) callconv(.c) c.ra8_err_t {
    s_mock.sci_channel = channel;
    if (s_mock.sci_rx_index < s_mock.sci_rx_count) {
        out_byte[0] = s_mock.sci_rx[s_mock.sci_rx_index];
        s_mock.sci_rx_index += 1;
        return c.k_ra8_ok;
    }
    return s_mock.sci_getc_terminal;
}

export fn __wrap_ra8_sci_flush(channel: u8) callconv(.c) c.ra8_err_t {
    s_mock.sci_channel = channel;
    return s_mock.sci_flush_result;
}

fn wrapCase0() !void {
    resetMock();
    var data: u8 = 0x41;
    var len: usize = k_fixture_read_cap;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_uart_console_write(null, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_uart_console_write(null, 1));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8p1_test_board_uart_console_write(&data, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_uart_console_read(&data, 1, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_uart_console_read(null, 0, &len));
    try std.testing.expectEqual(@as(usize, 0), len);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_uart_console_read(null, 1, &len));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8p1_test_board_uart_console_read(&data, 1, &len));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8p1_test_board_uart_console_flush());
}

fn wrapCase1() !void {
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_get_info(null));
    var info = std.mem.zeroes(c.ra8_board_info_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_get_info(&info));
    try std.testing.expectEqualStrings("RA8P1 foundation board", std.mem.span(@as([*:0]const u8, info.name)));
    try std.testing.expectEqualStrings("R01UH1064EJ (chip HUM)", std.mem.span(@as([*:0]const u8, info.doc_rev)));
    try std.testing.expectEqualStrings("R7KA8P1KFLCAC", std.mem.span(@as([*:0]const u8, info.mcu)));

    var pin: c.ra8_port_pin_t = @intCast(c.k_ra8_pin_none);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_led_pin(c.k_ra8_board_led1, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_led_pin(k_fixture_invalid_id, &pin));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_led_pin(c.k_ra8_board_led1, &pin));
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_6, c.k_ra8_pin_0), pin);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_led_pin(c.k_ra8_board_led2, &pin));
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_3, c.k_ra8_pin_3), pin);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_led_pin(c.k_ra8_board_led3, &pin));
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_10, c.k_ra8_pin_7), pin);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_sw_pin(c.k_ra8_board_sw1, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_sw_pin(k_fixture_invalid_id, &pin));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_sw_pin(c.k_ra8_board_sw1, &pin));
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_0, c.k_ra8_pin_9), pin);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_sw_pin(c.k_ra8_board_sw2, &pin));
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_0, c.k_ra8_pin_8), pin);
}

fn wrapCase2() !void {
    resetMock();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_led_init(k_fixture_invalid_id));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_led_on(k_fixture_invalid_id));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_led_off(k_fixture_invalid_id));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_led_toggle(k_fixture_invalid_id));

    s_mock.gpio_output_result = c.k_ra8_err_gpio_conflict;
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, c.ra8p1_test_board_led_init(c.k_ra8_board_led1));
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_6, c.k_ra8_pin_0), s_mock.last_pin);
    try std.testing.expectEqual(c.k_ra8_level_low, s_mock.last_level);
    s_mock.gpio_output_result = c.k_ra8_ok;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_led_init(c.k_ra8_board_led2));

    s_mock.gpio_write_result = c.k_ra8_err_hw_unmapped;
    try std.testing.expectEqual(c.k_ra8_err_hw_unmapped, c.ra8p1_test_board_led_on(c.k_ra8_board_led3));
    try std.testing.expectEqual(c.k_ra8_level_high, s_mock.last_level);
    s_mock.gpio_write_result = c.k_ra8_ok;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_led_off(c.k_ra8_board_led3));
    try std.testing.expectEqual(c.k_ra8_level_low, s_mock.last_level);

    s_mock.gpio_toggle_result = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8p1_test_board_led_toggle(c.k_ra8_board_led2));
    s_mock.gpio_toggle_result = c.k_ra8_ok;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_led_toggle(c.k_ra8_board_led1));
}

fn wrapCase3() !void {
    resetMock();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_sw_init(k_fixture_invalid_id));
    s_mock.gpio_input_result = c.k_ra8_err_gpio_conflict;
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, c.ra8p1_test_board_sw_init(c.k_ra8_board_sw1));
    try std.testing.expectEqual(c.k_ra8_pull_up, s_mock.last_pull);
    s_mock.gpio_input_result = c.k_ra8_ok;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_sw_init(c.k_ra8_board_sw2));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_sw_read(c.k_ra8_board_sw1, null));
    var state: c.ra8_board_sw_state_t = c.k_ra8_board_sw_pressed;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_sw_read(k_fixture_invalid_id, &state));
    s_mock.gpio_read_result = c.k_ra8_err_hw_unmapped;
    try std.testing.expectEqual(c.k_ra8_err_hw_unmapped, c.ra8p1_test_board_sw_read(c.k_ra8_board_sw1, &state));
    s_mock.gpio_read_result = c.k_ra8_ok;
    s_mock.gpio_read_level = c.k_ra8_level_high;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_sw_read(c.k_ra8_board_sw1, &state));
    try std.testing.expectEqual(c.k_ra8_board_sw_released, state);
    s_mock.gpio_read_level = c.k_ra8_level_low;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_sw_read(c.k_ra8_board_sw2, &state));
    try std.testing.expectEqual(c.k_ra8_board_sw_pressed, state);
}

fn wrapCase4() !void {
    resetMock();
    const ctx: ?*anyopaque = @ptrFromInt(k_fixture_context);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_sw_attach_irq(c.k_ra8_board_sw1, null, ctx));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8p1_test_board_sw_attach_irq(k_fixture_invalid_id, &switchCallback, ctx),
    );
    s_mock.icu_result = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8p1_test_board_sw_attach_irq(c.k_ra8_board_sw1, &switchCallback, ctx),
    );
    s_mock.icu_result = c.k_ra8_ok;
    s_mock.isr_result = c.k_ra8_err_no_mem;
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ra8p1_test_board_sw_attach_irq(c.k_ra8_board_sw1, &switchCallback, ctx),
    );
    try std.testing.expectEqual(c.k_ra8_board_sw1_irq, s_mock.icu_irq);
    try std.testing.expectEqual(soc.elc.k_ra8_elc_event_icu_irq13, s_mock.isr_event);

    s_mock.isr_result = c.k_ra8_ok;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8p1_test_board_sw_attach_irq(c.k_ra8_board_sw2, &switchCallback, ctx),
    );
    try std.testing.expectEqual(c.k_ra8_board_sw2_irq, s_mock.icu_irq);
    try std.testing.expectEqual(soc.icu.k_ra8_icu_irqmd_falling, s_mock.icu_cfg.sense);
    try std.testing.expectEqual(soc.icu.k_ra8_icu_fclksel_pclkb, s_mock.icu_cfg.filter_div);
    try std.testing.expect(s_mock.icu_cfg.filter_en);
    try std.testing.expectEqual(soc.elc.k_ra8_elc_event_icu_irq12, s_mock.isr_event);
    try std.testing.expectEqual(@as(c.ra8_isr_handler_t, &switchCallback), s_mock.isr_handler);
    try std.testing.expectEqual(ctx, s_mock.isr_ctx);
    try std.testing.expectEqual(c.k_ra8_isr_prio_default, s_mock.isr_priority);
}

fn wrapCase5() !void {
    resetMock();
    const ctx: ?*anyopaque = @ptrFromInt(k_fixture_context);
    var slot: u16 = k_fixture_unwritten_slot;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        __wrap_ra8_isr_register(
            soc.elc.k_ra8_elc_event_icu_irq13,
            &switchCallback,
            ctx,
            c.k_ra8_isr_prio_default,
            &slot,
        ),
    );
    try std.testing.expectEqual(k_fixture_isr_slot, slot);

    s_mock.isr_result = c.k_ra8_err_no_mem;
    slot = k_fixture_unwritten_slot;
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        __wrap_ra8_isr_register(
            soc.elc.k_ra8_elc_event_icu_irq13,
            &switchCallback,
            ctx,
            c.k_ra8_isr_prio_default,
            &slot,
        ),
    );
    try std.testing.expectEqual(k_fixture_unwritten_slot, slot);

    resetMock();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        __wrap_ra8_isr_register(
            soc.elc.k_ra8_elc_event_icu_irq13,
            &switchCallback,
            ctx,
            c.k_ra8_isr_prio_default,
            null,
        ),
    );
}

fn wrapCase6() !void {
    resetMock();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_uart_console_init(0));
    s_mock.cgc_result = c.k_ra8_err_invalid_arg;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_uart_console_init(k_fixture_baud));
    resetMock();
    s_mock.cgc_hz = k_fixture_low_pclka;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8p1_test_board_uart_console_init(k_fixture_baud));

    resetMock();
    s_mock.pfs_fail_call = 1;
    s_mock.pfs_fail_result = c.k_ra8_err_gpio_conflict;
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, c.ra8p1_test_board_uart_console_init(k_fixture_baud));
    resetMock();
    s_mock.pfs_fail_call = 2;
    s_mock.pfs_fail_result = c.k_ra8_err_gpio_conflict;
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, c.ra8p1_test_board_uart_console_init(k_fixture_baud));
    try std.testing.expectEqual(@as(u32, 2), s_mock.pfs_calls);

    resetMock();
    s_mock.sci_init_result = c.k_ra8_err_hw_init_failed;
    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, c.ra8p1_test_board_uart_console_init(k_fixture_baud));
}

fn wrapCase7() !void {
    resetMock();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_uart_console_init(k_fixture_baud));
    try std.testing.expectEqual(@as(u32, 2), s_mock.pfs_calls);
    try std.testing.expectEqual(@as(c.ra8_port_pin_t, @intCast(c.k_ra8_board_uart_console_pin_txd)), s_mock.pfs_pins[0]);
    try std.testing.expectEqual(@as(c.ra8_port_pin_t, @intCast(c.k_ra8_board_uart_console_pin_rxd)), s_mock.pfs_pins[1]);
    try std.testing.expectEqual(c.k_ra8_psel_sci_async, s_mock.pfs_psels[0]);
    try std.testing.expectEqual(c.k_ra8_psel_sci_async, s_mock.pfs_psels[1]);
    try std.testing.expectEqualStrings("ra8_board.uart.console.txd", std.mem.span(@as([*:0]const u8, s_mock.pfs_owners[0])));
    try std.testing.expectEqualStrings("ra8_board.uart.console.rxd", std.mem.span(@as([*:0]const u8, s_mock.pfs_owners[1])));
    try std.testing.expectEqual(c.k_ra8_board_uart_console_sci_channel, s_mock.sci_channel);
    try std.testing.expectEqual(k_fixture_baud, s_mock.sci_cfg.baud);
    try std.testing.expectEqual(c.k_ra8_sci_data_8, s_mock.sci_cfg.data_bits);
    try std.testing.expectEqual(c.k_ra8_sci_parity_none, s_mock.sci_cfg.parity);
    try std.testing.expectEqual(c.k_ra8_sci_stop_1, s_mock.sci_cfg.stop_bits);
    try std.testing.expectEqual(k_fixture_pclka_hz, s_mock.sci_cfg.pclk_hz);
}

fn wrapCase8() !void {
    resetMock();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_uart_console_init(k_fixture_baud));
    const data = [_]u8{ 0x52, 0x41 };
    s_mock.sci_write_result = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8p1_test_board_uart_console_write(&data, data.len));
    try std.testing.expectEqual(@as([*c]const u8, &data), s_mock.sci_write_data);
    try std.testing.expectEqual(@as(u32, data.len), s_mock.sci_write_len);
    try std.testing.expectEqual(c.k_ra8_board_uart_console_sci_channel, s_mock.sci_channel);
    s_mock.sci_write_result = c.k_ra8_ok;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_uart_console_write(&data, data.len));

    s_mock.sci_flush_result = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8p1_test_board_uart_console_flush());
    s_mock.sci_flush_result = c.k_ra8_ok;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_uart_console_flush());
}

fn wrapCase9() !void {
    resetMock();
    var out: [k_fixture_read_cap]u8 = @splat(0);
    var out_len: usize = k_fixture_read_cap;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_uart_console_read(&out, out.len, &out_len));
    try std.testing.expectEqual(@as(usize, 0), out_len);

    resetMock();
    s_mock.sci_rx[0] = 0x31;
    s_mock.sci_rx[1] = 0x32;
    s_mock.sci_rx_count = 2;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_uart_console_read(&out, out.len, &out_len));
    try std.testing.expectEqual(@as(usize, 2), out_len);
    try std.testing.expectEqual(@as(u8, 0x31), out[0]);
    try std.testing.expectEqual(@as(u8, 0x32), out[1]);

    resetMock();
    s_mock.sci_rx[0] = 0x61;
    s_mock.sci_rx[1] = 0x62;
    s_mock.sci_rx[2] = 0x63;
    s_mock.sci_rx_count = k_fixture_read_cap;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_uart_console_read(&out, out.len, &out_len));
    try std.testing.expectEqual(k_fixture_read_cap, out_len);
    try std.testing.expectEqual(@as(u8, 0x63), out[2]);
}

fn wrapCase10() !void {
    try std.testing.expectEqual(@as(u32, c.k_ra8_cap_mram_bytes), @as(u32, c.k_ra8p1_board_cap_mram_bytes));
    try std.testing.expectEqual(@as(u32, c.k_ra8_cap_user_sram_bytes), @as(u32, c.k_ra8p1_board_cap_user_sram_bytes));
    try std.testing.expectEqual(@as(u32, c.k_ra8_cap_sram_island_bytes), @as(u32, c.k_ra8p1_board_cap_sram_island_bytes));
    try std.testing.expectEqual(@as(u32, c.k_ra8_cap_m85_itcm_bytes), @as(u32, c.k_ra8p1_board_cap_m85_itcm_bytes));
    try std.testing.expectEqual(@as(u32, c.k_ra8_cap_m85_dtcm_bytes), @as(u32, c.k_ra8p1_board_cap_m85_dtcm_bytes));
    try std.testing.expectEqual(@as(u32, c.k_ra8_cap_m85_icache_bytes), @as(u32, c.k_ra8p1_board_cap_m85_icache_bytes));
    try std.testing.expectEqual(@as(u32, c.k_ra8_cap_m85_dcache_bytes), @as(u32, c.k_ra8p1_board_cap_m85_dcache_bytes));
    try std.testing.expectEqual(@as(u32, c.k_ra8_cap_m33_ctcm_bytes), @as(u32, c.k_ra8p1_board_cap_m33_ctcm_bytes));
    try std.testing.expectEqual(@as(u32, c.k_ra8_cap_m33_stcm_bytes), @as(u32, c.k_ra8p1_board_cap_m33_stcm_bytes));
    try std.testing.expectEqual(@as(u32, c.k_ra8_cap_m33_ccache_bytes), @as(u32, c.k_ra8p1_board_cap_m33_ccache_bytes));
    try std.testing.expectEqual(@as(u32, c.k_ra8_cap_m33_scache_bytes), @as(u32, c.k_ra8p1_board_cap_m33_scache_bytes));

    try std.testing.expectEqual(@as(u32, c.k_ra8_mem_itcm_size), @as(u32, c.k_ra8p1_board_limit_m85_tcm_floor));
    try std.testing.expectEqual(@as(u32, c.k_ra8_mem_dtcm_size), @as(u32, c.k_ra8p1_board_limit_m85_tcm_floor));
    try std.testing.expect(@as(u32, c.k_ra8p1_board_limit_m85_tcm_floor) <= @as(u32, c.k_ra8p1_board_cap_m85_itcm_bytes));
    try std.testing.expect(@as(u32, c.k_ra8p1_board_limit_m85_tcm_floor) <= @as(u32, c.k_ra8p1_board_cap_m85_dtcm_bytes));

    const user_sram: u32 = @as(u32, c.k_ra8p1_board_limit_sram0_bytes) +
        @as(u32, c.k_ra8p1_board_limit_noinit_bytes) +
        @as(u32, c.k_ra8p1_board_limit_ns_sram_bytes);
    try std.testing.expectEqual(@as(u32, c.k_ra8p1_board_cap_user_sram_bytes), user_sram);
    try std.testing.expectEqual(
        @as(u32, c.k_ra8p1_board_cap_sram_island_bytes),
        user_sram +
            @as(u32, c.k_ra8p1_board_cap_m85_itcm_bytes) +
            @as(u32, c.k_ra8p1_board_cap_m85_dtcm_bytes) +
            @as(u32, c.k_ra8p1_board_cap_m33_ctcm_bytes) +
            @as(u32, c.k_ra8p1_board_cap_m33_stcm_bytes),
    );
    try std.testing.expect(@as(u32, c.k_ra8p1_board_limit_cpu1_mram_bytes) <= @as(u32, c.k_ra8p1_board_cap_mram_bytes));
    try std.testing.expect(@as(u32, c.k_ra8p1_board_limit_cpu1_sram_bytes) <= @as(u32, c.k_ra8p1_board_limit_ns_sram_bytes));
    try std.testing.expect(@as(u32, c.k_ra8p1_board_limit_sdram_bytes) > 0);
}

pub fn runAllTests() !void {
    try wrapCase0();
    try wrapCase1();
    try wrapCase2();
    try wrapCase3();
    try wrapCase4();
    try wrapCase5();
    try wrapCase6();
    try wrapCase7();
    try wrapCase8();
    try wrapCase9();
    try wrapCase10();
}

export fn main() callconv(.c) c_int {
    runAllTests() catch return 1;
    return 0;
}

test "run wrapped cases" {
    try runAllTests();
}
