//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Full `stb_image.h` C-ABI shim (PNG, JPEG, GIF, BMP) backed by `ra8_zig_imgdec`.

comptime {
    _ = @import("stb_image_compat_core.zig").exports(true);
}
