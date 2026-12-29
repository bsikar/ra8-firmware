//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_fs_free_space`: report a mounted volume's capacity, used and free
//! space in clusters and bytes.
//!
//! FAT has no reliable on-disk free count, so the first query scans every
//! FAT entry and caches the result on the mount (allocation and free keep it
//! current after that). exFAT counts the set bits of its allocation bitmap,
//! masking the tail byte so no bits past the last cluster are counted.
//! The FAT reader, bitmap locator, free-count cache and sector buffers stay in
//! C, called via direct Zig module imports.
//!
//! Bounded loops: the FAT scan runs `count_of_clusters` times, the bitmap
//! walk `ceil(count_of_clusters / 8)` times.

const c = @import("standalone_fs_types.zig");
const fs_alloc = @import("ra8_fs_alloc.zig");
const fs_exfat_write = @import("ra8_fs_exfat_write.zig");
const fs_fat_bytes = @import("ra8_fs_fat_bytes.zig");
const fs_fat_entry = @import("ra8_fs_fat_entry.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");
const lock = @import("ra8_fs_lock.zig");

const Mount = c.FsMount;
pub const Space = c.FsSpace;

pub const ok: u16 = c.ra8_ok;
pub const err_null_ptr: u16 = c.ra8_err_null_ptr;
pub const err_invalid_state: u16 = c.ra8_err_invalid_state;

const first_data: u32 = @intCast(c.cluster_first_data);
const cluster_free: u32 = @intCast(c.cluster_free);
const free_unknown: u32 = @intCast(c.fs_free_unknown);

/// Free clusters from a full FAT scan.
fn fatFree(m: *const Mount, out: *u32) u16 {
    var free: u32 = 0;
    var clus: u64 = first_data;
    const last: u64 = @as(u64, first_data) + m.count_of_clusters;
    while (clus < last) : (clus += 1) {
        const c32: u32 = @intCast(clus);
        var v: u32 = 0;
        const err = fs_fat_entry.fat_get(m, c32, &v);
        if (err != ok) return err;
        if (v == cluster_free) free += 1;
    }
    out.* = free;
    return ok;
}

/// Free clusters from the exFAT allocation bitmap.
fn exfatFree(m: *const Mount, out: *u32) u16 {
    var bmp_clus: u32 = 0;
    var bmp_len: u32 = 0;
    const ferr = fs_exfat_write.exfat_find_bitmap(m, &bmp_clus, &bmp_len);
    if (ferr != ok) return ferr;
    const bmp_lba = fs_fat_entry.cluster_to_lba(m, bmp_clus);
    const total = m.count_of_clusters;
    const full_bytes = total >> 3;
    const rem_bits: u3 = @intCast(total & 7);
    const nbytes = full_bytes + @intFromBool(rem_bits != 0);
    if (nbytes > bmp_len) return c.ra8_err_protocol_error;
    const bps = fs_prim.bps(m);
    if (bps == 0) return err_invalid_state;
    const sec = fs_fat_bytes.sec_io();
    var loaded: u64 = ~@as(u64, 0);
    var used: u32 = 0;
    var bi: u32 = 0;
    while (bi < nbytes) : (bi += 1) {
        const lba = bmp_lba + bi / bps;
        if (lba != loaded) {
            const err = fs_prim.read_sector(m, lba, sec);
            if (err != ok) return err;
            loaded = lba;
        }
        var b: u8 = sec[bi % bps];
        if (bi == full_bytes) b &= (@as(u8, 1) << rem_bits) - 1;
        used += @popCount(b);
    }
    out.* = total - used;
    return ok;
}

fn freeClusters(m: *const Mount, out: *u32) u16 {
    if (m.type == c.ra8_fs_type_exfat) return exfatFree(m, out);
    const cached = fs_alloc.free_count_peek(m);
    if (cached != free_unknown) {
        out.* = cached;
        return ok;
    }
    const err = fatFree(m, out);
    if (err != ok) return err;
    fs_alloc.free_count_cache(m, out.*);
    return ok;
}

fn spaceLocked(handle: ?*const Mount, dst: ?*Space) u16 {
    const m = handle orelse return err_null_ptr;
    const out = dst orelse return err_null_ptr;
    if (m.in_use == 0) return err_invalid_state;
    var free: u32 = 0;
    const err = freeClusters(m, &free);
    if (err != ok) return err;
    const total = m.count_of_clusters;
    const bpc = fs_prim.cluster_bytes(m);
    const used = total - free;
    out.bytes_per_cluster = bpc;
    out.total_clusters = total;
    out.free_clusters = free;
    out.used_clusters = used;
    out.total_bytes = @as(u64, total) * bpc;
    out.free_bytes = @as(u64, free) * bpc;
    out.used_bytes = @as(u64, used) * bpc;
    return ok;
}

