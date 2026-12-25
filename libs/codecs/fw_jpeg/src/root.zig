//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Export surface of the `fw_jpeg` archive.
//!
//! The library has three exported API modules and a Zig static library has one
//! root, so this file exists only to pull them in. Nothing else belongs here.

comptime {
    _ = @import("jpeg_imgdec.zig");
    _ = @import("jpeg_encode.zig");
    _ = @import("jpeg_decode.zig");
}
