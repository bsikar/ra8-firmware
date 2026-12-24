//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const fs = @import("fw_fs");

test "public sector role accessors match the exposed arena pointers" {
    const ab = fs.fat_bytes;
    const w = ab.priv_sec_walk();
    const io = ab.priv_sec_io();
    try std.testing.expectEqual(@as([*]u8, ab.walk_sector), w);
    try std.testing.expectEqual(@as([*]u8, ab.io_sector), io);
    try std.testing.expect(ab.fat_sector != ab.fat2_sector);
    try std.testing.expect(w != io);
}

comptime {
    _ = @import("fs_walker_fake.zig");
}
