//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Workspace package registrations for the `media` group (15 packages).

const ws = @import("workspace.zig");

const fw_audio = @import("media/fw_audio.zig");
const fw_camera = @import("media/fw_camera.zig");
const fw_camera_io = @import("media/fw_camera_io.zig");
const fw_jpeg = @import("media/fw_jpeg.zig");
const fw_keyboard = @import("media/fw_keyboard.zig");
const fw_translate = @import("media/fw_translate.zig");
const fw_epd_cal = @import("media/fw_epd_cal.zig");
const fw_fonts = @import("media/fw_fonts.zig");
const fw_gfx = @import("media/fw_gfx.zig");
const fw_ui = @import("media/fw_ui.zig");
const fw_widget = @import("media/fw_widget.zig");
const fw_layout = @import("media/fw_layout.zig");
const fw_fmt = @import("media/fw_fmt.zig");
const fw_c6link = @import("media/fw_c6link.zig");
const fw_wifi = @import("media/fw_wifi.zig");

pub const specs: []const ws.Spec = &.{
    .{ .name = "fw_audio", .root = "libs/fw_audio", .build_fn = fw_audio.build },
    .{ .name = "fw_camera", .root = "libs/fw_camera", .build_fn = fw_camera.build },
    .{ .name = "fw_camera_io", .root = "libs/fw_camera_io", .build_fn = fw_camera_io.build },
    .{ .name = "fw_jpeg", .root = "libs/fw_jpeg", .build_fn = fw_jpeg.build },
    .{ .name = "fw_keyboard", .root = "libs/fw_keyboard", .build_fn = fw_keyboard.build },
    .{ .name = "fw_translate", .root = "libs/fw_translate", .build_fn = fw_translate.build },
    .{ .name = "fw_epd_cal", .root = "libs/fw_epd_cal", .build_fn = fw_epd_cal.build },
    .{ .name = "fw_fonts", .root = "libs/fw_fonts", .build_fn = fw_fonts.build },
    .{ .name = "fw_gfx", .root = "libs/fw_gfx", .build_fn = fw_gfx.build },
    .{ .name = "fw_ui", .root = "libs/fw_ui", .build_fn = fw_ui.build },
    .{ .name = "fw_widget", .root = "libs/fw_widget", .build_fn = fw_widget.build },
    .{ .name = "fw_layout", .root = "apps/shared_libs/fw_layout", .build_fn = fw_layout.build },
    .{ .name = "fw_fmt", .root = "libs/fw_fmt", .build_fn = fw_fmt.build },
    .{ .name = "fw_c6link", .root = "libs/fw_c6link", .build_fn = fw_c6link.build },
    .{ .name = "fw_wifi", .root = "libs/fw_wifi", .build_fn = fw_wifi.build },
};
