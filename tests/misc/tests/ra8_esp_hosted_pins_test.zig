// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_esp_hosted_pins.c`.

const std = @import("std");
const c = @import("misc_part2_esp_compat");

const k_t_pins_irq_sideband: u8 = 11;
const k_t_pins_irq_chip_select: u8 = 14;

fn expectPinLegal(pin: u16) !void {
    const unwired = pin == c.k_ra8_pin_none;
    const decodes = (@as(u32, c.RA8_PIN_PORT(pin)) <= @as(u32, c.k_ra8_port_max)) and
        (@as(u32, c.RA8_PIN_PIN(pin)) <= @as(u32, c.k_ra8_pin_max));
    try std.testing.expect(unwired or decodes);
}

test "pins routed irq channels" {
    try std.testing.expectEqual(
        k_t_pins_irq_sideband,
        c.ra8_esp_hosted_pin_irq_num(@intCast(c.k_ra8_board_pmod1_irq)),
    );
    try std.testing.expectEqual(
        k_t_pins_irq_chip_select,
        c.ra8_esp_hosted_pin_irq_num(@intCast(c.k_ra8_board_pmod1_spi_cs)),
    );

    try std.testing.expectEqual(
        k_t_pins_irq_sideband,
        c.ra8_esp_hosted_pin_irq_num(@intCast(c.k_ra8_esp_hosted_pin_handshake)),
    );
    try std.testing.expectEqual(
        c.k_ra8_esp_hosted_irq_none,
        c.ra8_esp_hosted_pin_irq_num(@intCast(c.k_ra8_esp_hosted_pin_data_ready)),
    );
    try std.testing.expectEqual(
        k_t_pins_irq_chip_select,
        c.ra8_esp_hosted_pin_irq_num(@intCast(c.k_ra8_esp_hosted_pin_chip_select)),
    );
}

test "pins unrouted nets" {
    try std.testing.expectEqual(
        c.k_ra8_esp_hosted_irq_none,
        c.ra8_esp_hosted_pin_irq_num(@intCast(c.k_ra8_board_pmod1_reset)),
    );
    try std.testing.expectEqual(
        c.k_ra8_esp_hosted_irq_none,
        c.ra8_esp_hosted_pin_irq_num(@intCast(c.k_ra8_board_pmod1_gpio_a)),
    );
    try std.testing.expectEqual(
        c.k_ra8_esp_hosted_irq_none,
        c.ra8_esp_hosted_pin_irq_num(@intCast(c.k_ra8_board_pmod1_gpio_b)),
    );
    try std.testing.expectEqual(
        c.k_ra8_esp_hosted_irq_none,
        c.ra8_esp_hosted_pin_irq_num(@intCast(c.k_ra8_esp_hosted_pin_data_ready)),
    );
}

test "pins unknown lookups" {
    try std.testing.expectEqual(
        c.k_ra8_esp_hosted_irq_none,
        c.ra8_esp_hosted_pin_irq_num(c.RA8_PIN(c.k_ra8_port_1, c.k_ra8_pin_0)),
    );
    try std.testing.expectEqual(
        c.k_ra8_esp_hosted_irq_none,
        c.ra8_esp_hosted_pin_irq_num(c.RA8_PIN(c.k_ra8_port_0, c.k_ra8_pin_0)),
    );

    try std.testing.expectEqual(
        c.k_ra8_esp_hosted_irq_none,
        c.ra8_esp_hosted_pin_irq_num(c.k_ra8_pin_none),
    );
    try std.testing.expectEqual(
        c.k_ra8_esp_hosted_irq_none,
        c.ra8_esp_hosted_pin_irq_num(@intCast(c.k_ra8_esp_hosted_pin_reset)),
    );
}

test "pins map invariants" {
    const chip_select: u16 = @intCast(c.k_ra8_esp_hosted_pin_chip_select);
    const handshake: u16 = @intCast(c.k_ra8_esp_hosted_pin_handshake);
    const data_ready: u16 = @intCast(c.k_ra8_esp_hosted_pin_data_ready);

    try std.testing.expect(chip_select != handshake);
    try std.testing.expect(chip_select != data_ready);
    try std.testing.expect(handshake != data_ready);

    try expectPinLegal(chip_select);
    try expectPinLegal(handshake);
    try expectPinLegal(data_ready);
    try expectPinLegal(@intCast(c.k_ra8_esp_hosted_pin_copi));
    try expectPinLegal(@intCast(c.k_ra8_esp_hosted_pin_cipo));
    try expectPinLegal(@intCast(c.k_ra8_esp_hosted_pin_sck));
    try expectPinLegal(@intCast(c.k_ra8_esp_hosted_pin_reset));

    try std.testing.expectEqual(@as(c_int, c.k_ra8_pin_none), c.k_ra8_esp_hosted_pin_reset);

    try std.testing.expect(@as(u16, @intCast(c.k_ra8_esp_hosted_pin_copi)) != @as(u16, @intCast(c.k_ra8_esp_hosted_pin_cipo)));
    try std.testing.expect(@as(u16, @intCast(c.k_ra8_esp_hosted_pin_copi)) != @as(u16, @intCast(c.k_ra8_esp_hosted_pin_sck)));
    try std.testing.expect(@as(u16, @intCast(c.k_ra8_esp_hosted_pin_cipo)) != @as(u16, @intCast(c.k_ra8_esp_hosted_pin_sck)));
    try std.testing.expect(@as(u16, @intCast(c.k_ra8_esp_hosted_pin_sck)) != chip_select);

    try std.testing.expect(c.k_ra8_esp_hosted_irq_none > k_t_pins_irq_chip_select);
}
