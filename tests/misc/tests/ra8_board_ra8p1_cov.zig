// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_board_ra8p1_cov`.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const board = @import("ra8_board_ra8p1");
const soc = @import("ra8_regs");

const IcuIrqCfg = @typeInfo(@typeInfo(@typeInfo(@FieldType(board.BoardHooks, "icu_configure_irq_pin")).optional.child).pointer.child).@"fn".param_types[1].?;
const IcuIrqCfgVal = @typeInfo(IcuIrqCfg).pointer.child;
const SciCfgPtr = @typeInfo(@typeInfo(@typeInfo(@FieldType(board.BoardHooks, "sci_init")).optional.child).pointer.child).@"fn".param_types[1].?;
const SciCfgVal = @typeInfo(SciCfgPtr).pointer.child;
const IsrHandler = @typeInfo(@typeInfo(@typeInfo(@FieldType(board.BoardHooks, "isr_register")).optional.child).pointer.child).@"fn".param_types[1].?;

const fixture_baud: u32 = 115200;
const fixture_pclka_hz: u32 = 120000000;
const fixture_low_pclka: u32 = 8000000;
const fixture_read_cap: usize = 3;
const fixture_isr_slot: u16 = 7;
const fixture_unwritten_slot: u16 = 0xFFFF;
const fixture_context: usize = 0x5A;
const fixture_invalid_id: u8 = 99;

const ra8_clock_id_pclka: u8 = 3;
const ra8_isr_prio_default: u8 = 8;
const ra8_pin_none: u16 = 0xFFFF;
const ra8_level_low: u8 = 0;
const ra8_level_high: u8 = 1;
const ra8_pull_up: u8 = 1;
const ra8_psel_sci_async: u8 = 0x04;
const ra8_sci_data_8: u8 = 8;
const ra8_sci_parity_none: u8 = 0;
const ra8_sci_stop_1: u8 = 0;
const ra8_board_sw_released: u8 = 0;
const ra8_board_sw_pressed: u8 = 1;
const ra8_board_uart_console_sci_channel: u8 = 8;
const ra8_board_uart_console_pin_txd: u16 = ra8Pin(13, 2);
const ra8_board_uart_console_pin_rxd: u16 = ra8Pin(13, 3);

const ra8_mem_itcm_size: u32 = 0x00010000;
const ra8_mem_dtcm_size: u32 = 0x00010000;
const ra8_cap_mram_bytes: u32 = 0x00100000;
const ra8_cap_user_sram_bytes: u32 = 0x001A0000;
const ra8_cap_m85_itcm_bytes: u32 = 0x00020000;
const ra8_cap_m85_dtcm_bytes: u32 = 0x00020000;
const ra8_cap_m85_icache_bytes: u32 = 0x00004000;
const ra8_cap_m85_dcache_bytes: u32 = 0x00004000;
const ra8_cap_m33_ctcm_bytes: u32 = 0x00010000;
const ra8_cap_m33_stcm_bytes: u32 = 0x00010000;
const ra8_cap_m33_ccache_bytes: u32 = 0x00004000;
const ra8_cap_m33_scache_bytes: u32 = 0x00004000;
const ra8_cap_sram_island_bytes: u32 = 0x00200000;

const ra8p1_board_cap_mram_bytes: u32 = 0x00100000;
const ra8p1_board_cap_user_sram_bytes: u32 = 0x001A0000;
const ra8p1_board_cap_sram_island_bytes: u32 = 0x00200000;
const ra8p1_board_cap_m85_itcm_bytes: u32 = 0x00020000;
const ra8p1_board_cap_m85_dtcm_bytes: u32 = 0x00020000;
const ra8p1_board_cap_m85_icache_bytes: u32 = 0x00004000;
const ra8p1_board_cap_m85_dcache_bytes: u32 = 0x00004000;
const ra8p1_board_cap_m33_ctcm_bytes: u32 = 0x00010000;
const ra8p1_board_cap_m33_stcm_bytes: u32 = 0x00010000;
const ra8p1_board_cap_m33_ccache_bytes: u32 = 0x00004000;
const ra8p1_board_cap_m33_scache_bytes: u32 = 0x00004000;
const ra8p1_board_limit_m85_tcm_floor: u32 = 0x00010000;
const ra8p1_board_limit_sram0_bytes: u32 = 0x000FFF00;
const ra8p1_board_limit_noinit_bytes: u32 = 0x00000100;
const ra8p1_board_limit_ns_sram_bytes: u32 = 0x000A0000;
const ra8p1_board_limit_cpu1_mram_bytes: u32 = 0x00040000;
const ra8p1_board_limit_cpu1_sram_bytes: u32 = 0x00010000;
const ra8p1_board_limit_sdram_bytes: u32 = 0x04000000;

