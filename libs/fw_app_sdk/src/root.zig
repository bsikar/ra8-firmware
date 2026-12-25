//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding Zig `.fwapp` SDK (`RA8FW-1807`).
//! Zero-heap, pure freestanding Zig targeting ARMv8-M Cortex-M85 & host tests.

pub const manifest = @import("manifest.zig");
pub const syscall = @import("syscall.zig");
pub const gfx = @import("gfx.zig");
pub const input = @import("input.zig");
pub const storage = @import("storage.zig");

pub const apps = struct {
    pub const calculator = @import("apps/calculator.zig");
    pub const game_2048 = @import("apps/game_2048.zig");
    pub const pomodoro = @import("apps/pomodoro.zig");
    pub const hex_viewer = @import("apps/hex_viewer.zig");
};

test {
    _ = manifest;
    _ = gfx;
    _ = input;
    _ = storage;
    _ = apps.calculator;
    _ = apps.game_2048;
    _ = apps.pomodoro;
    _ = apps.hex_viewer;
}
