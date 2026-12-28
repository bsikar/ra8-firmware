//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Narrow ra8_io root for consumers that reach only the stream C-ABI subset.

const compat = @import("compat_exports.zig");
pub const stream = @import("ra8_io_stream.zig");
pub const stream_ram = @import("ra8_io_stream_ram.zig");

comptime {
    _ = compat.stream_exports;
}
