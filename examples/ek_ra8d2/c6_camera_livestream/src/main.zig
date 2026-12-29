//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Entry point for the software-JPEG C6 camera livestream.
//! Selects the local software-JPEG camera backend and delegates the shared
//! network, fw_rtos, and HTTP lifecycle to `c6_cam_app_run`.

const std = @import("std");
const camera = @import("c6_cam_camera.zig");
const server = @import("c6_camera_server");

pub const panic = std.debug.no_panic;

pub fn main() void {
    _ = server.app.run(camera.camera_ops);
}
