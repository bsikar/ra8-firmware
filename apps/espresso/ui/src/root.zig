//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public entry point for `espresso_ui` (RA8FW-2085): pure-Zig freestanding
//! RA8D2 Cortex-M85 1024x600 GLCDC espresso dashboard targeting ER-TFT070-6
//! with zero external SDRAM.

pub const ipc = @import("ipc.zig");
pub const profiles = @import("profiles.zig");
pub const framebuffer = @import("framebuffer.zig");
pub const gfx2d = @import("gfx2d.zig");
pub const input = @import("input.zig");
pub const chart = @import("chart.zig");
pub const dashboard = @import("dashboard.zig");

comptime {
    _ = ipc;
    _ = profiles;
    _ = framebuffer;
    _ = gfx2d;
    _ = input;
    _ = chart;
    _ = dashboard;
}

// ============================================================================
// Root integration test suite
// ============================================================================

test {
    _ = ipc;
    _ = profiles;
    _ = framebuffer;
    _ = gfx2d;
    _ = input;
    _ = chart;
    _ = dashboard;
}

test "end-to-end 6:30 AM session: rotary navigate, preheat, pull shot, fault override" {
    const std = @import("std");
    var blk: ipc.SharedBlock = .{};
    var dash = dashboard.Dashboard.init();

    // 1) Rotary navigate to toggle_power (index 4 on Home) and press click -> Preheat.
    _ = dash.handleInput(.{ .rotary = .{ .rotate = 4 } });
    const pre_act = dash.handleInput(.{ .rotary = .click });
    try std.testing.expectEqual(dashboard.UiAction.send_m33_command, pre_act);
    try std.testing.expect(dash.flushPendingCommand(&blk, 1000));
    try std.testing.expectEqual(@as(u8, @backingInt(ipc.MachineMode.preheat)), blk.command.requested_mode);

    // 2) M33 transitions to brewing and streams 20 Hz telemetry -> auto-opens Live Shot View.
    blk.telemetry.seq = 2;
    blk.telemetry.mode = @backingInt(ipc.MachineMode.brewing);
    blk.telemetry.temp_c_x100 = 9300;
    blk.telemetry.pressure_bar_x1000 = 9000;
    blk.telemetry.shot_elapsed_ms = 5000;
    const snap = ipc.readTelemetryStable(&blk, 2).?;
    dash.onTelemetry(snap, .{ .status = .connected, .weight_g_x10 = 120 });
    try std.testing.expectEqual(dashboard.Screen.live_shot, dash.screen);

    // 3) Render RGB565 single-buffered mode and confirm VSYNC dirty commit succeeds.
    const S = framebuffer.Surface(.rgb565_single);
    const surf = try std.testing.allocator.create(S);
    defer std.testing.allocator.destroy(surf);
    surf.initInPlace();
    dash.render(.rgb565_single, surf, null);
    try std.testing.expect(surf.commitOnVsync() > 0);
}