inline fn ra8Pin(port: u8, pin: u8) u16 {
    return (@as(u16, port) << 8) | @as(u16, pin);
}

const Ra8p1Mock = struct {
    cgc_result: err.Err = 0,
    cgc_hz: u32 = fixture_pclka_hz,
    gpio_output_result: err.Err = 0,
    gpio_input_result: err.Err = 0,
    gpio_write_result: err.Err = 0,
    gpio_toggle_result: err.Err = 0,
    gpio_read_result: err.Err = 0,
    gpio_read_level: u8 = 0,
    icu_result: err.Err = 0,
    isr_result: err.Err = 0,
    pfs_fail_result: err.Err = 0,
    pfs_fail_call: u32 = 0,
    sci_init_result: err.Err = 0,
    sci_write_result: err.Err = 0,
    sci_flush_result: err.Err = 0,
    sci_getc_terminal: err.Err = 0,
    sci_rx: [fixture_read_cap]u8 = @splat(0),
    sci_rx_count: usize = 0,
    sci_rx_index: usize = 0,
    last_pin: u16 = 0,
    last_level: u8 = 0,
    last_pull: u8 = 0,
    icu_irq: u8 = 0,
    icu_cfg: IcuIrqCfgVal = .{ .sense = 0, .filter_div = 0, .filter_en = false },
    isr_event: soc.elc.Ra8ElcEvent = 0,
    isr_handler: IsrHandler = null,
    isr_ctx: ?*anyopaque = null,
    isr_priority: u8 = 0,
    pfs_calls: u32 = 0,
    pfs_pins: [2]u16 = @splat(0),
    pfs_psels: [2]u8 = @splat(0),
    pfs_owners: [2]?[*:0]const u8 = @splat(null),
    sci_channel: u8 = 0,
    sci_cfg: SciCfgVal = .{ .baud = 0, .data_bits = 0, .parity = 0, .stop_bits = 0, .pclk_hz = 0 },
    sci_write_data: ?[*]const u8 = null,
    sci_write_len: u32 = 0,
};

var mock: Ra8p1Mock = .{};

fn installHooks() void {
    board.hooks.set(.{
        .gpio_output_init = &hookGpioOutputInit,
        .gpio_input_init = &hookGpioInputInit,
        .gpio_write = &hookGpioWrite,
        .gpio_read = &hookGpioRead,
        .gpio_toggle = &hookGpioToggle,
        .icu_configure_irq_pin = &hookIcuConfigureIrqPin,
        .isr_register = &hookIsrRegister,
        .cgc_get_clock_hz = &hookCgcGetClockHz,
        .pfs_route_peripheral = &hookPfsRoutePeripheral,
        .sci_init = &hookSciInit,
        .sci_write_polling = &hookSciWritePolling,
        .sci_getc_polling = &hookSciGetcPolling,
        .sci_flush = &hookSciFlush,
    });
}

fn resetMock() void {
    mock = .{
        .cgc_result = err.ok,
        .cgc_hz = fixture_pclka_hz,
        .sci_getc_terminal = err.not_found,
    };
    installHooks();
}

fn switchCallback(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
}

fn hookCgcGetClockHz(id: u8, out_hz: *u32) err.Err {
    std.testing.expectEqual(ra8_clock_id_pclka, id) catch @panic("unexpected clock id");
    if (mock.cgc_result == err.ok) {
        out_hz.* = mock.cgc_hz;
    }
    return mock.cgc_result;
}

