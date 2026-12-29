//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The four-role sector arena: one static max-sector buffer per role
//! (walk, fat, fat2, io), handed out by the `sec_*` accessors. The
//! role semantics and liveness rules live in `ra8_fs_fat_bytes_internal`;
//! storage is static and program-wide, single-threaded like every other
//! fw_fs module-state holder. //! (RA8FW-1137); the test suites bind their role buffers straight onto
//! these rows instead of faking the accessors.

const c = @import("standalone_fs_types.zig");

/// Row indices mirror `ra8_fs_sec_role_t` in ra8_fs_fat_types_internal
/// (walk = 0, fat = 1, fat2 = 2, io = 3; `fs_sec_roles` = 4).
const role_count: usize = 4;
const sector_max: usize = c.ra8_fs_sector_max;

/// One row per role, each `ra8_fs_sector_max` wide.
pub var sector_arena: [role_count][sector_max]u8 = @splat(@splat(0));

/// Walk-role buffer: directory scans and entry read-modify-write.
pub const walk_sector: *[sector_max]u8 = &sector_arena[0];

/// FAT-role buffer: the sector holding the FAT entry under work.
pub const fat_sector: *[sector_max]u8 = &sector_arena[1];

/// FAT12-straddle buffer: the sector following the FAT-role one.
pub const fat2_sector: *[sector_max]u8 = &sector_arena[2];

/// io-role buffer: leaf data and bitmap sector transfers.
pub const io_sector: *[sector_max]u8 = &sector_arena[3];

pub fn sec_walk() [*]u8 {
    return &sector_arena[0];
}

fn sec_fat() [*]u8 {
    return &sector_arena[1];
}

fn sec_fat2() [*]u8 {
    return &sector_arena[2];
}

pub fn sec_io() [*]u8 {
    return &sector_arena[3];
}

test "sector arena serves four distinct, stable role buffers" {
    const std = @import("std");
    const w = sec_walk();
    const f = sec_fat();
    const f2 = sec_fat2();
    const io = sec_io();
    try std.testing.expect(w != f);
    try std.testing.expect(f != f2);
    try std.testing.expect(f2 != io);
    try std.testing.expect(w != io);
    try std.testing.expectEqual(w, sec_walk());
    try std.testing.expectEqual(f, sec_fat());
    try std.testing.expectEqual(f2, sec_fat2());
    try std.testing.expectEqual(io, sec_io());
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const std = @import("std");
    const fs = @import("root.zig");

    test "public sector role accessors match the exposed arena pointers" {
        const ab = fs.fat_bytes;
        const w = ab.sec_walk();
        const io = ab.sec_io();
        try std.testing.expectEqual(@as([*]u8, ab.walk_sector), w);
        try std.testing.expectEqual(@as([*]u8, ab.io_sector), io);
        try std.testing.expect(ab.fat_sector != ab.fat2_sector);
        try std.testing.expect(w != io);
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};
