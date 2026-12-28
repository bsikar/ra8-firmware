//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone Zig unit tests for pure `ra8_c6proto` esp-hosted helpers and checks.

const std = @import("std");
const ep = @import("ra8_c6proto").esp_port;
const pins = ep.pins;
const fmt = ep.fmt;
const rtos = ep.rtos;
const port = ep.port;

test "pins maps P006 to IRQ11 and P402 to unrouted" {
    try std.testing.expectEqual(@as(u8, 11), pins.ra8_esp_hosted_pin_irq_num(0x0006));
    try std.testing.expectEqual(@as(u8, 14), pins.ra8_esp_hosted_pin_irq_num(0x0804));
    try std.testing.expectEqual(@as(u8, 0xFF), pins.ra8_esp_hosted_pin_irq_num(0x0402));
}

test "fmt utoa formats decimal and hex bounds safely" {
    var buf: [32]u8 = @splat(0);
    const dec_len = fmt.priv_ra8_esp_hosted_fmt_utoa(&buf, 4294967295, 10, false);
    try std.testing.expectEqual(@as(u8, 10), dec_len);
    try std.testing.expectEqualStrings("4294967295", buf[0..dec_len]);

    const hex_len = fmt.priv_ra8_esp_hosted_fmt_utoa(&buf, 0xCAFE, 16, true);
    try std.testing.expectEqual(@as(u8, 4), hex_len);
    try std.testing.expectEqualStrings("CAFE", buf[0..hex_len]);

    try std.testing.expectEqual(@as(u8, 0), fmt.priv_ra8_esp_hosted_fmt_utoa(null, 1, 10, false));
    try std.testing.expectEqual(@as(u8, 0), fmt.priv_ra8_esp_hosted_fmt_utoa(&buf, 1, 1, false));
}

test "rtos ms_to_ticks and spin_iters arithmetic" {
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), rtos.priv_ra8_esp_hosted_rtos_ms_to_ticks(-1));
    try std.testing.expectEqual(@as(u32, 0), rtos.priv_ra8_esp_hosted_rtos_ms_to_ticks(0));
    try std.testing.expectEqual(@as(u32, 25), rtos.priv_ra8_esp_hosted_rtos_ms_to_ticks(25));

    try std.testing.expectEqual(@as(u32, 0), rtos.priv_ra8_esp_hosted_rtos_us_spin_iters(0, 10));
    try std.testing.expectEqual(@as(u32, 0), rtos.priv_ra8_esp_hosted_rtos_us_spin_iters(1_000_000_000, 0));
    try std.testing.expectEqual(@as(u32, 2500), rtos.priv_ra8_esp_hosted_rtos_us_spin_iters(1_000_000_000, 10));
}

test "port pins check rejects duplicates and sentinel" {
    try std.testing.expectEqual(@as(u16, 0), port.priv_ra8_esp_hosted_port_pins_check());
    try std.testing.expect(port.priv_ra8_esp_hosted_port_pins_check_values(0x0101, 0x0101, 0x0102) != 0);
    try std.testing.expect(port.priv_ra8_esp_hosted_port_pins_check_values(0xFFFF, 0x0101, 0x0102) != 0);
}