fn hookGpioOutputInit(pin: u16, level: u8) err.Err {
    mock.last_pin = pin;
    mock.last_level = level;
    return mock.gpio_output_result;
}

fn hookGpioInputInit(pin: u16, pull: u8) err.Err {
    mock.last_pin = pin;
    mock.last_pull = pull;
    return mock.gpio_input_result;
}

fn hookGpioWrite(pin: u16, level: u8) err.Err {
    mock.last_pin = pin;
    mock.last_level = level;
    return mock.gpio_write_result;
}

fn hookGpioToggle(pin: u16) err.Err {
    mock.last_pin = pin;
    return mock.gpio_toggle_result;
}

fn hookGpioRead(pin: u16, out_level: *u8) err.Err {
    mock.last_pin = pin;
    if (mock.gpio_read_result == err.ok) {
        out_level.* = mock.gpio_read_level;
    }
    return mock.gpio_read_result;
}

fn hookIcuConfigureIrqPin(irq_num: u8, cfg: *const IcuIrqCfgVal) err.Err {
    mock.icu_irq = irq_num;
    mock.icu_cfg = cfg.*;
    return mock.icu_result;
}

fn hookIsrRegister(
    event: soc.elc.Ra8ElcEvent,
    handler: IsrHandler,
    ctx: ?*anyopaque,
    priority: u8,
    out_slot: ?*u16,
) err.Err {
    mock.isr_event = event;
    mock.isr_handler = handler;
    mock.isr_ctx = ctx;
    mock.isr_priority = priority;
    if (mock.isr_result != err.ok) {
        return mock.isr_result;
    }
    if (out_slot != null) {
        out_slot.?.* = fixture_isr_slot;
    }
    return mock.isr_result;
}

fn hookPfsRoutePeripheral(
    pin: u16,
    psel: u8,
    owner: [*:0]const u8,
) err.Err {
    if (mock.pfs_calls < 2) {
        mock.pfs_pins[mock.pfs_calls] = pin;
        mock.pfs_psels[mock.pfs_calls] = psel;
        mock.pfs_owners[mock.pfs_calls] = owner;
    }
    mock.pfs_calls += 1;
    return if (mock.pfs_fail_call == mock.pfs_calls) mock.pfs_fail_result else err.ok;
}

fn hookSciInit(channel: u8, cfg: *const SciCfgVal) err.Err {
    mock.sci_channel = channel;
    mock.sci_cfg = cfg.*;
    return mock.sci_init_result;
}

fn hookSciWritePolling(channel: u8, data: [*]const u8, len: u32) err.Err {
    mock.sci_channel = channel;
    mock.sci_write_data = data;
    mock.sci_write_len = len;
    return mock.sci_write_result;
}

fn hookSciGetcPolling(channel: u8, out_byte: *u8) err.Err {
    mock.sci_channel = channel;
    if (mock.sci_rx_index < mock.sci_rx_count) {
        out_byte.* = mock.sci_rx[mock.sci_rx_index];
        mock.sci_rx_index += 1;
        return err.ok;
    }
    return mock.sci_getc_terminal;
}

fn hookSciFlush(channel: u8) err.Err {
    mock.sci_channel = channel;
    return mock.sci_flush_result;
}

fn wrapCase0() !void {
    resetMock();
    var data: u8 = 0x41;
    var len: usize = fixture_read_cap;
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_uart_console_write(null, 0));
    try std.testing.expectEqual(err.invalid_arg, board.abi.ra8_board_uart_console_write(null, 1));
    try std.testing.expectEqual(err.not_initialized, board.abi.ra8_board_uart_console_write(@ptrCast(&data), 1));
    try std.testing.expectEqual(err.invalid_arg, board.abi.ra8_board_uart_console_read(@ptrCast(&data), 1, null));
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_uart_console_read(null, 0, &len));
    try std.testing.expectEqual(@as(usize, 0), len);
    try std.testing.expectEqual(err.invalid_arg, board.abi.ra8_board_uart_console_read(null, 1, &len));
    try std.testing.expectEqual(err.not_initialized, board.abi.ra8_board_uart_console_read(@ptrCast(&data), 1, &len));
    try std.testing.expectEqual(err.not_initialized, board.abi.ra8_board_uart_console_flush());
}