pub fn ra8_fs_free_space(handle: ?*const Mount, out: ?*Space) u16 {
    lock.lock_acquire();
    defer lock.lock_release();
    return spaceLocked(handle, out);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // ra8_fs_free_space on FAT and exFAT (RA8FW-740), against the walker fakes.

    const std = @import("std");
    const fs = @import("root.zig");
    const sp = fs.space;
    const fake = @import("fs_walker_fake.zig");

    const fat16 = fs.c.FsType.fat16;
    const exfat = fs.c.FsType.exfat;

    fn query(out: *sp.Space) u16 {
        out.* = .{};
        return sp.ra8_fs_free_space(fake.mount(), out);
    }

    test "argument checks: null handle, null out, unmounted" {
        fake.reset(fat16);
        var s: sp.Space = .{};
        try std.testing.expectEqual(sp.err_null_ptr, sp.ra8_fs_free_space(null, &s));
        try std.testing.expectEqual(sp.err_null_ptr, sp.ra8_fs_free_space(fake.mount(), null));
        fake.mount_store.in_use = 0;
        try std.testing.expectEqual(sp.err_invalid_state, query(&s));
        try std.testing.expectEqual(@as(u32, 0), fake.fat_reads);
    }

    test "FAT scans every data cluster, fills the totals and caches the count" {
        fake.reset(fat16);
        const al = fs.alloc;
        al.alloc_state_bind(fake.mount());
        fake.mount_store.count_of_clusters = 10;
        for (2..12) |k| fake.fat[k] = 0xFFFF;
        fake.fat[4] = 0;
        fake.fat[9] = 0;
        fake.fat[11] = 0;
        fake.fat[12] = 0; // past the last cluster: never read
        var s: sp.Space = undefined;
        try std.testing.expectEqual(sp.ok, query(&s));
        // The real entry layer reads the FAT through the sector cache: all ten
        // entries live in one FAT sector, so the backend sees one read.
        try std.testing.expectEqual(@as(u32, 1), fake.fat_reads);
        try std.testing.expectEqual(@as(u32, 3), s.free_clusters);
        try std.testing.expectEqual(@as(u32, 7), s.used_clusters);
        try std.testing.expectEqual(@as(u32, 10), s.total_clusters);
        try std.testing.expectEqual(@as(u32, 512), s.bytes_per_cluster);
        try std.testing.expectEqual(@as(u64, 5120), s.total_bytes);
        try std.testing.expectEqual(@as(u64, 1536), s.free_bytes);
        try std.testing.expectEqual(@as(u64, 3584), s.used_bytes);
        try std.testing.expectEqual(@as(u32, 3), al.free_count_peek(fake.mount()));
        al.alloc_state_release(fake.mount());
    }

    test "FAT uses the cached count without scanning" {
        fake.reset(fat16);
        fake.mount_store.count_of_clusters = 10;
        const al = fs.alloc;
        al.alloc_state_bind(fake.mount());
        al.free_count_cache(fake.mount(), 6);
        var s: sp.Space = undefined;
        try std.testing.expectEqual(sp.ok, query(&s));
        try std.testing.expectEqual(@as(u32, 0), fake.fat_reads);
        try std.testing.expectEqual(@as(u32, 6), s.free_clusters);
        try std.testing.expectEqual(@as(u32, 4), s.used_clusters);
        al.alloc_state_release(fake.mount());
    }

    test "FAT read failure propagates and leaves the cache unknown" {
        fake.reset(fat16);
        const al = fs.alloc;
        al.alloc_state_bind(fake.mount());
        fake.mount_store.count_of_clusters = 10;
        fake.fat_err = 0x204;
        var s: sp.Space = undefined;
        try std.testing.expectEqual(@as(u16, 0x204), query(&s));
        try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), al.free_count_peek(fake.mount()));
        al.alloc_state_release(fake.mount());
    }

    test "exFAT popcounts the bitmap across sectors and masks the tail byte" {
        fake.reset(exfat);
        fake.mount_store.count_of_clusters = 4100; // 512 full bytes + 4 tail bits
        fake.bitmap[0] = 0xFF;
        fake.bitmap[511] = 0x0F;
        fake.bitmap[512] = 0xF5; // only the low 4 bits count: 0b0101 -> 2
        fake.bitmap[513] = 0xFF; // past the end: never read
        var s: sp.Space = undefined;
        try std.testing.expectEqual(sp.ok, query(&s));
        try std.testing.expectEqual(@as(u32, 2), fake.io_reads);
        try std.testing.expectEqual(@as(u32, 14), s.used_clusters);
        try std.testing.expectEqual(@as(u32, 4086), s.free_clusters);
        try std.testing.expectEqual(@as(u32, 0), fake.fat_reads);
    }

    test "exFAT errors propagate" {
        fake.reset(exfat);
        fake.mount_store.count_of_clusters = 16;
        fake.sector_read_err = 0x205;
        var s: sp.Space = .{};
        try std.testing.expectEqual(@as(u16, 0x205), query(&s));
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};
