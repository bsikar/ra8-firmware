// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_esp_hosted_port`.

const std = @import("std");
const esp = @import("esp_hosted_helpers.zig");
const ep = esp.ep;
const err = @import("fw_core").err;

const t_port_channel_last_ok: u8 = 9;
const t_port_channel_first_bad: u8 = 10;

const t_good_cfg: ep.types.Ra8EspHostedPortCfg = .{
    .pclk_hz = 100_000_000,
    .sck_hz = 5_000_000,
    .edge_poll_ms = 2,
    .sci_channel = 2,
};

test "esp-hosted port cfg validation" {
    try std.testing.expectEqual(err.null_ptr, ep.port.portCfgCheck(null));
    try std.testing.expectEqual(err.ok, ep.port.portCfgCheck(&t_good_cfg));

    var cfg = t_good_cfg;
    cfg.pclk_hz = 0;
    try std.testing.expectEqual(err.invalid_arg, ep.port.portCfgCheck(&cfg));

    cfg = t_good_cfg;
    cfg.sck_hz = 0;
    try std.testing.expectEqual(err.invalid_arg, ep.port.portCfgCheck(&cfg));

    cfg = t_good_cfg;
    cfg.edge_poll_ms = 0;
    try std.testing.expectEqual(err.invalid_arg, ep.port.portCfgCheck(&cfg));

    cfg = t_good_cfg;
    cfg.sci_channel = t_port_channel_first_bad;
    try std.testing.expectEqual(err.invalid_arg, ep.port.portCfgCheck(&cfg));

    cfg = t_good_cfg;
    cfg.sci_channel = t_port_channel_last_ok;
    try std.testing.expectEqual(err.ok, ep.port.portCfgCheck(&cfg));
}

test "esp-hosted pin-map distinctness" {
    const cs: u16 = esp.ra8Pin(@as(u8, 8), @as(u8, 4));
    const hs: u16 = esp.ra8Pin(@as(u8, 4), @as(u8, 12));
    const dr: u16 = esp.ra8Pin(@as(u8, 0), @as(u8, 6));

    try std.testing.expectEqual(err.ok, ep.port.portPinsCheckValues(cs, hs, dr));
    try std.testing.expectEqual(err.invalid_arg, ep.port.portPinsCheckValues(cs, cs, dr));
    try std.testing.expectEqual(err.invalid_arg, ep.port.portPinsCheckValues(cs, hs, cs));
    try std.testing.expectEqual(err.invalid_arg, ep.port.portPinsCheckValues(cs, hs, hs));
}

test "esp-hosted pin-map range" {
    const cs: u16 = esp.ra8Pin(@as(u8, 8), @as(u8, 4));
    const hs: u16 = esp.ra8Pin(@as(u8, 4), @as(u8, 12));
    const dr: u16 = esp.ra8Pin(@as(u8, 0), @as(u8, 6));

    const bad_port: u16 = (15 << 8) | 4;
    const bad_pin: u16 = (8 << 8) | 16;
    const none: u16 = esp.ra8_pin_none;

    try std.testing.expectEqual(err.invalid_arg, ep.port.portPinsCheckValues(bad_port, hs, dr));
    try std.testing.expectEqual(err.invalid_arg, ep.port.portPinsCheckValues(bad_pin, hs, dr));
    try std.testing.expectEqual(err.invalid_arg, ep.port.portPinsCheckValues(cs, bad_port, dr));
    try std.testing.expectEqual(err.invalid_arg, ep.port.portPinsCheckValues(cs, bad_pin, dr));
    try std.testing.expectEqual(err.invalid_arg, ep.port.portPinsCheckValues(cs, hs, bad_port));
    try std.testing.expectEqual(err.invalid_arg, ep.port.portPinsCheckValues(cs, hs, bad_pin));
    try std.testing.expectEqual(err.invalid_arg, ep.port.portPinsCheckValues(none, hs, dr));
}

test "esp-hosted shipped pin map" {
    try std.testing.expectEqual(err.ok, ep.port.portPinsCheck());
    try std.testing.expect(!ep.port.ra8_esp_hosted_port_is_ready());
    try std.testing.expect(!ep.port.ra8_esp_hosted_port_rx_pending());
    try std.testing.expectEqual(@as(?u16, ep.types.ra8_board_pmod1_gpio_a), ep.types.ra8_esp_hosted_pin_reset);
}

test "esp-hosted teardown guard" {
    try std.testing.expectEqual(err.not_initialized, ep.port.ra8_esp_hosted_port_deinit());
    try std.testing.expect(!ep.port.ra8_esp_hosted_port_is_ready());
}

test "esp-hosted teardown error precedence" {
    try std.testing.expectEqual(
        err.ok,
        ep.port.portFirstError(err.ok, err.ok),
    );
    try std.testing.expectEqual(
        err.spi_error,
        ep.port.portFirstError(err.spi_error, err.ok),
    );
    try std.testing.expectEqual(
        err.rtos_error,
        ep.port.portFirstError(err.ok, err.rtos_error),
    );
    try std.testing.expectEqual(
        err.spi_error,
        ep.port.portFirstError(err.spi_error, err.rtos_error),
    );
}
