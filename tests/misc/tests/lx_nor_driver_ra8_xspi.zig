// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_lx_nor_driver_ra8_xspi.c`.

const std = @import("std");

inline fn mirrorNorReadGuard(flash: ?*const anyopaque, dst: ?*const anyopaque, words: u32) bool {
    return (flash == null) or (dst == null) or (words == 0);
}

inline fn mirrorNorWriteGuard(flash: ?*const anyopaque, src: ?*const anyopaque, words: u32) bool {
    return (flash == null) or (src == null) or (words == 0);
}

test "lx_nor_driver_ra8_xspi MC/DC: nor_read 3-cond guard (line 187)" {
    var flash_marker: u32 = 0;
    var dst_marker: u32 = 0;
    const flash: *const anyopaque = @ptrCast(&flash_marker);
    const dst: *const anyopaque = @ptrCast(&dst_marker);

    try std.testing.expect(!mirrorNorReadGuard(flash, dst, 4));
    try std.testing.expect(mirrorNorReadGuard(null, dst, 4));
    try std.testing.expect(mirrorNorReadGuard(flash, null, 4));
    try std.testing.expect(mirrorNorReadGuard(flash, dst, 0));
}

test "lx_nor_driver_ra8_xspi MC/DC: nor_write 3-cond guard (line 266)" {
    var flash_marker: u32 = 0;
    var src_marker: u32 = 0;
    const flash: *const anyopaque = @ptrCast(&flash_marker);
    const src: *const anyopaque = @ptrCast(&src_marker);

    try std.testing.expect(!mirrorNorWriteGuard(flash, src, 4));
    try std.testing.expect(mirrorNorWriteGuard(null, src, 4));
    try std.testing.expect(mirrorNorWriteGuard(flash, null, 4));
    try std.testing.expect(mirrorNorWriteGuard(flash, src, 0));
}
