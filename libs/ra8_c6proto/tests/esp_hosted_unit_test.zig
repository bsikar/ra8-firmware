//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone Zig unit tests for pure `ra8_c6proto` esp-hosted helpers and checks.

const std = @import("std");
const pins = @import("pins");
const fmt = @import("fmt");
const rtos = @import("rtos");
const port = @import("port");

// Minimal log/rtos-sub-module stubs needed when linking standalone test binary.
export fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}
export fn ra8_log_emit_warn(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}
export fn ra8_log_emit_info(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}
export fn ra8_log_emit_debug(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}
export fn ra8_log_emit_error_val(_: [*:0]const u8, _: [*:0]const u8, _: u32) callconv(.c) void {}
export fn ra8_esp_hosted_log_write(_: c_int, _: ?[*:0]const u8, _: ?[*:0]const u8, ...) callconv(.c) void {}
export fn priv_ra8_esp_hosted_rtos_pool_init() callconv(.c) u16 {
    return 0;
}
export fn priv_ra8_esp_hosted_rtos_pool_deinit() callconv(.c) u16 {
    return 0;
}
export fn priv_ra8_esp_hosted_rtos_sync_init() callconv(.c) u16 {
    return 0;
}
export fn priv_ra8_esp_hosted_rtos_sync_deinit() callconv(.c) u16 {
    return 0;
}
export fn priv_ra8_esp_hosted_rtos_bind_pool(_: ?*anyopaque) callconv(.c) u16 {
    return 0;
}
export fn priv_ra8_esp_hosted_rtos_bind_sync(_: ?*anyopaque) callconv(.c) u16 {
    return 0;
}
export fn priv_ra8_esp_hosted_gpio_bind(_: ?*anyopaque) callconv(.c) u16 {
    return 0;
}
export fn priv_ra8_esp_hosted_spi_bind(_: ?*anyopaque) callconv(.c) u16 {
    return 0;
}
export fn priv_ra8_esp_hosted_osi_bind_all(_: ?*anyopaque) callconv(.c) u16 {
    return 0;
}
export fn priv_ra8_esp_hosted_gpio_set_edge_poll_ms(_: u16) callconv(.c) u16 {
    return 0;
}
export fn priv_ra8_esp_hosted_spi_open(_: u8, _: u32, _: u32) callconv(.c) u16 {
    return 0;
}
export fn priv_ra8_esp_hosted_spi_close() callconv(.c) u16 {
    return 0;
}
export fn ra8_board_clock() callconv(.c) ?*const anyopaque {
    return null;
}
export fn fw_clock_rate_for(_: ?*const anyopaque, _: extern struct { kind: u8, index: u8 }, out: *u32) callconv(.c) u16 {
    out.* = 1000000000;
    return 0;
}
export var g_hosted_osi_funcs: [72]?*const anyopaque = @splat(null);
export var g_h: extern struct { funcs: ?*anyopaque } = .{ .funcs = &g_hosted_osi_funcs };
const TxShimStub = extern struct {
    ticks: u32,
    status: [6]c_uint,
    armed: [6]bool,
    calls: [6]u32,
    sleeps: u32,
    last_sleep: u32,
    relinquishes: u32,
};
export var g_ra8_esp_hosted_tx_shim: TxShimStub = std.mem.zeroes(TxShimStub);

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
