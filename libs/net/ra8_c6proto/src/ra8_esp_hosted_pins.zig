//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pin-to-ICU IRQ routing lookup for the esp-hosted EK-RA8D2 Pmod1 harness.

const abi = @import("esp_hosted_types");

const irq_kmod_sideband: u8 = 11;
const irq_kmod_cs: u8 = 14;

const RouteRow = struct {
    pin: u16,
    irq: u8,
};

const irq_map = [_]RouteRow{
    .{ .pin = abi.k_ra8_board_pmod1_irq, .irq = irq_kmod_sideband },
    .{ .pin = abi.k_ra8_board_pmod1_spi_cs, .irq = irq_kmod_cs },
    .{ .pin = abi.k_ra8_board_pmod1_reset, .irq = abi.k_ra8_esp_hosted_irq_none },
    .{ .pin = abi.k_ra8_board_pmod1_gpio_a, .irq = abi.k_ra8_esp_hosted_irq_none },
    .{ .pin = abi.k_ra8_board_pmod1_gpio_b, .irq = abi.k_ra8_esp_hosted_irq_none },
};

pub export fn ra8_esp_hosted_pin_irq_num(pin: abi.ra8_port_pin_t) callconv(.c) u8 {
    for (irq_map) |row| {
        if (row.pin == pin) return row.irq;
    }
    return abi.k_ra8_esp_hosted_irq_none;
}
