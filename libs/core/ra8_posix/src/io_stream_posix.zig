//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig entry module for the raw-descriptor byte-stream member.
//! Legacy C-ABI exports are isolated in `compat_exports.zig` (deleted in W5C).

const impl = @import("io_stream_posix_impl.zig");

pub const writeLoop = impl.writeLoop;
pub const init = impl.init;