fn wrapCase1() !void {
    try std.testing.expectEqual(err.invalid_arg, board.abi.ra8_board_get_info(null));
    var info: board.BoardInfo = undefined;
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_get_info(&info));
    try std.testing.expectEqualStrings("RA8P1 foundation board", std.mem.sliceTo(info.name, 0));
    try std.testing.expectEqualStrings("R01UH1064EJ (chip HUM)", std.mem.sliceTo(info.doc_rev, 0));
    try std.testing.expectEqualStrings("R7KA8P1KFLCAC", std.mem.sliceTo(info.mcu, 0));

    var pin: u16 = ra8_pin_none;
    try std.testing.expectEqual(err.invalid_arg, board.abi.ra8_board_led_pin(board.leds.led1, null));
    try std.testing.expectEqual(err.invalid_arg, board.abi.ra8_board_led_pin(fixture_invalid_id, &pin));
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_pin(board.leds.led1, &pin));
    try std.testing.expectEqual(ra8Pin(6, 0), pin);
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_pin(board.leds.led2, &pin));
    try std.testing.expectEqual(ra8Pin(3, 3), pin);
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_pin(board.leds.led3, &pin));
    try std.testing.expectEqual(ra8Pin(10, 7), pin);

    try std.testing.expectEqual(err.invalid_arg, board.abi.ra8_board_sw_pin(board.switches.sw1, null));
    try std.testing.expectEqual(err.invalid_arg, board.abi.ra8_board_sw_pin(fixture_invalid_id, &pin));
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_sw_pin(board.switches.sw1, &pin));
    try std.testing.expectEqual(ra8Pin(0, 9), pin);
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_sw_pin(board.switches.sw2, &pin));
    try std.testing.expectEqual(ra8Pin(0, 8), pin);
}

fn wrapCase2() !void {
    resetMock();
    try std.testing.expectEqual(err.invalid_arg, board.abi.ra8_board_led_init(fixture_invalid_id));
    try std.testing.expectEqual(err.invalid_arg, board.abi.ra8_board_led_on(fixture_invalid_id));
    try std.testing.expectEqual(err.invalid_arg, board.abi.ra8_board_led_off(fixture_invalid_id));
    try std.testing.expectEqual(err.invalid_arg, board.abi.ra8_board_led_toggle(fixture_invalid_id));

    mock.gpio_output_result = err.gpio_conflict;
    try std.testing.expectEqual(err.gpio_conflict, board.abi.ra8_board_led_init(board.leds.led1));
    try std.testing.expectEqual(ra8Pin(6, 0), mock.last_pin);
    try std.testing.expectEqual(ra8_level_low, mock.last_level);
    mock.gpio_output_result = err.ok;
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_init(board.leds.led2));

    mock.gpio_write_result = err.hw_unmapped;
    try std.testing.expectEqual(err.hw_unmapped, board.abi.ra8_board_led_on(board.leds.led3));
    try std.testing.expectEqual(ra8_level_high, mock.last_level);
    mock.gpio_write_result = err.ok;
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_off(board.leds.led3));
    try std.testing.expectEqual(ra8_level_low, mock.last_level);

    mock.gpio_toggle_result = err.hw_timeout;
    try std.testing.expectEqual(err.hw_timeout, board.abi.ra8_board_led_toggle(board.leds.led2));
    mock.gpio_toggle_result = err.ok;
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_toggle(board.leds.led1));
}

