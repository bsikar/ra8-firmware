//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root Zig compilation unit for `ra8_c6_camera_server`.

comptime {
    _ = @import("console_abi.zig");
    _ = @import("audio_abi.zig");
    _ = @import("net_abi.zig");
    _ = @import("app_abi.zig");
}
