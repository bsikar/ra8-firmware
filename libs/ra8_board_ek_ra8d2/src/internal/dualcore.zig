//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The CPU0 <-> CPU1 shared SRAM window, described rather than programmed.
//! The boot MPU is what actually marks the window Normal non-cacheable, and it
//! only does so under `RA8_BOOT_ENABLE_CACHE_MPU`, so the descriptor reports
//! the flag the running build was compiled with instead of a constant `true`.

const build_config = @import("build_config");
const vocab = @import("vocab.zig");

pub const Err = vocab.Err;

/// Where the shared window sits and how far it runs.
pub const Window = struct {
    pub const base: usize = 0x2210_0000;
    pub const size_bytes: u32 = 0x9_0000;
};

/// `ra8_board_shared_ram_t`.
pub const SharedRam = extern struct {
    base: ?*anyopaque,
    size_bytes: u32,
    non_cacheable: bool,
};

/// Whether this build's boot MPU marks the window Normal non-cacheable.
pub const non_cacheable: bool = build_config.boot_cache_mpu;

/// Fill @p out with the shared-window descriptor.
pub fn describe(out: ?*SharedRam) u32 {
    const dst = out orelse return Err.null_ptr;
    dst.* = .{
        .base = @ptrFromInt(Window.base),
        .size_bytes = Window.size_bytes,
        .non_cacheable = non_cacheable,
    };
    return Err.ok;
}

// --- tests ---

const std = @import("std");
const dualcore = @This();

test "a null out is refused" {
    try std.testing.expectEqual(dualcore.Err.null_ptr, dualcore.describe(null));
}

test "the window starts at SRAM2" {
    var out: dualcore.SharedRam = undefined;
    try std.testing.expectEqual(dualcore.Err.ok, dualcore.describe(&out));
    try std.testing.expectEqual(@as(usize, 0x2210_0000), @intFromPtr(out.base.?));
}

test "the window is 576 KiB" {
    var out: dualcore.SharedRam = undefined;
    _ = dualcore.describe(&out);
    try std.testing.expectEqual(@as(u32, 0x9_0000), out.size_bytes);
    try std.testing.expectEqual(@as(u32, 576 * 1024), out.size_bytes);
}

test "the window ends where CPU1's private bank begins" {
    var out: dualcore.SharedRam = undefined;
    _ = dualcore.describe(&out);
    const end = @intFromPtr(out.base.?) + out.size_bytes;
    try std.testing.expectEqual(@as(usize, 0x2219_0000), end);
}

test "without the boot cache MPU the descriptor promises nothing" {
    var out: dualcore.SharedRam = undefined;
    _ = dualcore.describe(&out);
    try std.testing.expectEqual(dualcore.non_cacheable, out.non_cacheable);
    try std.testing.expectEqual(false, out.non_cacheable);
}
