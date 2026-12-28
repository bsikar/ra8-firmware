//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MC/DC vectors for the ra8_io VFS mount-slot reset decision.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_io = @import("ra8_io");

var init_slot_unmounts: u32 = 0;

fn initSlotUnmount(mount_ctx: ?*anyopaque) callconv(.c) fw_core.err.Err {
    _ = mount_ctx;
    init_slot_unmounts += 1;
    return fw_core.err.ok;
}

const init_slot_ops: ra8_io.fsfmt.Ops = .{
    .unmount = @ptrCast(&initSlotUnmount),
};

const init_slot_fmt: ra8_io.fsfmt.Format = .{
    .name = "init_slot_fixture",
    .ops = &init_slot_ops,
};

test "vfs init_slot MC/DC" {
    var slot: ra8_io.vfs.Slot = .{
        .format = &init_slot_fmt,
        .in_use = true,
        .owned = true,
    };
    init_slot_unmounts = 0;
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.vfs.ra8_io_vfs_init_slot_test(&slot));
    try std.testing.expectEqual(@as(u32, 1), init_slot_unmounts);
    try std.testing.expect(!slot.in_use);

    slot = .{
        .format = &init_slot_fmt,
        .in_use = false,
        .owned = true,
    };
    init_slot_unmounts = 0;
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.vfs.ra8_io_vfs_init_slot_test(&slot));
    try std.testing.expectEqual(@as(u32, 0), init_slot_unmounts);

    slot = .{
        .format = &init_slot_fmt,
        .in_use = true,
        .owned = false,
    };
    init_slot_unmounts = 0;
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.vfs.ra8_io_vfs_init_slot_test(&slot));
    try std.testing.expectEqual(@as(u32, 0), init_slot_unmounts);
}
