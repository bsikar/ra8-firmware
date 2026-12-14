// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Cross-target Zig port of `libs/if_stub/tests/{clock,gpio,rng,uart}_stub_smoke.c`.
//! Verifies that the stub adapter headers compile standalone via translate-c
//! and pin their expected C ABI layouts on host and freestanding targets.

const std = @import("std");
const c = @import("c");
const clock_stub_abi = @import("clock_stub_abi");

comptime {
    // clock_stub_smoke
    if (c.K_FW_CLOCK_MODULE_KIND_COUNT != 20) @compileError("clock module-kind count drifted");
    if (@sizeOf(clock_stub_abi.Row) != 8) @compileError("clock stub row size drifted");
    if (@offsetOf(clock_stub_abi.Row, "rate_hz") != 0) @compileError("clock stub row offset drifted");

    // gpio_stub_smoke
    if (c.K_FW_GPIO_DIRECTION_COUNT != 3) @compileError("gpio direction enum drifted");
    if (c.K_FW_GPIO_PULL_COUNT != 3) @compileError("gpio pull enum drifted");
    if (@sizeOf(c.fw_gpio_pin_cfg_t) != 2) @compileError("gpio pin cfg size drifted");
    if (@offsetOf(c.fw_gpio_pin_cfg_t, "direction") != 0) @compileError("gpio direction offset drifted");
    if (@offsetOf(c.fw_gpio_pin_cfg_t, "pull") != 1) @compileError("gpio pull offset drifted");
    if (@offsetOf(c.fw_gpio_t, "iface") != 0) @compileError("gpio handle iface offset drifted");
    if (@offsetOf(c.fw_gpio_t, "ctx") != @sizeOf(?*const c.fw_gpio_iface_t)) {
        @compileError("gpio handle ctx offset drifted");
    }
    if (@offsetOf(c.fw_gpio_t, "bound") != @sizeOf(?*const c.fw_gpio_iface_t) + @sizeOf(?*anyopaque)) {
        @compileError("gpio handle bound offset drifted");
    }

    // rng_stub_smoke
    if (@offsetOf(c.fw_rng_t, "iface") != 0) @compileError("rng handle iface offset drifted");
    if (@offsetOf(c.fw_rng_t, "ctx") != @sizeOf(?*const c.fw_rng_iface_t)) {
        @compileError("rng handle ctx offset drifted");
    }
    if (@offsetOf(c.fw_rng_t, "bound") != @sizeOf(?*const c.fw_rng_iface_t) + @sizeOf(?*anyopaque)) {
        @compileError("rng handle bound offset drifted");
    }

    // uart_stub_smoke
    if (c.K_FW_UART_DATA_BITS_COUNT != 3) @compileError("uart data bits enum drifted");
    if (c.K_FW_UART_PARITY_COUNT != 3) @compileError("uart parity enum drifted");
    if (c.K_FW_UART_STOP_BITS_COUNT != 3) @compileError("uart stop bits enum drifted");
    if (@sizeOf(c.fw_uart_config_t) != 8) @compileError("uart config size drifted");
    if (@offsetOf(c.fw_uart_config_t, "baud") != 0) @compileError("uart baud offset drifted");
    if (@offsetOf(c.fw_uart_config_t, "data_bits") != 4) @compileError("uart data_bits offset drifted");
    if (@offsetOf(c.fw_uart_config_t, "parity") != 5) @compileError("uart parity offset drifted");
    if (@offsetOf(c.fw_uart_config_t, "stop_bits") != 6) @compileError("uart stop_bits offset drifted");
    if (@offsetOf(c.fw_uart_t, "iface") != 0) @compileError("uart handle iface offset drifted");
    if (@offsetOf(c.fw_uart_t, "ctx") != @sizeOf(?*const c.fw_uart_iface_t)) {
        @compileError("uart handle ctx offset drifted");
    }
    if (@offsetOf(c.fw_uart_t, "bound") != @sizeOf(?*const c.fw_uart_iface_t) + @sizeOf(?*anyopaque)) {
        @compileError("uart handle bound offset drifted");
    }
}

test "if_stub header contract layouts" {
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(clock_stub_abi.Row));
    try std.testing.expectEqual(@as(usize, 2), @sizeOf(c.fw_gpio_pin_cfg_t));
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(c.fw_uart_config_t));
}
