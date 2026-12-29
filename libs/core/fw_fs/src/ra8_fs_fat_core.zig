//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FAT value primitives and the cluster allocator: the little-endian 32/64-bit
//! field writers, the byte-compare, the end-of-chain write selector, and the
//! free-cluster scan behind `alloc_cluster()`.
//!
//! The FAT entry get/set layer and its FAT12 straddle helpers moved to the
//! entry module (RA8FW-1098), and the readers, the 16-bit writer, the byte
//! fill/copy, and the sector backends live in the primitive module (RA8FW-1097).
//!
//! The allocator scans at most `count_of_clusters` entries starting from the
//! allocation hint, wrapping once, and takes the first free entry. No
//! allocation: state lives in the mount and the allocator-state module.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_alloc = @import("ra8_fs_alloc.zig");
const fs_fat_entry = @import("ra8_fs_fat_entry.zig");

const Mount = c.FsMount;
const ok: u16 = c.ra8_ok;
const err_no_mem: u16 = c.ra8_err_no_mem;
const first_data: u32 = c.cluster_first_data;
const cluster_free: u32 = c.cluster_free;

/// Write a little-endian 32-bit field.
pub fn wr32(p: [*]u8, v: u32) void {
    p[0] = @truncate(v);
    p[1] = @truncate(v >> 8);
    p[2] = @truncate(v >> 16);
    p[3] = @truncate(v >> 24);
}

/// Write a little-endian 64-bit field.
pub fn wr64(p: [*]u8, v: u64) void {
    wr32(p, @truncate(v));
    wr32(p + 4, @truncate(v >> 32));
}

/// Byte compare: 1 when the first `n` bytes match, 0 otherwise.
pub fn byte_equal(a: [*]const u8, b: [*]const u8, n: u32) bool {
    return std.mem.eql(u8, a[0..n], b[0..n]);
}

/// The value written to terminate a cluster chain on this FAT type.
pub fn eoc_write(m: *const Mount) u32 {
    if (m.type == c.ra8_fs_type_fat12) return c.cluster_eoc_write_fat12;
    if (m.type == c.ra8_fs_type_fat16) return c.cluster_eoc_write_fat16;
    if (m.type == c.ra8_fs_type_exfat) return c.cluster_eoc_write_exfat;
    return c.cluster_eoc_write_fat32;
}

/// Clamp the next-free hint into the data clusters: anything at or past the
/// end of the volume restarts the scan at the first data cluster. A hint
/// below 2 wraps in unsigned arithmetic and fails the same test, so no
/// second condition is needed.
fn allocStart(m: *const Mount, hint: u32) u32 {
    if (hint -% first_data >= m.count_of_clusters) return first_data;
    return hint;
}

