//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Residual `stb_image.h` C-ABI shim (PNG, GIF, BMP; JPEG excluded when the
//! dedicated JPEG backend handles JPEG) backed by `ra8_zig_imgdec`.

comptime {
    _ = @import("stb_image_compat_core.zig").exports(false);
}
