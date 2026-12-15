//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive entry exporting NimBLE C-ABI compatibility symbols (`nimble_compat`)
//! and the fixed-SRAM allocator (`nimble_port_alloc`).

comptime {
    _ = @import("nimble_compat.zig");
    _ = @import("nimble_port_alloc.zig");
}
