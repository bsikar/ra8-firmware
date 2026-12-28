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
