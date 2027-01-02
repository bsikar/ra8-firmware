//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig entry module for the raw-descriptor byte-stream member.

const impl = @import("io_stream_posix_impl.zig");

pub const writeLoop = impl.writeLoop;
pub const init = impl.init;
