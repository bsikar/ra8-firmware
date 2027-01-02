//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_board_ra8p1`: Zig module root for the Renesas RA8P1 (R7KA8P1KFLCAC)
//! board-support layer (zero `export fn`, zero `extern fn`).
//! Aligns `api`, `abi`, `hooks`, and `BoardHooks` exports with `ra8_board_ek_ra8d2`.

pub const api = @import("zig_api.zig");
pub const abi = api.abi;
pub const impl = @import("ra8_board_ra8p1.zig");
pub const bringup = @import("internal/bringup.zig");
pub const console = @import("internal/console.zig");
pub const identity = @import("internal/identity.zig");
pub const pins = @import("internal/pins.zig");
pub const vocab = @import("internal/vocab.zig");
pub const workloads = @import("internal/workloads.zig");
pub const hooks = @import("internal/hooks.zig");
pub const BoardHooks = hooks.BoardHooks;
pub const peripherals = @import("internal/rev1_peripherals.zig");

test "ra8_board_ra8p1 root aligns api/abi/hooks/BoardHooks contract with ra8_board_ek_ra8d2" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(@This(), "api"));
    try std.testing.expect(@hasDecl(@This(), "abi"));
    try std.testing.expect(@hasDecl(@This(), "hooks"));
    try std.testing.expect(@hasDecl(@This(), "BoardHooks"));
    try std.testing.expect(@hasDecl(api, "bringup"));
    try std.testing.expect(@hasDecl(api, "clock"));
    try std.testing.expect(@hasDecl(api, "shared_ram"));
    try std.testing.expect(@hasDecl(api, "leds"));
    try std.testing.expect(@hasDecl(api, "switches"));
    try std.testing.expect(@hasDecl(api, "console"));
    try std.testing.expect(@hasDecl(api, "panel"));
    try std.testing.expect(@hasDecl(api, "audio"));
    try std.testing.expect(@hasDecl(api, "camera"));
    try std.testing.expect(@hasDecl(api, "usb"));
    try std.testing.expect(@hasDecl(api, "pins"));
    try std.testing.expect(@hasDecl(abi, "ra8_board_bringup"));
    try std.testing.expect(@hasDecl(abi, "ra8_board_clocks_init"));
    try std.testing.expect(@hasDecl(abi, "ra8_board_shared_ram"));
    try std.testing.expect(@hasDecl(abi, "ra8_board_led_init"));
    try std.testing.expect(@hasDecl(abi, "ra8_board_sw_init"));
    try std.testing.expect(@hasDecl(abi, "ra8_board_uart_console_init"));
}
