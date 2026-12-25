// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Cross-target pure-Zig smoke test for `libs/core/if_stub`.
//! Pins the peripheral facade ABI contract layouts on host and freestanding targets.

const std = @import("std");
const fw_if_api = @import("fw_if_api");
const clock_stub_abi = @import("clock_stub_unit");

comptime {
    // clock_stub_smoke
    if (fw_if_api.clock.ModuleKind.count != 20) @compileError("clock module-kind count drifted");
    if (@sizeOf(clock_stub_abi.Row) != 8) @compileError("clock stub row size drifted");
    if (@offsetOf(clock_stub_abi.Row, "rate_hz") != 0) @compileError("clock stub row offset drifted");

    // gpio_stub_smoke
    if (fw_if_api.gpio.Direction.count != 3) @compileError("gpio direction enum drifted");
    if (fw_if_api.gpio.Pull.count != 3) @compileError("gpio pull enum drifted");
    if (@sizeOf(fw_if_api.gpio.PinCfg) != 2) @compileError("gpio pin cfg size drifted");
    if (@offsetOf(fw_if_api.gpio.PinCfg, "direction") != 0) @compileError("gpio direction offset drifted");
    if (@offsetOf(fw_if_api.gpio.PinCfg, "pull") != 1) @compileError("gpio pull offset drifted");
    if (@offsetOf(fw_if_api.gpio.Gpio, "iface") != 0) @compileError("gpio handle iface offset drifted");
    if (@offsetOf(fw_if_api.gpio.Gpio, "ctx") != @sizeOf(?*const fw_if_api.gpio.Iface)) {
        @compileError("gpio handle ctx offset drifted");
    }
    if (@offsetOf(fw_if_api.gpio.Gpio, "bound") != @sizeOf(?*const fw_if_api.gpio.Iface) + @sizeOf(?*anyopaque)) {
        @compileError("gpio handle bound offset drifted");
    }

    // rng_stub_smoke
    if (@offsetOf(fw_if_api.rng.Rng, "iface") != 0) @compileError("rng handle iface offset drifted");
    if (@offsetOf(fw_if_api.rng.Rng, "ctx") != @sizeOf(?*const fw_if_api.rng.Iface)) {
        @compileError("rng handle ctx offset drifted");
    }
    if (@offsetOf(fw_if_api.rng.Rng, "bound") != @sizeOf(?*const fw_if_api.rng.Iface) + @sizeOf(?*anyopaque)) {
        @compileError("rng handle bound offset drifted");
    }

    // uart_stub_smoke
    if (fw_if_api.uart.DataBits.count != 3) @compileError("uart data bits enum drifted");
    if (fw_if_api.uart.Parity.count != 3) @compileError("uart parity enum drifted");
    if (fw_if_api.uart.StopBits.count != 3) @compileError("uart stop bits enum drifted");
    if (@sizeOf(fw_if_api.uart.Config) != 8) @compileError("uart config size drifted");
    if (@offsetOf(fw_if_api.uart.Config, "baud") != 0) @compileError("uart baud offset drifted");
    if (@offsetOf(fw_if_api.uart.Config, "data_bits") != 4) @compileError("uart data_bits offset drifted");
    if (@offsetOf(fw_if_api.uart.Config, "parity") != 5) @compileError("uart parity offset drifted");
    if (@offsetOf(fw_if_api.uart.Config, "stop_bits") != 6) @compileError("uart stop_bits offset drifted");
    if (@offsetOf(fw_if_api.uart.Uart, "iface") != 0) @compileError("uart handle iface offset drifted");
    if (@offsetOf(fw_if_api.uart.Uart, "ctx") != @sizeOf(?*const fw_if_api.uart.Iface)) {
        @compileError("uart handle ctx offset drifted");
    }
    if (@offsetOf(fw_if_api.uart.Uart, "bound") != @sizeOf(?*const fw_if_api.uart.Iface) + @sizeOf(?*anyopaque)) {
        @compileError("uart handle bound offset drifted");
    }
}

test "if_stub header contract layouts" {
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(clock_stub_abi.Row));
    try std.testing.expectEqual(@as(usize, 2), @sizeOf(fw_if_api.gpio.PinCfg));
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(fw_if_api.uart.Config));
}