/// Allocate one free cluster: scan from the hint, wrapping once over the
/// whole data region, and take the first free entry.
pub fn alloc_cluster(m: *const Mount, out_cluster: *u32) u16 {
    const past_end: u64 = @as(u64, first_data) + m.count_of_clusters;
    var cur: u64 = allocStart(m, fs_alloc.alloc_hint_get(m));
    var seen: u32 = 0;
    while (seen < m.count_of_clusters) : (seen += 1) {
        const c32: u32 = @intCast(cur);
        var v: u32 = 0;
        const err = fs_fat_entry.fat_get(m, c32, &v);
        if (err != ok) return err;
        if (v == cluster_free) {
            out_cluster.* = c32;
            const next_hint: u32 = if (cur + 1 >= past_end) first_data else @intCast(cur + 1);
            fs_alloc.alloc_hint_set(m, next_hint);
            fs_alloc.free_count_took(m, 1);
            return ok;
        }
        cur += 1;
        if (cur >= past_end) cur = first_data;
    }
    return err_no_mem;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // Host tests for `ra8_fs_fat_core.zig`: the little-endian 32/64-bit
    // writers, the byte-compare, the end-of-chain write selector, and the
    // free-cluster allocator's scan order (hint clamp, skip, wrap, full-volume
    // exhaustion). The FAT entry reader is the walker fake's array-backed stub.

    const fs = @import("root.zig");
    const fake = @import("fs_walker_fake.zig");

    const ut_ok: u16 = 0;
    const ut_err_no_mem: u16 = c.ra8_err_no_mem;
    const ut_first_data: u32 = 2;

    fn mount4() *c.FsMount {
        fake.reset(c.ra8_fs_type_fat16);
        const m = @constCast(fake.mount());
        fs.alloc.alloc_state_bind(m);
        m.count_of_clusters = 4;
        fake.fat_err = 0;
        return m;
    }

    test "alloc takes the first free cluster and moves the hint" {
        const m = mount4();
        fs.alloc.alloc_hint_set(m, ut_first_data);
        fake.fat[2] = 0;
        var out: u32 = 0;
        try std.testing.expectEqual(ut_ok, fs.fat_core.alloc_cluster(m, &out));
        try std.testing.expectEqual(@as(u32, 2), out);
        try std.testing.expectEqual(@as(u32, 3), fs.alloc.alloc_hint_get(m));
    }

    test "alloc skips used clusters" {
        const m = mount4();
        fs.alloc.alloc_hint_set(m, ut_first_data);
        fake.fat[2] = 3;
        fake.fat[3] = 0;
        var out: u32 = 0;
        try std.testing.expectEqual(ut_ok, fs.fat_core.alloc_cluster(m, &out));
        try std.testing.expectEqual(@as(u32, 3), out);
    }

    test "alloc wraps once past the end of the data region" {
        const m = mount4();
        fs.alloc.alloc_hint_set(m, ut_first_data);
        fake.fat[2] = 1;
        fake.fat[3] = 1;
        fake.fat[4] = 1;
        fake.fat[5] = 0;
        var out: u32 = 0;
        try std.testing.expectEqual(ut_ok, fs.fat_core.alloc_cluster(m, &out));
        try std.testing.expectEqual(@as(u32, 5), out);
    }

    test "alloc restarts at cluster 2 when the hint sits past the end" {
        const m = mount4();
        fs.alloc.alloc_hint_set(m, 100);
        fake.fat[2] = 0;
        var out: u32 = 0;
        try std.testing.expectEqual(ut_ok, fs.fat_core.alloc_cluster(m, &out));
        try std.testing.expectEqual(@as(u32, 2), out);
    }

    test "alloc accepts a hint at the last data cluster" {
        const m = mount4();
        fs.alloc.alloc_hint_set(m, 5);
        fake.fat[5] = 0;
        var out: u32 = 0;
        try std.testing.expectEqual(ut_ok, fs.fat_core.alloc_cluster(m, &out));
        try std.testing.expectEqual(@as(u32, 5), out);
    }

    test "alloc takes the next cluster when the hint is exactly past the end" {
        const m = mount4();
        fs.alloc.alloc_hint_set(m, 6);
        fake.fat[2] = 1;
        fake.fat[3] = 0;
        var out: u32 = 0;
        try std.testing.expectEqual(ut_ok, fs.fat_core.alloc_cluster(m, &out));
        try std.testing.expectEqual(@as(u32, 3), out);
    }

    test "alloc reports no memory on a full volume" {
        const m = mount4();
        fs.alloc.alloc_hint_set(m, ut_first_data);
        fake.fat[2] = 1;
        fake.fat[3] = 1;
        fake.fat[4] = 1;
        fake.fat[5] = 1;
        var out: u32 = 0;
        try std.testing.expectEqual(ut_err_no_mem, fs.fat_core.alloc_cluster(m, &out));
    }

    test "the EOC write value follows the FAT type" {
        fake.reset(c.ra8_fs_type_fat12);
        try std.testing.expectEqual(@as(u32, 0x0FFF), fs.fat_core.eoc_write(fake.mount()));
        fake.reset(c.ra8_fs_type_fat16);
        try std.testing.expectEqual(@as(u32, 0xFFFF), fs.fat_core.eoc_write(fake.mount()));
        fake.reset(c.ra8_fs_type_fat32);
        try std.testing.expectEqual(@as(u32, 0x0FFFFFFF), fs.fat_core.eoc_write(fake.mount()));
        fake.reset(c.ra8_fs_type_exfat);
        try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), fs.fat_core.eoc_write(fake.mount()));
    }

    test "wr32 and wr64 write little-endian fields" {
        var buf: [12]u8 = @splat(0);
        fs.fat_core.wr32(&buf, 0xDEADBEEF);
        try std.testing.expectEqual([4]u8{ 0xEF, 0xBE, 0xAD, 0xDE }, buf[0..4].*);
        fs.fat_core.wr64(&buf, 0x0123456789ABCDEF);
        try std.testing.expectEqual([8]u8{ 0xEF, 0xCD, 0xAB, 0x89, 0x67, 0x45, 0x23, 0x01 }, buf[0..8].*);
    }

    test "byte_equal compares n bytes and treats an empty range as equal" {
        try std.testing.expect(fs.fat_core.byte_equal("abc", "abc", 3));
        try std.testing.expect(!fs.fat_core.byte_equal("abc", "abd", 3));
        try std.testing.expect(fs.fat_core.byte_equal("abc", "xyz", 0));
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};
