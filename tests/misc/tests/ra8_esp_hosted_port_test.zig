// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_esp_hosted_port.c`.

const std = @import("std");
const c = @import("misc_part2_esp_compat");

const k_t_port_channel_last_ok: u8 = 9;
const k_t_port_channel_first_bad: u8 = 10;

const s_t_good_cfg: c.ra8_esp_hosted_port_cfg_t = .{
    .pclk_hz = 100_000_000,
    .sck_hz = 5_000_000,
    .edge_poll_ms = 2,
    .sci_channel = 2,
};

test "esp-hosted port cfg validation" {
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_ra8_esp_hosted_port_cfg_check(null));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_port_cfg_check(&s_t_good_cfg));

    var cfg = s_t_good_cfg;
    cfg.pclk_hz = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_esp_hosted_port_cfg_check(&cfg));

    cfg = s_t_good_cfg;
    cfg.sck_hz = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_esp_hosted_port_cfg_check(&cfg));

    cfg = s_t_good_cfg;
    cfg.edge_poll_ms = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_esp_hosted_port_cfg_check(&cfg));

    cfg = s_t_good_cfg;
    cfg.sci_channel = k_t_port_channel_first_bad;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_esp_hosted_port_cfg_check(&cfg));

    cfg = s_t_good_cfg;
    cfg.sci_channel = k_t_port_channel_last_ok;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_port_cfg_check(&cfg));
}

test "esp-hosted pin-map distinctness" {
    const cs: u16 = c.RA8_PIN(c.k_ra8_port_8, c.k_ra8_pin_4);
    const hs: u16 = c.RA8_PIN(c.k_ra8_port_4, c.k_ra8_pin_12);
    const dr: u16 = c.RA8_PIN(c.k_ra8_port_0, c.k_ra8_pin_6);

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_port_pins_check_values(cs, hs, dr));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_esp_hosted_port_pins_check_values(cs, cs, dr));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_esp_hosted_port_pins_check_values(cs, hs, cs));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_esp_hosted_port_pins_check_values(cs, hs, hs));
}

test "esp-hosted pin-map range" {
    const cs: u16 = c.RA8_PIN(c.k_ra8_port_8, c.k_ra8_pin_4);
    const hs: u16 = c.RA8_PIN(c.k_ra8_port_4, c.k_ra8_pin_12);
    const dr: u16 = c.RA8_PIN(c.k_ra8_port_0, c.k_ra8_pin_6);

    const bad_port: u16 = (15 << 8) | 4;
    const bad_pin: u16 = (8 << 8) | 16;
    const none: u16 = c.k_ra8_pin_none;

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_esp_hosted_port_pins_check_values(bad_port, hs, dr));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_esp_hosted_port_pins_check_values(bad_pin, hs, dr));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_esp_hosted_port_pins_check_values(cs, bad_port, dr));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_esp_hosted_port_pins_check_values(cs, bad_pin, dr));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_esp_hosted_port_pins_check_values(cs, hs, bad_port));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_esp_hosted_port_pins_check_values(cs, hs, bad_pin));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_esp_hosted_port_pins_check_values(none, hs, dr));
}

test "esp-hosted shipped pin map" {
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_port_pins_check());
    try std.testing.expect(!c.ra8_esp_hosted_port_is_ready());
    try std.testing.expect(!c.ra8_esp_hosted_port_rx_pending());
    try std.testing.expectEqual(@as(c_int, c.k_ra8_pin_none), c.k_ra8_esp_hosted_pin_reset);
}

test "esp-hosted teardown guard" {
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_esp_hosted_port_deinit());
    try std.testing.expect(!c.ra8_esp_hosted_port_is_ready());
}

test "esp-hosted teardown error precedence" {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.priv_ra8_esp_hosted_port_first_error(c.k_ra8_ok, c.k_ra8_ok),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_spi_error,
        c.priv_ra8_esp_hosted_port_first_error(c.k_ra8_err_spi_error, c.k_ra8_ok),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_rtos_error,
        c.priv_ra8_esp_hosted_port_first_error(c.k_ra8_ok, c.k_ra8_err_rtos_error),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_spi_error,
        c.priv_ra8_esp_hosted_port_first_error(c.k_ra8_err_spi_error, c.k_ra8_err_rtos_error),
    );
}
