//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Entry point for the software-JPEG C6 camera livestream.
//! Selects the local software-JPEG camera backend and delegates the shared
//! network, ThreadX, and HTTP lifecycle to `c6_cam_app_run`.

const std = @import("std");
const camera = @import("c6_cam_camera.zig");

pub const panic = std.debug.no_panic;

comptime {
    _ = camera;
}

extern fn c6_cam_app_run() callconv(.c) i32;

pub export fn main() callconv(.c) void {
    _ = c6_cam_app_run();
}
