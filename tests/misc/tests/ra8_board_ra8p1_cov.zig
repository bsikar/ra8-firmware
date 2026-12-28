// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_board_ra8p1_cov`.

const std = @import("std");
const c = @import("misc_ra8p1_api");
const soc = @import("ra8_regs");

const fixture_baud: u32 = 115200;
const fixture_pclka_hz: u32 = 120000000;
const fixture_low_pclka: u32 = 8000000;
const fixture_read_cap: usize = 3;
const fixture_isr_slot: u16 = 7;
const fixture_unwritten_slot: u16 = 0xFFFF;
const fixture_context: usize = 0x5A;
const fixture_invalid_id: u8 = 99;

const Ra8p1Mock = struct {
    cgc_result: c.Ra8Err = 0,
    cgc_hz: u32 = fixture_pclka_hz,
    gpio_output_result: c.Ra8Err = 0,
    gpio_input_result: c.Ra8Err = 0,
    gpio_write_result: c.Ra8Err = 0,
    gpio_toggle_result: c.Ra8Err = 0,
    gpio_read_result: c.Ra8Err = 0,
    gpio_read_level: c.Ra8Level = 0,
    icu_result: c.Ra8Err = 0,
    isr_result: c.Ra8Err = 0,
    pfs_fail_result: c.Ra8Err = 0,
    pfs_fail_call: u32 = 0,
    sci_init_result: c.Ra8Err = 0,
    sci_write_result: c.Ra8Err = 0,
    sci_flush_result: c.Ra8Err = 0,
    sci_getc_terminal: c.Ra8Err = 0,
    sci_rx: [fixture_read_cap]u8 = @splat(0),
    sci_rx_count: usize = 0,
    sci_rx_index: usize = 0,
    last_pin: c.Ra8PortPin = 0,
    last_level: c.Ra8Level = 0,
    last_pull: c.Ra8PinPull = 0,
    icu_irq: u8 = 0,
    icu_cfg: c.Ra8IcuIrqCfg = .{},
    isr_event: soc.elc.ra8_elc_event_t = 0,
    isr_handler: c.Ra8IsrHandler = null,
    isr_ctx: ?*anyopaque = null,
    isr_priority: u8 = 0,
    pfs_calls: u32 = 0,
    pfs_pins: [2]c.Ra8PortPin = @splat(0),
    pfs_psels: [2]c.Ra8Psel = @splat(0),
    pfs_owners: [2]?[*:0]const u8 = @splat(null),
    sci_channel: u8 = 0,
    sci_cfg: c.Ra8SciCfg = .{},
    sci_write_data: ?[*]const u8 = null,
    sci_write_len: u32 = 0,
};

var mock: Ra8p1Mock = .{};

fn resetMock() void {
    mock = .{
        .cgc_result = c.k_ra8_ok,
        .cgc_hz = fixture_pclka_hz,
        .sci_getc_terminal = c.k_ra8_err_not_found,
    };
}

fn switchCallback(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
}

export fn __wrap_ra8_cgc_get_clock_hz(id: c.Ra8ClockId, out_hz: ?*u32) callconv(.c) c.Ra8Err {
    std.testing.expectEqual(c.k_ra8_clock_id_pclka, id) catch @panic("unexpected clock id");
    if (mock.cgc_result == c.k_ra8_ok) {
        out_hz.?.* = mock.cgc_hz;
    }
    return mock.cgc_result;
}

export fn __wrap_ra8_gpio_output_init(pin: c.Ra8PortPin, level: c.Ra8Level) callconv(.c) c.Ra8Err {
    mock.last_pin = pin;
    mock.last_level = level;
    return mock.gpio_output_result;
}

export fn __wrap_ra8_gpio_input_init(pin: c.Ra8PortPin, pull: c.Ra8PinPull) callconv(.c) c.Ra8Err {
    mock.last_pin = pin;
    mock.last_pull = pull;
    return mock.gpio_input_result;
}

export fn __wrap_ra8_gpio_write(pin: c.Ra8PortPin, level: c.Ra8Level) callconv(.c) c.Ra8Err {
    mock.last_pin = pin;
    mock.last_level = level;
    return mock.gpio_write_result;
}

export fn __wrap_ra8_gpio_toggle(pin: c.Ra8PortPin) callconv(.c) c.Ra8Err {
    mock.last_pin = pin;
    return mock.gpio_toggle_result;
}

export fn __wrap_ra8_gpio_read(pin: c.Ra8PortPin, out_level: ?*c.Ra8Level) callconv(.c) c.Ra8Err {
    mock.last_pin = pin;
    if (mock.gpio_read_result == c.k_ra8_ok) {
        out_level.?.* = mock.gpio_read_level;
    }
    return mock.gpio_read_result;
}

