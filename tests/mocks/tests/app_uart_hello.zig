// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: SCI8 init + write + LED heartbeat flow.

const std = @import("std");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const defs = @import("mock_test_defs.zig");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");

const test_uart_baud: u32 = 115200;
const test_uart_pclk_hz: u32 = 125_000_000;
const test_uart_sci_channel: u8 = 8;
const test_uart_loop_iters: u8 = 3;
const test_uart_bad_channel: u8 = 99;

const test_uart_greeting = "hello, ra8d2!\r\n";

const test_uart_pin_txd: defs.Ra8PortPin = (@as(u16, defs.ra8_port_13) << 8) | @as(u16, defs.ra8_pin_2);
const test_uart_pin_rxd: defs.Ra8PortPin = (@as(u16, defs.ra8_port_13) << 8) | @as(u16, defs.ra8_pin_3);

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    soc.sci.ra8_sci(test_uart_sci_channel).?.CSR = @as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_tdre);
}

// MC/DC: Both TXD + RXD PFS routes ok vector.
test "uart_hello: PFS routes TXD8 + RXD8" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_pfs_route_peripheral(test_uart_pin_txd, defs.ra8_psel_sci_async, "test.txd8"));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_pfs_route_peripheral(test_uart_pin_rxd, defs.ra8_psel_sci_async, "test.rxd8"));
}

// MC/DC: Decision `ra8_sci_init() != k_ra8_ok` (ok vector).
test "uart_hello: ra8_sci_init 115200 8N1" {
    resetWorld();
    const cfg: defs.Ra8SciCfg = .{
        .baud = test_uart_baud,
        .data_bits = defs.ra8_sci_data_8,
        .parity = defs.ra8_sci_parity_none,
        .stop_bits = defs.ra8_sci_stop_1,
        .pclk_hz = test_uart_pclk_hz,
    };
    try std.testing.expectEqual(err.ok, hal.abi.ra8_sci_init(test_uart_sci_channel, &cfg));
}

// MC/DC: Compound decision `write_polling != ok || led_toggle != ok` (both ok vector).
test "uart_hello: write+toggle loop" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_pfs_route_peripheral(test_uart_pin_txd, defs.ra8_psel_sci_async, "test.txd8"));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_pfs_route_peripheral(test_uart_pin_rxd, defs.ra8_psel_sci_async, "test.rxd8"));
    const cfg: defs.Ra8SciCfg = .{
        .baud = test_uart_baud,
        .data_bits = defs.ra8_sci_data_8,
        .parity = defs.ra8_sci_parity_none,
        .stop_bits = defs.ra8_sci_stop_1,
        .pclk_hz = test_uart_pclk_hz,
    };
    try std.testing.expectEqual(err.ok, hal.abi.ra8_sci_init(test_uart_sci_channel, &cfg));
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_init(defs.ra8_board_led1));

    const sci_reg = soc.sci.ra8_sci(test_uart_sci_channel);
    var i: u8 = 0;
    while (i < test_uart_loop_iters) : (i += 1) {
        sci_reg.?.CSR = @as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_tdre);
        try std.testing.expectEqual(
            err.ok,
            hal.abi.ra8_sci_write_polling(test_uart_sci_channel, test_uart_greeting.ptr, test_uart_greeting.len),
        );
        try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_toggle(defs.ra8_board_led1));
    }
}

// MC/DC: Decision `ra8_sci_init() != k_ra8_ok` (failure vector).
test "uart_hello: ra8_sci_init rejects channel 99" {
    resetWorld();
    const cfg: defs.Ra8SciCfg = .{
        .baud = test_uart_baud,
        .data_bits = defs.ra8_sci_data_8,
        .parity = defs.ra8_sci_parity_none,
        .stop_bits = defs.ra8_sci_stop_1,
        .pclk_hz = test_uart_pclk_hz,
    };
    try std.testing.expect(hal.abi.ra8_sci_init(test_uart_bad_channel, &cfg) != err.ok);
}

// MC/DC: Decision `cfg == nullptr` (NULL vector).
test "uart_hello: ra8_sci_init rejects NULL cfg" {
    resetWorld();
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_sci_init(test_uart_sci_channel, null));
}

// MC/DC: Decision `ra8_pfs_route_peripheral` failure vector.
test "uart_hello: PFS route rejects bad port" {
    resetWorld();
    const bad_pin: defs.Ra8PortPin = (@as(u16, 0x0F) << 8) | @as(u16, defs.ra8_pin_0);
    try std.testing.expect(hal.abi.ra8_pfs_route_peripheral(bad_pin, defs.ra8_psel_sci_async, "test.bad") != err.ok);
}
