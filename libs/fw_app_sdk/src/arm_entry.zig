//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding Cortex-M85 compilation anchor for `fw_app_sdk` and all four
//! sample apps (Calculator, 2048, Pomodoro, Hex Viewer). Verified by
//! `zig build arm-check`.

const sdk = @import("fw_app_sdk");

const TargetHost = sdk.syscall.Client(&sdk.syscall.targetTrap);

var g_calc: sdk.apps.calculator.Calculator = .{};
var g_2048: sdk.apps.game_2048.Game2048 = .{};
var g_pomo: sdk.apps.pomodoro.Pomodoro = .{};
var g_hex: sdk.apps.hex_viewer.HexViewer = .{};

pub export fn ra8_sdk_arm_anchor_step(which: u32) callconv(.c) u32 {
    const res = switch (which) {
        0 => g_calc.step(TargetHost),
        1 => g_2048.step(TargetHost),
        2 => g_pomo.step(TargetHost),
        3 => g_hex.step(TargetHost),
        else => TargetHost.watchdogCheckin(which),
    };
    res catch return 1;
    return 0;
}
