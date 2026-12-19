//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root Zig compilation unit for `ra8_c6_camera_server`.

comptime {
    _ = @import("console_uart.zig");
    _ = @import("audio.zig");
    _ = @import("net.zig");
    _ = @import("app.zig");
}
