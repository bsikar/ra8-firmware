//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig heap trap policy unit (zero `export fn`, zero `extern fn`).

pub const heap = @import("heap_sbrk");
