//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MC/DC vectors for the ra8_io VFS mount-slot reset decision.

const std = @import("std");
const c = @import("storage_api");

var s_init_slot_unmounts: u32 = 0;

fn initSlotUnmount(mount_ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    _ = mount_ctx;
    s_init_slot_unmounts += 1;
    return c.k_ra8_ok;
}

const s_init_slot_ops: c.Ra8IoFsfmtOps = .{
    .unmount = initSlotUnmount,
};

const s_init_slot_fmt: c.Ra8IoFsfmt = .{
    .name = "init_slot_fixture",
    .ops = &s_init_slot_ops,
};

test "vfs init_slot MC/DC" {
    var slot: c.VfsSlot = .{
        .format = &s_init_slot_fmt,
        .in_use = true,
        .owned = true,
    };
    s_init_slot_unmounts = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init_slot_test(&slot));
    try std.testing.expectEqual(@as(u32, 1), s_init_slot_unmounts);
    try std.testing.expect(!slot.in_use);

    slot = .{
        .format = &s_init_slot_fmt,
        .in_use = false,
        .owned = true,
    };
    s_init_slot_unmounts = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init_slot_test(&slot));
    try std.testing.expectEqual(@as(u32, 0), s_init_slot_unmounts);

    slot = .{
        .format = &s_init_slot_fmt,
        .in_use = true,
        .owned = false,
    };
    s_init_slot_unmounts = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init_slot_test(&slot));
    try std.testing.expectEqual(@as(u32, 0), s_init_slot_unmounts);
}