fn wrapCase3() !void {
    resetMock();
    try std.testing.expectEqual(err.invalid_arg, board.abi.ra8_board_sw_init(fixture_invalid_id));
    mock.gpio_input_result = err.gpio_conflict;
    try std.testing.expectEqual(err.gpio_conflict, board.abi.ra8_board_sw_init(board.switches.sw1));
    try std.testing.expectEqual(ra8_pull_up, mock.last_pull);
    mock.gpio_input_result = err.ok;
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_sw_init(board.switches.sw2));

    try std.testing.expectEqual(err.invalid_arg, board.abi.ra8_board_sw_read(board.switches.sw1, null));
    var state: u8 = ra8_board_sw_pressed;
    try std.testing.expectEqual(err.invalid_arg, board.abi.ra8_board_sw_read(fixture_invalid_id, &state));
    mock.gpio_read_result = err.hw_unmapped;
    try std.testing.expectEqual(err.hw_unmapped, board.abi.ra8_board_sw_read(board.switches.sw1, &state));
    mock.gpio_read_result = err.ok;
    mock.gpio_read_level = ra8_level_high;
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_sw_read(board.switches.sw1, &state));
    try std.testing.expectEqual(ra8_board_sw_released, state);
    mock.gpio_read_level = ra8_level_low;
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_sw_read(board.switches.sw2, &state));
    try std.testing.expectEqual(ra8_board_sw_pressed, state);
}

fn wrapCase4() !void {
    resetMock();
    const ctx: ?*anyopaque = @ptrFromInt(fixture_context);
    try std.testing.expectEqual(err.invalid_arg, board.abi.ra8_board_sw_attach_irq(board.switches.sw1, null, ctx));
    try std.testing.expectEqual(
        err.invalid_arg,
        board.abi.ra8_board_sw_attach_irq(fixture_invalid_id, &switchCallback, ctx),
    );
    mock.icu_result = err.hw_timeout;
    try std.testing.expectEqual(
        err.hw_timeout,
        board.abi.ra8_board_sw_attach_irq(board.switches.sw1, &switchCallback, ctx),
    );
    mock.icu_result = err.ok;
    mock.isr_result = err.no_mem;
    try std.testing.expectEqual(
        err.no_mem,
        board.abi.ra8_board_sw_attach_irq(board.switches.sw1, &switchCallback, ctx),
    );
    try std.testing.expectEqual(board.pins.SwIrq.sw1, mock.icu_irq);
    try std.testing.expectEqual(soc.elc.ra8_elc_event_icu_irq13, mock.isr_event);

    mock.isr_result = err.ok;
    try std.testing.expectEqual(
        err.ok,
        board.abi.ra8_board_sw_attach_irq(board.switches.sw2, &switchCallback, ctx),
    );
    try std.testing.expectEqual(board.pins.SwIrq.sw2, mock.icu_irq);
    try std.testing.expectEqual(soc.icu.ra8_icu_irqmd_falling, mock.icu_cfg.sense);
    try std.testing.expectEqual(soc.icu.ra8_icu_fclksel_pclkb, mock.icu_cfg.filter_div);
    try std.testing.expect(mock.icu_cfg.filter_en);
    try std.testing.expectEqual(soc.elc.ra8_elc_event_icu_irq12, mock.isr_event);
    try std.testing.expectEqual(@as(IsrHandler, &switchCallback), mock.isr_handler);
    try std.testing.expectEqual(ctx, mock.isr_ctx);
    try std.testing.expectEqual(ra8_isr_prio_default, mock.isr_priority);
}

fn wrapCase5() !void {
    resetMock();
    const ctx: ?*anyopaque = @ptrFromInt(fixture_context);
    var slot: u16 = fixture_unwritten_slot;

    try std.testing.expectEqual(
        err.ok,
        hookIsrRegister(
            soc.elc.ra8_elc_event_icu_irq13,
            &switchCallback,
            ctx,
            ra8_isr_prio_default,
            &slot,
        ),
    );
    try std.testing.expectEqual(fixture_isr_slot, slot);

    mock.isr_result = err.no_mem;
    slot = fixture_unwritten_slot;
    try std.testing.expectEqual(
        err.no_mem,
        hookIsrRegister(
            soc.elc.ra8_elc_event_icu_irq13,
            &switchCallback,
            ctx,
            ra8_isr_prio_default,
            &slot,
        ),
    );
    try std.testing.expectEqual(fixture_unwritten_slot, slot);

    resetMock();
    try std.testing.expectEqual(
        err.ok,
        hookIsrRegister(
            soc.elc.ra8_elc_event_icu_irq13,
            &switchCallback,
            ctx,
            ra8_isr_prio_default,
            null,
        ),
    );
}

