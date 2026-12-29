//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `free_chain`: release a FAT cluster chain back to the volume.
//!
//! Each cluster's link is read before the entry is cleared, the free count
//! is credited and the allocation hint pulled back so the freed space is the
//! next thing handed out. The walk stops at an end-of-chain marker or at the
//! first value outside the data region. The FAT reader and writer, the
//! free-count cache and the hint stay in C, called via direct Zig module imports.
//!
//! Bounded loop: a chain can't be longer than `count_of_clusters`, so a
//! longer walk is a cycle and returns `ra8_err_protocol_error`.

const c = @import("standalone_fs_types.zig");
const fs_alloc = @import("ra8_fs_alloc.zig");
const fs_fat_entry = @import("ra8_fs_fat_entry.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");

const Mount = c.FsMount;
pub const ok: u16 = c.ra8_ok;
pub const err_protocol: u16 = c.ra8_err_protocol_error;

const first_data: u32 = @intCast(c.cluster_first_data);
const cluster_free: u32 = @intCast(c.cluster_free);

/// True when `clus` names a cluster in the data region.
fn inData(m: *const Mount, clus: u32) bool {
    return clus >= first_data and (clus - first_data) < m.count_of_clusters;
}

/// Free every cluster in the chain that starts at `start`.
pub fn free_chain(m: *const Mount, start: u32) u16 {
    var cur = start;
    var guard: u32 = 0;
    while (inData(m, cur)) {
        var next: u32 = 0;
        var err = fs_fat_entry.fat_get(m, cur, &next);
        if (err != ok) return err;
        err = fs_fat_entry.fat_set(m, cur, cluster_free);
        if (err != ok) return err;
        fs_alloc.free_count_gave(m, 1);
        fs_alloc.alloc_hint_lower(m, cur);
        if (fs_prim.is_eoc(m, next)) break;
        cur = next;
        guard += 1;
        if (guard > m.count_of_clusters) return err_protocol;
    }
    return ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // free_chain (RA8FW-757) against the walker fakes' 32-entry FAT.

    const std = @import("std");
    const fs = @import("root.zig");
    const fc = fs.free_chain;
    const al = fs.alloc;
    const fake = @import("fs_walker_fake.zig");

    const fat32 = fs.c.FsType.fat32;
    const eoc: u32 = 0x0FFF_FFFF;

    fn setup(clusters: u32) void {
        fake.reset(fat32);
        fake.mount_store.count_of_clusters = clusters;
    }

    test "frees a three-cluster chain and credits each one" {
        setup(20);
        al.alloc_state_bind(fake.mount());
        al.free_count_cache(fake.mount(), 10);
        al.alloc_hint_set(fake.mount(), 100);
        fake.fat[5] = 9;
        fake.fat[9] = 4;
        fake.fat[4] = eoc;
        try std.testing.expectEqual(fc.ok, fc.free_chain(fake.mount(), 5));
        try std.testing.expectEqual(@as(u32, 0), fake.fat[5]);
        try std.testing.expectEqual(@as(u32, 0), fake.fat[9]);
        try std.testing.expectEqual(@as(u32, 0), fake.fat[4]);
        try std.testing.expectEqual(@as(u32, 13), al.free_count_peek(fake.mount()));
        try std.testing.expectEqual(@as(u32, 4), al.alloc_hint_get(fake.mount()));
        al.alloc_state_release(fake.mount());
    }

    test "start outside the data region frees nothing" {
        setup(20);
        al.alloc_state_bind(fake.mount());
        al.free_count_cache(fake.mount(), 7);
        al.alloc_hint_set(fake.mount(), 100);
        try std.testing.expectEqual(fc.ok, fc.free_chain(fake.mount(), 0));
        try std.testing.expectEqual(fc.ok, fc.free_chain(fake.mount(), 1));
        try std.testing.expectEqual(fc.ok, fc.free_chain(fake.mount(), 22));
        try std.testing.expectEqual(@as(u32, 0), fake.fat_reads);
        try std.testing.expectEqual(@as(u32, 7), al.free_count_peek(fake.mount()));
        al.alloc_state_release(fake.mount());
    }

    test "a link past the data region ends the walk after that cluster" {
        setup(10);
        al.alloc_state_bind(fake.mount());
        al.free_count_cache(fake.mount(), 5);
        al.alloc_hint_set(fake.mount(), 100);
        fake.fat[3] = 30;
        try std.testing.expectEqual(fc.ok, fc.free_chain(fake.mount(), 3));
        try std.testing.expectEqual(@as(u32, 1), fake.fat_sets);
        try std.testing.expectEqual(@as(u32, 6), al.free_count_peek(fake.mount()));
        try std.testing.expectEqual(@as(u32, 3), al.alloc_hint_get(fake.mount()));
        al.alloc_state_release(fake.mount());
    }

    test "a chain that loops back trips the guard" {
        setup(4);
        al.alloc_state_bind(fake.mount());
        al.free_count_cache(fake.mount(), 0);
        al.alloc_hint_set(fake.mount(), 100);
        fake.fat[2] = 3;
        fake.fat[3] = 4;
        fake.fat[4] = 5;
        fake.fat[5] = 2;
        // Clusters 2..5 are freed, the loop returns to 2 (now free), and the
        // fifth step outruns the four-cluster volume, which only a cycle can do.
        try std.testing.expectEqual(fc.err_protocol, fc.free_chain(fake.mount(), 2));
        // Five credits on a four-cluster volume: the real counter clamps.
        try std.testing.expectEqual(@as(u32, 4), al.free_count_peek(fake.mount()));
        try std.testing.expectEqual(@as(u32, 2), al.alloc_hint_get(fake.mount()));
        al.alloc_state_release(fake.mount());
    }

    test "read error stops before anything is freed" {
        setup(20);
        al.alloc_state_bind(fake.mount());
        al.free_count_cache(fake.mount(), 7);
        fake.fat[5] = eoc;
        fake.fat_err = fs.c.ra8_err_hw_error;
        try std.testing.expectEqual(@as(u16, fs.c.ra8_err_hw_error), fc.free_chain(fake.mount(), 5));
        try std.testing.expectEqual(@as(u32, 0), fake.fat_sets);
        try std.testing.expectEqual(@as(u32, 7), al.free_count_peek(fake.mount()));
        al.alloc_state_release(fake.mount());
    }

    test "write error is returned and the cluster is not credited" {
        setup(20);
        al.alloc_state_bind(fake.mount());
        al.free_count_cache(fake.mount(), 7);
        al.alloc_hint_set(fake.mount(), 100);
        fake.fat[5] = eoc;
        fake.fat_set_err = fs.c.ra8_err_hw_error;
        try std.testing.expectEqual(@as(u16, fs.c.ra8_err_hw_error), fc.free_chain(fake.mount(), 5));
        try std.testing.expectEqual(@as(u32, 7), al.free_count_peek(fake.mount()));
        try std.testing.expectEqual(@as(u32, 100), al.alloc_hint_get(fake.mount()));
        al.alloc_state_release(fake.mount());
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};
