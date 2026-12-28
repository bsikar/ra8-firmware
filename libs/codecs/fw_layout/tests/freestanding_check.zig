//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding ARM Cortex-M85 entry point forcing full semantic analysis,
//! machine codegen, and bare-metal link of `fw_layout` with zero libc / OS /
//! heap dependencies.

const zl = @import("fw_layout");

/// Permanent bare-metal linker `_start` entry point for Cortex-M85 freestanding check.
fn entry(arena_ptr: [*]u8, arena_len: usize, xhtml_ptr: [*]const u8, xhtml_len: usize) callconv(.c) u64 {
    const res = zl.renderXhtml(arena_ptr[0..arena_len], xhtml_ptr[0..xhtml_len], .{}) catch return 0;
    return res.display_list.digest64();
}

comptime {
    @export(&entry, .{ .name = "_start" });
}