export fn __wrap_ra8_icu_configure_irq_pin(irq_num: u8, cfg: ?*const c.Ra8IcuIrqCfg) callconv(.c) c.Ra8Err {
    mock.icu_irq = irq_num;
    mock.icu_cfg = cfg.?.*;
    return mock.icu_result;
}

export fn __wrap_ra8_isr_register(
    event: soc.elc.ra8_elc_event_t,
    handler: c.Ra8IsrHandler,
    ctx: ?*anyopaque,
    priority: u8,
    out_slot: ?*u16,
) callconv(.c) c.Ra8Err {
    mock.isr_event = event;
    mock.isr_handler = handler;
    mock.isr_ctx = ctx;
    mock.isr_priority = priority;
    if (mock.isr_result != c.k_ra8_ok) {
        return mock.isr_result;
    }
    if (out_slot != null) {
        out_slot.?.* = fixture_isr_slot;
    }
    return mock.isr_result;
}

export fn __wrap_ra8_pfs_route_peripheral(
    pin: c.Ra8PortPin,
    psel: c.Ra8Psel,
    owner: ?[*:0]const u8,
) callconv(.c) c.Ra8Err {
    if (mock.pfs_calls < 2) {
        mock.pfs_pins[mock.pfs_calls] = pin;
        mock.pfs_psels[mock.pfs_calls] = psel;
        mock.pfs_owners[mock.pfs_calls] = owner;
    }
    mock.pfs_calls += 1;
    return if (mock.pfs_fail_call == mock.pfs_calls) mock.pfs_fail_result else c.k_ra8_ok;
}

export fn __wrap_ra8_sci_init(channel: u8, cfg: ?*const c.Ra8SciCfg) callconv(.c) c.Ra8Err {
    mock.sci_channel = channel;
    mock.sci_cfg = cfg.?.*;
    return mock.sci_init_result;
}

export fn __wrap_ra8_sci_write_polling(channel: u8, data: ?[*]const u8, len: u32) callconv(.c) c.Ra8Err {
    mock.sci_channel = channel;
    mock.sci_write_data = data;
    mock.sci_write_len = len;
    return mock.sci_write_result;
}

export fn __wrap_ra8_sci_getc_polling(channel: u8, out_byte: ?*u8) callconv(.c) c.Ra8Err {
    mock.sci_channel = channel;
    if (mock.sci_rx_index < mock.sci_rx_count) {
        out_byte.?.* = mock.sci_rx[mock.sci_rx_index];
        mock.sci_rx_index += 1;
        return c.k_ra8_ok;
    }
    return mock.sci_getc_terminal;
}

export fn __wrap_ra8_sci_flush(channel: u8) callconv(.c) c.Ra8Err {
    mock.sci_channel = channel;
    return mock.sci_flush_result;
}

fn wrapCase0() !void {
    resetMock();
    var data: u8 = 0x41;
    var len: usize = fixture_read_cap;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_uart_console_write(null, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_uart_console_write(null, 1));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8p1_test_board_uart_console_write(@ptrCast(&data), 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_uart_console_read(@ptrCast(&data), 1, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_uart_console_read(null, 0, &len));
    try std.testing.expectEqual(@as(usize, 0), len);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_uart_console_read(null, 1, &len));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8p1_test_board_uart_console_read(@ptrCast(&data), 1, &len));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8p1_test_board_uart_console_flush());
}

fn wrapCase1() !void {
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_get_info(null));
    var info: c.Ra8BoardInfo = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_get_info(&info));
    try std.testing.expectEqualStrings("RA8P1 foundation board", std.mem.sliceTo(info.name.?, 0));
    try std.testing.expectEqualStrings("R01UH1064EJ (chip HUM)", std.mem.sliceTo(info.doc_rev.?, 0));
    try std.testing.expectEqualStrings("R7KA8P1KFLCAC", std.mem.sliceTo(info.mcu.?, 0));

    var pin: c.Ra8PortPin = @intCast(c.k_ra8_pin_none);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_led_pin(c.k_ra8_board_led1, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_led_pin(fixture_invalid_id, &pin));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_led_pin(c.k_ra8_board_led1, &pin));
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_6, c.k_ra8_pin_0), pin);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_led_pin(c.k_ra8_board_led2, &pin));
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_3, c.k_ra8_pin_3), pin);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_led_pin(c.k_ra8_board_led3, &pin));
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_10, c.k_ra8_pin_7), pin);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_sw_pin(c.k_ra8_board_sw1, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_sw_pin(fixture_invalid_id, &pin));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_sw_pin(c.k_ra8_board_sw1, &pin));
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_0, c.k_ra8_pin_9), pin);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_sw_pin(c.k_ra8_board_sw2, &pin));
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_0, c.k_ra8_pin_8), pin);
}

