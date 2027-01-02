//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified Zig ESP-Hosted port module (zero internal C-ABI externs/exports).

pub const types = @import("esp_hosted_types.zig");
pub const rtos_ops = @import("esp_hosted_rtos_ops.zig");
pub const pins = @import("ra8_esp_hosted_pins.zig");
pub const fmt = @import("ra8_esp_hosted_fmt.zig");
pub const log = @import("ra8_esp_hosted_log.zig");
pub const osi_absent = @import("ra8_esp_hosted_osi_absent.zig");
pub const sdio = @import("ra8_esp_hosted_sdio.zig");
pub const rom_loader = @import("c6_rom_loader.zig");
pub const mdl_service = @import("c6_mdl_service.zig");
pub const spi = @import("ra8_esp_hosted_spi.zig");
pub const spi_socket_bridge = @import("spi_socket_bridge.zig");
pub const gpio_edge = @import("ra8_esp_hosted_gpio_edge.zig");
pub const gpio = @import("ra8_esp_hosted_gpio.zig");
pub const rtos_pool = @import("ra8_esp_hosted_rtos_pool.zig");
pub const rtos_sync = @import("ra8_esp_hosted_rtos_sync.zig");
pub const rtos = @import("ra8_esp_hosted_rtos.zig");
pub const osi = @import("ra8_esp_hosted_osi.zig");
pub const port = @import("ra8_esp_hosted_port.zig");
pub const c6link = @import("ra8_esp_hosted_c6link.zig");

test {
    const std = @import("std");
    std.testing.refAllDecls(esp_hosted_unit_tests);
    _ = sdio;
    _ = rom_loader;
    _ = mdl_service;
    _ = spi;
    _ = spi_socket_bridge;
}

const esp_hosted_unit_tests = struct {
    const std = @import("std");

    test "pins maps P006 to IRQ11 and P402 to unrouted" {
        try std.testing.expectEqual(@as(u8, 11), pins.ra8_esp_hosted_pin_irq_num(0x0006));
        try std.testing.expectEqual(@as(u8, 14), pins.ra8_esp_hosted_pin_irq_num(0x0804));
        try std.testing.expectEqual(@as(u8, 0xFF), pins.ra8_esp_hosted_pin_irq_num(0x0402));
    }

    test "fmt utoa formats decimal and hex bounds safely" {
        var buf: [32]u8 = @splat(0);
        const dec_len = fmt.fmtUtoa(&buf, 4294967295, 10, false);
        try std.testing.expectEqual(@as(u8, 10), dec_len);
        try std.testing.expectEqualStrings("4294967295", buf[0..dec_len]);

        const hex_len = fmt.fmtUtoa(&buf, 0xCAFE, 16, true);
        try std.testing.expectEqual(@as(u8, 4), hex_len);
        try std.testing.expectEqualStrings("CAFE", buf[0..hex_len]);

        try std.testing.expectEqual(@as(u8, 0), fmt.fmtUtoa(null, 1, 10, false));
        try std.testing.expectEqual(@as(u8, 0), fmt.fmtUtoa(&buf, 1, 1, false));
    }

    test "rtos ms_to_ticks and spin_iters arithmetic" {
        try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), rtos.rtosMsToTicks(-1));
        try std.testing.expectEqual(@as(u32, 0), rtos.rtosMsToTicks(0));
        try std.testing.expectEqual(@as(u32, 25), rtos.rtosMsToTicks(25));

        try std.testing.expectEqual(@as(u32, 0), rtos.rtosUsSpinIters(0, 10));
        try std.testing.expectEqual(@as(u32, 0), rtos.rtosUsSpinIters(1_000_000_000, 0));
        try std.testing.expectEqual(@as(u32, 2500), rtos.rtosUsSpinIters(1_000_000_000, 10));
    }

    test "port pins check rejects duplicates and sentinel" {
        try std.testing.expectEqual(@as(u16, 0), port.portPinsCheck());
        try std.testing.expect(port.portPinsCheckValues(0x0101, 0x0101, 0x0102) != 0);
        try std.testing.expect(port.portPinsCheckValues(0xFFFF, 0x0101, 0x0102) != 0);
    }
};
