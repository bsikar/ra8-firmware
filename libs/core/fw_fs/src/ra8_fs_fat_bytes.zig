//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The four-role sector arena: one static max-sector buffer per role
//! (walk, fat, fat2, io), handed out by the `priv_sec_*` accessors. The
//! role semantics and liveness rules live in `ra8_fs_fat_bytes_internal.h`;
//! storage is static and program-wide, single-threaded like every other
//! fw_fs module-state holder. //! (RA8FW-1137); the test suites bind their role buffers straight onto
//! these rows instead of faking the accessors.

const c = @import("fs_api.zig");

/// Row indices mirror `ra8_fs_sec_role_t` in ra8_fs_fat_types_internal.h
/// (walk = 0, fat = 1, fat2 = 2, io = 3; `k_fs_sec_roles` = 4).
const role_count: usize = 4;
const sector_max: usize = c.k_ra8_fs_sector_max;

/// One row per role, each `k_ra8_fs_sector_max` wide.
pub var s_sec_arena: [role_count][sector_max]u8 = @splat(@splat(0));

/// Walk-role buffer: directory scans and entry read-modify-write.
pub const walk_sector: *[sector_max]u8 = &s_sec_arena[0];

/// FAT-role buffer: the sector holding the FAT entry under work.
pub const fat_sector: *[sector_max]u8 = &s_sec_arena[1];

/// FAT12-straddle buffer: the sector following the FAT-role one.
pub const fat2_sector: *[sector_max]u8 = &s_sec_arena[2];

/// io-role buffer: leaf data and bitmap sector transfers.
pub const io_sector: *[sector_max]u8 = &s_sec_arena[3];

pub fn priv_sec_walk() callconv(.c) [*]u8 {
    return &s_sec_arena[0];
}

fn priv_sec_fat() callconv(.c) [*]u8 {
    return &s_sec_arena[1];
}

fn priv_sec_fat2() callconv(.c) [*]u8 {
    return &s_sec_arena[2];
}

pub fn priv_sec_io() callconv(.c) [*]u8 {
    return &s_sec_arena[3];
}

test "sector arena serves four distinct, stable role buffers" {
    const std = @import("std");
    const w = priv_sec_walk();
    const f = priv_sec_fat();
    const f2 = priv_sec_fat2();
    const io = priv_sec_io();
    try std.testing.expect(w != f);
    try std.testing.expect(f != f2);
    try std.testing.expect(f2 != io);
    try std.testing.expect(w != io);
    try std.testing.expectEqual(w, priv_sec_walk());
    try std.testing.expectEqual(f, priv_sec_fat());
    try std.testing.expectEqual(f2, priv_sec_fat2());
    try std.testing.expectEqual(io, priv_sec_io());
}