fn wrapCase2() !void {
    resetMock();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_led_init(fixture_invalid_id));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_led_on(fixture_invalid_id));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_led_off(fixture_invalid_id));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_led_toggle(fixture_invalid_id));

    mock.gpio_output_result = c.k_ra8_err_gpio_conflict;
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, c.ra8p1_test_board_led_init(c.k_ra8_board_led1));
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_6, c.k_ra8_pin_0), mock.last_pin);
    try std.testing.expectEqual(c.k_ra8_level_low, mock.last_level);
    mock.gpio_output_result = c.k_ra8_ok;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_led_init(c.k_ra8_board_led2));

    mock.gpio_write_result = c.k_ra8_err_hw_unmapped;
    try std.testing.expectEqual(c.k_ra8_err_hw_unmapped, c.ra8p1_test_board_led_on(c.k_ra8_board_led3));
    try std.testing.expectEqual(c.k_ra8_level_high, mock.last_level);
    mock.gpio_write_result = c.k_ra8_ok;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_led_off(c.k_ra8_board_led3));
    try std.testing.expectEqual(c.k_ra8_level_low, mock.last_level);

    mock.gpio_toggle_result = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8p1_test_board_led_toggle(c.k_ra8_board_led2));
    mock.gpio_toggle_result = c.k_ra8_ok;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_led_toggle(c.k_ra8_board_led1));
}

fn wrapCase3() !void {
    resetMock();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_sw_init(fixture_invalid_id));
    mock.gpio_input_result = c.k_ra8_err_gpio_conflict;
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, c.ra8p1_test_board_sw_init(c.k_ra8_board_sw1));
    try std.testing.expectEqual(c.k_ra8_pull_up, mock.last_pull);
    mock.gpio_input_result = c.k_ra8_ok;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_sw_init(c.k_ra8_board_sw2));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_sw_read(c.k_ra8_board_sw1, null));
    var state: c.Ra8BoardSwState = c.k_ra8_board_sw_pressed;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_sw_read(fixture_invalid_id, &state));
    mock.gpio_read_result = c.k_ra8_err_hw_unmapped;
    try std.testing.expectEqual(c.k_ra8_err_hw_unmapped, c.ra8p1_test_board_sw_read(c.k_ra8_board_sw1, &state));
    mock.gpio_read_result = c.k_ra8_ok;
    mock.gpio_read_level = c.k_ra8_level_high;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_sw_read(c.k_ra8_board_sw1, &state));
    try std.testing.expectEqual(c.k_ra8_board_sw_released, state);
    mock.gpio_read_level = c.k_ra8_level_low;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_sw_read(c.k_ra8_board_sw2, &state));
    try std.testing.expectEqual(c.k_ra8_board_sw_pressed, state);
}

fn wrapCase4() !void {
    resetMock();
    const ctx: ?*anyopaque = @ptrFromInt(fixture_context);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_sw_attach_irq(c.k_ra8_board_sw1, null, ctx));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8p1_test_board_sw_attach_irq(fixture_invalid_id, &switchCallback, ctx),
    );
    mock.icu_result = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8p1_test_board_sw_attach_irq(c.k_ra8_board_sw1, &switchCallback, ctx),
    );
    mock.icu_result = c.k_ra8_ok;
    mock.isr_result = c.k_ra8_err_no_mem;
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ra8p1_test_board_sw_attach_irq(c.k_ra8_board_sw1, &switchCallback, ctx),
    );
    try std.testing.expectEqual(c.k_ra8_board_sw1_irq, mock.icu_irq);
    try std.testing.expectEqual(soc.elc.k_ra8_elc_event_icu_irq13, mock.isr_event);

    mock.isr_result = c.k_ra8_ok;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8p1_test_board_sw_attach_irq(c.k_ra8_board_sw2, &switchCallback, ctx),
    );
    try std.testing.expectEqual(c.k_ra8_board_sw2_irq, mock.icu_irq);
    try std.testing.expectEqual(soc.icu.k_ra8_icu_irqmd_falling, mock.icu_cfg.sense);
    try std.testing.expectEqual(soc.icu.k_ra8_icu_fclksel_pclkb, mock.icu_cfg.filter_div);
    try std.testing.expect(mock.icu_cfg.filter_en);
    try std.testing.expectEqual(soc.elc.k_ra8_elc_event_icu_irq12, mock.isr_event);
    try std.testing.expectEqual(@as(c.Ra8IsrHandler, &switchCallback), mock.isr_handler);
    try std.testing.expectEqual(ctx, mock.isr_ctx);
    try std.testing.expectEqual(c.k_ra8_isr_prio_default, mock.isr_priority);
}