fn wrapCase6() !void {
    resetMock();
    try std.testing.expectEqual(err.invalid_arg, board.abi.ra8_board_uart_console_init(0));
    mock.cgc_result = err.invalid_arg;
    try std.testing.expectEqual(err.invalid_arg, board.abi.ra8_board_uart_console_init(fixture_baud));
    resetMock();
    mock.cgc_hz = fixture_low_pclka;
    try std.testing.expectEqual(err.not_initialized, board.abi.ra8_board_uart_console_init(fixture_baud));

    resetMock();
    mock.pfs_fail_call = 1;
    mock.pfs_fail_result = err.gpio_conflict;
    try std.testing.expectEqual(err.gpio_conflict, board.abi.ra8_board_uart_console_init(fixture_baud));
    resetMock();
    mock.pfs_fail_call = 2;
    mock.pfs_fail_result = err.gpio_conflict;
    try std.testing.expectEqual(err.gpio_conflict, board.abi.ra8_board_uart_console_init(fixture_baud));
    try std.testing.expectEqual(@as(u32, 2), mock.pfs_calls);

    resetMock();
    mock.sci_init_result = err.hw_init_failed;
    try std.testing.expectEqual(err.hw_init_failed, board.abi.ra8_board_uart_console_init(fixture_baud));
}

fn wrapCase7() !void {
    resetMock();
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_uart_console_init(fixture_baud));
    try std.testing.expectEqual(@as(u32, 2), mock.pfs_calls);
    try std.testing.expectEqual(ra8_board_uart_console_pin_txd, mock.pfs_pins[0]);
    try std.testing.expectEqual(ra8_board_uart_console_pin_rxd, mock.pfs_pins[1]);
    try std.testing.expectEqual(ra8_psel_sci_async, mock.pfs_psels[0]);
    try std.testing.expectEqual(ra8_psel_sci_async, mock.pfs_psels[1]);
    try std.testing.expectEqualStrings("ra8_board.uart.console.txd", std.mem.sliceTo(mock.pfs_owners[0].?, 0));
    try std.testing.expectEqualStrings("ra8_board.uart.console.rxd", std.mem.sliceTo(mock.pfs_owners[1].?, 0));
    try std.testing.expectEqual(ra8_board_uart_console_sci_channel, mock.sci_channel);
    try std.testing.expectEqual(fixture_baud, mock.sci_cfg.baud);
    try std.testing.expectEqual(ra8_sci_data_8, mock.sci_cfg.data_bits);
    try std.testing.expectEqual(ra8_sci_parity_none, mock.sci_cfg.parity);
    try std.testing.expectEqual(ra8_sci_stop_1, mock.sci_cfg.stop_bits);
    try std.testing.expectEqual(fixture_pclka_hz, mock.sci_cfg.pclk_hz);
}

fn wrapCase8() !void {
    resetMock();
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_uart_console_init(fixture_baud));
    const data = [_]u8{ 0x52, 0x41 };
    mock.sci_write_result = err.hw_timeout;
    try std.testing.expectEqual(err.hw_timeout, board.abi.ra8_board_uart_console_write(&data, data.len));
    try std.testing.expectEqual(@as(?[*]const u8, &data), mock.sci_write_data);
    try std.testing.expectEqual(@as(u32, data.len), mock.sci_write_len);
    try std.testing.expectEqual(ra8_board_uart_console_sci_channel, mock.sci_channel);
    mock.sci_write_result = err.ok;
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_uart_console_write(&data, data.len));

    mock.sci_flush_result = err.hw_timeout;
    try std.testing.expectEqual(err.hw_timeout, board.abi.ra8_board_uart_console_flush());
    mock.sci_flush_result = err.ok;
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_uart_console_flush());
}

