//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI exports for `ra8_zig_npu` (initial scaffold).

pub export fn ra8_zig_npu_version_major() callconv(.c) u32 {
    return 0;
}
