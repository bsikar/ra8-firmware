// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_esp_hosted_pins`.

const std = @import("std");
const esp = @import("esp_hosted_helpers.zig");
const ep = esp.ep;

const t_pins_irq_sideband: u8 = 11;
const t_pins_irq_chip_select: u8 = 14;

fn expectPinLegal(pin: u16) !void {
    const unwired = pin == esp.ra8_pin_none;
    const decodes = (@as(u32, esp.ra8PinPort(pin)) <= @as(u32, ep.types.ra8_port_max)) and
        (@as(u32, esp.ra8PinPin(pin)) <= @as(u32, ep.types.ra8_pin_max));
    try std.testing.expect(unwired or decodes);
}

test "pins routed irq channels" {
    try std.testing.expectEqual(
        t_pins_irq_sideband,
        ep.pins.ra8_esp_hosted_pin_irq_num(@intCast(ep.types.ra8_board_pmod1_irq)),
    );
    try std.testing.expectEqual(
        t_pins_irq_chip_select,
        ep.pins.ra8_esp_hosted_pin_irq_num(@intCast(ep.types.ra8_board_pmod1_spi_cs)),
    );

    try std.testing.expectEqual(
        t_pins_irq_sideband,
        ep.pins.ra8_esp_hosted_pin_irq_num(@intCast(ep.types.ra8_esp_hosted_pin_handshake)),
    );
    try std.testing.expectEqual(
        ep.types.ra8_esp_hosted_irq_none,
        ep.pins.ra8_esp_hosted_pin_irq_num(@intCast(ep.types.ra8_esp_hosted_pin_data_ready)),
    );
    try std.testing.expectEqual(
        t_pins_irq_chip_select,
        ep.pins.ra8_esp_hosted_pin_irq_num(@intCast(ep.types.ra8_esp_hosted_pin_chip_select)),
    );
}

test "pins unrouted nets" {
    try std.testing.expectEqual(
        ep.types.ra8_esp_hosted_irq_none,
        ep.pins.ra8_esp_hosted_pin_irq_num(@intCast(ep.types.ra8_board_pmod1_reset)),
    );
    try std.testing.expectEqual(
        ep.types.ra8_esp_hosted_irq_none,
        ep.pins.ra8_esp_hosted_pin_irq_num(@intCast(ep.types.ra8_board_pmod1_gpio_a)),
    );
    try std.testing.expectEqual(
        ep.types.ra8_esp_hosted_irq_none,
        ep.pins.ra8_esp_hosted_pin_irq_num(@intCast(ep.types.ra8_board_pmod1_gpio_b)),
    );
    try std.testing.expectEqual(
        ep.types.ra8_esp_hosted_irq_none,
        ep.pins.ra8_esp_hosted_pin_irq_num(@intCast(ep.types.ra8_esp_hosted_pin_data_ready)),
    );
}

test "pins unknown lookups" {
    try std.testing.expectEqual(
        ep.types.ra8_esp_hosted_irq_none,
        ep.pins.ra8_esp_hosted_pin_irq_num(esp.ra8Pin(@as(u8, 1), @as(u8, 0))),
    );
    try std.testing.expectEqual(
        ep.types.ra8_esp_hosted_irq_none,
        ep.pins.ra8_esp_hosted_pin_irq_num(esp.ra8Pin(@as(u8, 0), @as(u8, 0))),
    );

    try std.testing.expectEqual(
        ep.types.ra8_esp_hosted_irq_none,
        ep.pins.ra8_esp_hosted_pin_irq_num(esp.ra8_pin_none),
    );
    try std.testing.expectEqual(
        ep.types.ra8_esp_hosted_irq_none,
        ep.pins.ra8_esp_hosted_pin_irq_num(ep.types.ra8_esp_hosted_pin_reset orelse esp.ra8_pin_none),
    );
}

test "pins map invariants" {
    const chip_select: u16 = @intCast(ep.types.ra8_esp_hosted_pin_chip_select);
    const handshake: u16 = @intCast(ep.types.ra8_esp_hosted_pin_handshake);
    const data_ready: u16 = @intCast(ep.types.ra8_esp_hosted_pin_data_ready);

    try std.testing.expect(chip_select != handshake);
    try std.testing.expect(chip_select != data_ready);
    try std.testing.expect(handshake != data_ready);

    try expectPinLegal(chip_select);
    try expectPinLegal(handshake);
    try expectPinLegal(data_ready);
    try expectPinLegal(@intCast(ep.types.ra8_esp_hosted_pin_copi));
    try expectPinLegal(@intCast(ep.types.ra8_esp_hosted_pin_cipo));
    try expectPinLegal(@intCast(ep.types.ra8_esp_hosted_pin_sck));
    try expectPinLegal(ep.types.ra8_esp_hosted_pin_reset orelse esp.ra8_pin_none);

    try std.testing.expectEqual(@as(?u16, ep.types.ra8_board_pmod1_gpio_a), ep.types.ra8_esp_hosted_pin_reset);

    try std.testing.expect(@as(u16, @intCast(ep.types.ra8_esp_hosted_pin_copi)) != @as(u16, @intCast(ep.types.ra8_esp_hosted_pin_cipo)));
    try std.testing.expect(@as(u16, @intCast(ep.types.ra8_esp_hosted_pin_copi)) != @as(u16, @intCast(ep.types.ra8_esp_hosted_pin_sck)));
    try std.testing.expect(@as(u16, @intCast(ep.types.ra8_esp_hosted_pin_cipo)) != @as(u16, @intCast(ep.types.ra8_esp_hosted_pin_sck)));
    try std.testing.expect(@as(u16, @intCast(ep.types.ra8_esp_hosted_pin_sck)) != chip_select);

    try std.testing.expect(ep.types.ra8_esp_hosted_irq_none > t_pins_irq_chip_select);
}