fn wrapCase9() !void {
    resetMock();
    var out: [fixture_read_cap]u8 = @splat(0);
    var out_len: usize = fixture_read_cap;
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_uart_console_read(&out, out.len, &out_len));
    try std.testing.expectEqual(@as(usize, 0), out_len);

    resetMock();
    mock.sci_rx[0] = 0x31;
    mock.sci_rx[1] = 0x32;
    mock.sci_rx_count = 2;
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_uart_console_read(&out, out.len, &out_len));
    try std.testing.expectEqual(@as(usize, 2), out_len);
    try std.testing.expectEqual(@as(u8, 0x31), out[0]);
    try std.testing.expectEqual(@as(u8, 0x32), out[1]);

    resetMock();
    mock.sci_rx[0] = 0x61;
    mock.sci_rx[1] = 0x62;
    mock.sci_rx[2] = 0x63;
    mock.sci_rx_count = fixture_read_cap;
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_uart_console_read(&out, out.len, &out_len));
    try std.testing.expectEqual(fixture_read_cap, out_len);
    try std.testing.expectEqual(@as(u8, 0x63), out[2]);
}

fn wrapCase10() !void {
    try std.testing.expectEqual(ra8_cap_mram_bytes, ra8p1_board_cap_mram_bytes);
    try std.testing.expectEqual(ra8_cap_user_sram_bytes, ra8p1_board_cap_user_sram_bytes);
    try std.testing.expectEqual(ra8_cap_sram_island_bytes, ra8p1_board_cap_sram_island_bytes);
    try std.testing.expectEqual(ra8_cap_m85_itcm_bytes, ra8p1_board_cap_m85_itcm_bytes);
    try std.testing.expectEqual(ra8_cap_m85_dtcm_bytes, ra8p1_board_cap_m85_dtcm_bytes);
    try std.testing.expectEqual(ra8_cap_m85_icache_bytes, ra8p1_board_cap_m85_icache_bytes);
    try std.testing.expectEqual(ra8_cap_m85_dcache_bytes, ra8p1_board_cap_m85_dcache_bytes);
    try std.testing.expectEqual(ra8_cap_m33_ctcm_bytes, ra8p1_board_cap_m33_ctcm_bytes);
    try std.testing.expectEqual(ra8_cap_m33_stcm_bytes, ra8p1_board_cap_m33_stcm_bytes);
    try std.testing.expectEqual(ra8_cap_m33_ccache_bytes, ra8p1_board_cap_m33_ccache_bytes);
    try std.testing.expectEqual(ra8_cap_m33_scache_bytes, ra8p1_board_cap_m33_scache_bytes);

    try std.testing.expectEqual(ra8_mem_itcm_size, ra8p1_board_limit_m85_tcm_floor);
    try std.testing.expectEqual(ra8_mem_dtcm_size, ra8p1_board_limit_m85_tcm_floor);
    try std.testing.expect(ra8p1_board_limit_m85_tcm_floor <= ra8p1_board_cap_m85_itcm_bytes);
    try std.testing.expect(ra8p1_board_limit_m85_tcm_floor <= ra8p1_board_cap_m85_dtcm_bytes);

    const user_sram: u32 = ra8p1_board_limit_sram0_bytes +
        ra8p1_board_limit_noinit_bytes +
        ra8p1_board_limit_ns_sram_bytes;
    try std.testing.expectEqual(ra8p1_board_cap_user_sram_bytes, user_sram);
    try std.testing.expectEqual(
        ra8p1_board_cap_sram_island_bytes,
        user_sram +
            ra8p1_board_cap_m85_itcm_bytes +
            ra8p1_board_cap_m85_dtcm_bytes +
            ra8p1_board_cap_m33_ctcm_bytes +
            ra8p1_board_cap_m33_stcm_bytes,
    );
    try std.testing.expect(ra8p1_board_limit_cpu1_mram_bytes <= ra8p1_board_cap_mram_bytes);
    try std.testing.expect(ra8p1_board_limit_cpu1_sram_bytes <= ra8p1_board_limit_ns_sram_bytes);
    try std.testing.expect(ra8p1_board_limit_sdram_bytes > 0);
}

pub fn runAllTests() !void {
    defer board.hooks.reset();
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