fn wrapCase5() !void {
    resetMock();
    const ctx: ?*anyopaque = @ptrFromInt(fixture_context);
    var slot: u16 = fixture_unwritten_slot;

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
    try std.testing.expectEqual(fixture_isr_slot, slot);

    mock.isr_result = c.k_ra8_err_no_mem;
    slot = fixture_unwritten_slot;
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
    try std.testing.expectEqual(fixture_unwritten_slot, slot);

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
    mock.cgc_result = c.k_ra8_err_invalid_arg;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8p1_test_board_uart_console_init(fixture_baud));
    resetMock();
    mock.cgc_hz = fixture_low_pclka;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8p1_test_board_uart_console_init(fixture_baud));

    resetMock();
    mock.pfs_fail_call = 1;
    mock.pfs_fail_result = c.k_ra8_err_gpio_conflict;
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, c.ra8p1_test_board_uart_console_init(fixture_baud));
    resetMock();
    mock.pfs_fail_call = 2;
    mock.pfs_fail_result = c.k_ra8_err_gpio_conflict;
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, c.ra8p1_test_board_uart_console_init(fixture_baud));
    try std.testing.expectEqual(@as(u32, 2), mock.pfs_calls);

    resetMock();
    mock.sci_init_result = c.k_ra8_err_hw_init_failed;
    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, c.ra8p1_test_board_uart_console_init(fixture_baud));
}

fn wrapCase7() !void {
    resetMock();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_uart_console_init(fixture_baud));
    try std.testing.expectEqual(@as(u32, 2), mock.pfs_calls);
    try std.testing.expectEqual(@as(c.Ra8PortPin, @intCast(c.k_ra8_board_uart_console_pin_txd)), mock.pfs_pins[0]);
    try std.testing.expectEqual(@as(c.Ra8PortPin, @intCast(c.k_ra8_board_uart_console_pin_rxd)), mock.pfs_pins[1]);
    try std.testing.expectEqual(c.k_ra8_psel_sci_async, mock.pfs_psels[0]);
    try std.testing.expectEqual(c.k_ra8_psel_sci_async, mock.pfs_psels[1]);
    try std.testing.expectEqualStrings("ra8_board.uart.console.txd", std.mem.sliceTo(mock.pfs_owners[0].?, 0));
    try std.testing.expectEqualStrings("ra8_board.uart.console.rxd", std.mem.sliceTo(mock.pfs_owners[1].?, 0));
    try std.testing.expectEqual(c.k_ra8_board_uart_console_sci_channel, mock.sci_channel);
    try std.testing.expectEqual(fixture_baud, mock.sci_cfg.baud);
    try std.testing.expectEqual(c.k_ra8_sci_data_8, mock.sci_cfg.data_bits);
    try std.testing.expectEqual(c.k_ra8_sci_parity_none, mock.sci_cfg.parity);
    try std.testing.expectEqual(c.k_ra8_sci_stop_1, mock.sci_cfg.stop_bits);
    try std.testing.expectEqual(fixture_pclka_hz, mock.sci_cfg.pclk_hz);
}

fn wrapCase8() !void {
    resetMock();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_uart_console_init(fixture_baud));
    const data = [_]u8{ 0x52, 0x41 };
    mock.sci_write_result = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8p1_test_board_uart_console_write(&data, data.len));
    try std.testing.expectEqual(@as(?[*]const u8, &data), mock.sci_write_data);
    try std.testing.expectEqual(@as(u32, data.len), mock.sci_write_len);
    try std.testing.expectEqual(c.k_ra8_board_uart_console_sci_channel, mock.sci_channel);
    mock.sci_write_result = c.k_ra8_ok;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_uart_console_write(&data, data.len));

    mock.sci_flush_result = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8p1_test_board_uart_console_flush());
    mock.sci_flush_result = c.k_ra8_ok;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_uart_console_flush());
}

fn wrapCase9() !void {
    resetMock();
    var out: [fixture_read_cap]u8 = @splat(0);
    var out_len: usize = fixture_read_cap;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_uart_console_read(&out, out.len, &out_len));
    try std.testing.expectEqual(@as(usize, 0), out_len);

    resetMock();
    mock.sci_rx[0] = 0x31;
    mock.sci_rx[1] = 0x32;
    mock.sci_rx_count = 2;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_uart_console_read(&out, out.len, &out_len));
    try std.testing.expectEqual(@as(usize, 2), out_len);
    try std.testing.expectEqual(@as(u8, 0x31), out[0]);
    try std.testing.expectEqual(@as(u8, 0x32), out[1]);

    resetMock();
    mock.sci_rx[0] = 0x61;
    mock.sci_rx[1] = 0x62;
    mock.sci_rx[2] = 0x63;
    mock.sci_rx_count = fixture_read_cap;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8p1_test_board_uart_console_read(&out, out.len, &out_len));
    try std.testing.expectEqual(fixture_read_cap, out_len);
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

pub fn main() u8 {
    runAllTests() catch return 1;
    return 0;
}

test "run wrapped cases" {
    try runAllTests();
}
