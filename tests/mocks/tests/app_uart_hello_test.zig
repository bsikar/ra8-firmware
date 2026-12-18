// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: SCI8 init + write + LED heartbeat flow.

const std = @import("std");
const c = @import("mocks_part2_compat");
const fw_core = @import("fw_core");

const k_test_uart_baud: u32 = 115200;
const k_test_uart_pclk_hz: u32 = 125_000_000;
const k_test_uart_sci_channel: u8 = 8;
const k_test_uart_loop_iters: u8 = 3;
const k_test_uart_bad_channel: u8 = 99;

const k_test_uart_greeting = "hello, ra8d2!\r\n";

const k_test_uart_pin_txd: c.ra8_port_pin_t = (@as(u16, c.k_ra8_port_13) << 8) | @as(u16, c.k_ra8_pin_2);
const k_test_uart_pin_rxd: c.ra8_port_pin_t = (@as(u16, c.k_ra8_port_13) << 8) | @as(u16, c.k_ra8_pin_3);

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    c.ra8_sci(k_test_uart_sci_channel).?.CSR = @as(u32, 1) << @intCast(c.k_ra8_sci_csr_bit_tdre);
}

// MC/DC: Both TXD + RXD PFS routes ok vector.
test "uart_hello: PFS routes TXD8 + RXD8" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_uart_pin_txd, c.k_ra8_psel_sci_async, "test.txd8"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_uart_pin_rxd, c.k_ra8_psel_sci_async, "test.rxd8"));
}

// MC/DC: Decision `ra8_sci_init() != k_ra8_ok` (ok vector).
test "uart_hello: ra8_sci_init 115200 8N1" {
    resetWorld();
    const cfg: c.ra8_sci_cfg_t = .{
        .baud = k_test_uart_baud,
        .data_bits = c.k_ra8_sci_data_8,
        .parity = c.k_ra8_sci_parity_none,
        .stop_bits = c.k_ra8_sci_stop_1,
        .pclk_hz = k_test_uart_pclk_hz,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(k_test_uart_sci_channel, &cfg));
}

// MC/DC: Compound decision `write_polling != ok || led_toggle != ok` (both ok vector).
test "uart_hello: write+toggle loop" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_uart_pin_txd, c.k_ra8_psel_sci_async, "test.txd8"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_uart_pin_rxd, c.k_ra8_psel_sci_async, "test.rxd8"));
    const cfg: c.ra8_sci_cfg_t = .{
        .baud = k_test_uart_baud,
        .data_bits = c.k_ra8_sci_data_8,
        .parity = c.k_ra8_sci_parity_none,
        .stop_bits = c.k_ra8_sci_stop_1,
        .pclk_hz = k_test_uart_pclk_hz,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(k_test_uart_sci_channel, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_led_init(c.k_ra8_board_led1));

    const sci_reg = c.ra8_sci(k_test_uart_sci_channel);
    var i: u8 = 0;
    while (i < k_test_uart_loop_iters) : (i += 1) {
        sci_reg.?.CSR = @as(u32, 1) << @intCast(c.k_ra8_sci_csr_bit_tdre);
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.ra8_sci_write_polling(k_test_uart_sci_channel, k_test_uart_greeting.ptr, k_test_uart_greeting.len),
        );
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_led_toggle(c.k_ra8_board_led1));
    }
}

// MC/DC: Decision `ra8_sci_init() != k_ra8_ok` (failure vector).
test "uart_hello: ra8_sci_init rejects channel 99" {
    resetWorld();
    const cfg: c.ra8_sci_cfg_t = .{
        .baud = k_test_uart_baud,
        .data_bits = c.k_ra8_sci_data_8,
        .parity = c.k_ra8_sci_parity_none,
        .stop_bits = c.k_ra8_sci_stop_1,
        .pclk_hz = k_test_uart_pclk_hz,
    };
    try std.testing.expect(c.ra8_sci_init(k_test_uart_bad_channel, &cfg) != c.k_ra8_ok);
}

// MC/DC: Decision `cfg == nullptr` (NULL vector).
test "uart_hello: ra8_sci_init rejects NULL cfg" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sci_init(k_test_uart_sci_channel, null));
}

// MC/DC: Decision `ra8_pfs_route_peripheral` failure vector.
test "uart_hello: PFS route rejects bad port" {
    resetWorld();
    const bad_pin: c.ra8_port_pin_t = (@as(u16, 0x0F) << 8) | @as(u16, c.k_ra8_pin_0);
    try std.testing.expect(c.ra8_pfs_route_peripheral(bad_pin, c.k_ra8_psel_sci_async, "test.bad") != c.k_ra8_ok);
}
