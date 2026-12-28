//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Static archive root for `fw_mem`. Production logic lives in `fw_mem.zig`
//! and `internal/*.zig`; legacy C-ABI wrappers are isolated in
//! `compat_exports.zig` (to be deleted in W5C).

const std = @import("std");
const fw_mem = @import("fw_mem.zig");
const compat_exports = @import("compat_exports.zig");

comptime {
    _ = compat_exports;
}

test "fw_mem pure-Zig arena and slab entry points enforce nulls and lifecycle" {
    const testing = std.testing;
    const Err = fw_mem.Err;
    var backing: [256]u8 align(16) = @splat(0);
    var a: fw_mem.arena.Arena = undefined;
    try testing.expectEqual(Err.null_ptr.code(), fw_mem.abi.fw_arena_init(null, &backing, backing.len));
    try testing.expectEqual(Err.ok.code(), fw_mem.abi.fw_arena_init(&a, &backing, backing.len));

    var rem: u32 = 0;
    try testing.expectEqual(Err.ok.code(), fw_mem.abi.fw_arena_remaining(&a, &rem));
    try testing.expectEqual(@as(u32, 256), rem);

    var ptr: ?*anyopaque = null;
    try testing.expectEqual(Err.ok.code(), fw_mem.abi.fw_arena_carve(&a, 32, 8, &ptr));
    try testing.expect(ptr != null);

    var hw: u32 = 0;
    try testing.expectEqual(Err.ok.code(), fw_mem.abi.fw_arena_high_water(&a, &hw));
    try testing.expect(hw >= 32);
    try testing.expectEqual(Err.ok.code(), fw_mem.abi.fw_arena_reset(&a));

    var s: fw_mem.slab.Slab = undefined;
    try testing.expectEqual(Err.null_ptr.code(), fw_mem.abi.ra8_slab_init(null, &backing, backing.len, 32));
    try testing.expectEqual(Err.ok.code(), fw_mem.abi.ra8_slab_init(&s, &backing, backing.len, 32));
    var cell: ?*anyopaque = null;
    try testing.expectEqual(Err.ok.code(), fw_mem.abi.ra8_slab_alloc(&s, &cell));
    try testing.expect(cell != null);
    var free_cnt: u32 = 0;
    var total_cnt: u32 = 0;
    try testing.expectEqual(Err.ok.code(), fw_mem.abi.ra8_slab_stats(&s, &free_cnt, &total_cnt));
    try testing.expectEqual(total_cnt - 1, free_cnt);
    try testing.expectEqual(Err.ok.code(), fw_mem.abi.ra8_slab_free(&s, cell));
}
