//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_fs_utime`: put caller-chosen create / modify / access stamps on a
//! named entry, so a backup restore can bring back a file's original times.
//!
//! FAT keeps a create and modify date+time and an access date; exFAT keeps
//! all three as full timestamps whose fields the File-entry SetChecksum
//! covers, so the checksum is recomputed over the whole set after the patch.
//! The field packing (`fat_entry_set_times`, `exfat_file_set_times`)
//! and the directory walkers stay in C, called via direct Zig module imports.
//!
//! Bounded loops: the exFAT re-read runs at most `set_max` times.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_exfat_mutate = @import("ra8_fs_exfat_mutate.zig");
const fs_exfat_read = @import("ra8_fs_exfat_read.zig");
const fs_exfat_write = @import("ra8_fs_exfat_write.zig");
const fs_fat_bytes = @import("ra8_fs_fat_bytes.zig");
const fs_lfn = @import("ra8_fs_lfn.zig");
const fs_lfn_find = @import("ra8_fs_lfn_find.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");
const fs_resolve = @import("ra8_fs_resolve.zig");
const fs_time = @import("ra8_fs_time.zig");
const lock = @import("ra8_fs_lock.zig");

const Mount = c.FsMount;
pub const DateTime = c.FsDateTime;

pub const ok: u16 = c.ra8_ok;
pub const err_null_ptr: u16 = c.ra8_err_null_ptr;
pub const err_invalid_arg: u16 = c.ra8_err_invalid_arg;
pub const err_invalid_state: u16 = c.ra8_err_invalid_state;
pub const err_not_found: u16 = c.ra8_err_not_found;

const name83_len: usize = @intCast(c.max_8_3_name);
const dirent_len: usize = @intCast(c.ra8_fs_dir_entry_bytes);
const entry_len: usize = @intCast(c.exfat_entry_bytes);
const set_max: usize = @intCast(c.exfat_set_max_entries);
pub const off_csum: usize = @intCast(c.exfat_off_file_csum);

/// The three optional stamps, passed through to the C packers untouched.
const Stamps = struct {
    create: ?*const DateTime,
    modify: ?*const DateTime,
    access: ?*const DateTime,
};

fn utimeFat(m: *const Mount, path: [*:0]const u8, s: Stamps) u16 {
    var parent: c.DirLoc = .{};
    var leaf: [*:0]const u8 = undefined;
    const rerr = fs_resolve.resolve_parent(m, path, &parent, &leaf);
    if (rerr != ok) return rerr;
    var name83: [name83_len]u8 = @splat(0);
    const have83 = fs_lfn.path_to_83(leaf, &name83);
    var lba: u64 = 0;
    var off: u32 = 0;
    var entry: [dirent_len]u8 = @splat(0);
    var err: u16 = err_not_found;
    if (have83 != 0) err = fs_lfn_find.dir_find(m, &parent, &name83, &lba, &off, &entry);
    if (err == err_not_found) err = fs_lfn_find.dir_find_long(m, &parent, leaf, &lba, &off, &entry);
    if (err != ok) return err;
    const sec = fs_fat_bytes.sec_walk();
    err = fs_prim.read_sector(m, lba, sec);
    if (err != ok) return err;
    fs_time.fat_entry_set_times(sec + off, s.create, s.modify, s.access);
    return fs_prim.write_sector(m, lba, sec);
}

fn utimeExfat(m: *const Mount, path: [*:0]const u8, s: Stamps) u16 {
    var root: c.ExfatDir = .{};
    fs_exfat_read.exfat_dir_root(m, &root);
    var pos: [set_max]c.ExfatSetPos = @splat(.{});
    var count: u32 = 0;
    var file_e: [entry_len]u8 = @splat(0);
    var strm_e: [entry_len]u8 = @splat(0);
    var err = fs_exfat_mutate.exfat_find_set(m, &root, path, &pos, set_max, &count, &file_e, &strm_e);
    if (err != ok) return err;
    var set: [set_max * entry_len]u8 = @splat(0);
    const n: usize = @min(count, set_max);
    for (pos[0..n], 0..) |p, k| {
        var one: c.ExfatCursor = .{
            .cluster = p.cluster,
            .entry_in_cluster = p.index,
            .scanned = 0,
            .contig_end = 0,
        };
        err = fs_exfat_read.exfat_next_entry(m, &one, set[k * entry_len ..].ptr);
        if (err != ok) return err;
    }
    fs_time.exfat_file_set_times(&set, s.create, s.modify, s.access);
    const bytes: u32 = @intCast(n * entry_len);
    fs_prim.wr16(set[off_csum..].ptr, fs_exfat_write.exfat_set_checksum(&set, bytes));
    return fs_exfat_write.exfat_write_dir_set(m, pos[0].cluster, pos[0].index, &set, entry_len);
}

fn utimeLocked(handle: ?*const Mount, path: ?[*:0]const u8, s: Stamps) u16 {
    const m = handle orelse return err_null_ptr;
    const p = path orelse return err_null_ptr;
    if (m.in_use == 0) return err_invalid_state;
    var i: usize = 0;
    while (p[i] == '/') i += 1;
    if (p[i] == 0) return err_invalid_arg; // the volume root has no entry to stamp
    if (m.type == c.ra8_fs_type_exfat) return utimeExfat(m, p, s);
    return utimeFat(m, p, s);
}

pub fn ra8_fs_utime(
    handle: ?*const Mount,
    path: ?[*:0]const u8,
    create: ?*const DateTime,
    modify: ?*const DateTime,
    access: ?*const DateTime,
) u16 {
    lock.lock_acquire();
    defer lock.lock_release();
    return utimeLocked(handle, path, .{ .create = create, .modify = modify, .access = access });
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // ra8_fs_utime on FAT and exFAT (RA8FW-737), against the walker fakes.

    const fs = @import("root.zig");
    const ut = fs.utime;
    const fake = @import("fs_walker_fake.zig");

    const fat32 = fs.c.FsType.fat32;
    const exfat = fs.c.FsType.exfat;

    /// Stage a real File+Stream+Name set for `name` in root slots 2..4, with the
    /// real set checksum stamped over the three entries.
    fn stageSet(name: []const u8, file_attr: u8, first: u32, dlen: u64) void {
        fake.dir[2][0] = 0x85;
        fake.dir[2][1] = 2; // Stream + Name
        fake.dir[2][4] = file_attr;
        fake.dir[3][0] = 0xC0;
        fake.dir[3][3] = @intCast(name.len);
        std.mem.writeInt(u64, fake.dir[3][8..16], dlen, .little);
        std.mem.writeInt(u32, fake.dir[3][0x14..0x18], first, .little);
        std.mem.writeInt(u64, fake.dir[3][0x18..0x20], dlen, .little);
        fake.dir[4][0] = 0xC1;
        fake.dir[4][1] = 0;
        for (name, 0..) |ch, i| fake.dir[4][2 + i * 2] = ch;
        fake.dir[4][2 + name.len * 2] = 0xFF;
        fake.dir[4][3 + name.len * 2] = 0xFF;
        _ = fs.exfat_write.exfat_set_checksum(@ptrCast(&fake.dir[2]), 96);
    }

    fn foldRef(cs: u16, b: u8) u16 {
        const hi: u16 = if ((cs & 1) != 0) 0x8000 else 0;
        return hi +% (cs >> 1) +% @as(u16, b);
    }

    fn when(minute: u8) ut.DateTime {
        var t: ut.DateTime = .{};
        t.year = 2026;
        t.month = 10;
        t.day = 5;
        t.minute = minute;
        return t;
    }

    fn utime(path: ?[*:0]const u8, create: ?*const ut.DateTime, modify: ?*const ut.DateTime) u16 {
        return ut.ra8_fs_utime(fake.mount(), path, create, modify, null);
    }

    test "argument checks: null, unmounted, volume root" {
        fake.reset(fat32);
        const t = when(1);
        try std.testing.expectEqual(ut.err_null_ptr, ut.ra8_fs_utime(null, "/A.TXT", &t, null, null));
        try std.testing.expectEqual(ut.err_null_ptr, utime(null, &t, null));
        try std.testing.expectEqual(ut.err_invalid_arg, utime("/", &t, null));
        fake.mount_store.in_use = 0;
        try std.testing.expectEqual(ut.err_invalid_state, utime("/A.TXT", &t, null));
    }

    test "FAT stamps the 8.3 entry in its sector and passes the stamps through" {
        fake.reset(fat32);
        // the resolver walks "/DIR": the walk fake serves one buffer for every
        // component, so both the "DIR" parent and the "A.TXT" leaf live in it
        // DIR re-points at the root cluster so both component reads land on
        // the one served buffer (walk_lba), as the comment below documents.
        fake.lay83(0, "DIR\x20\x20\x20\x20\x20\x20\x20\x20", @intCast(fs.c.ra8_fs_attr_directory), fake.mount_store.root_cluster);
        fake.lay83(1, "A\x20\x20\x20\x20\x20\x20\x20TXT", 0, 0);
        const cr = when(3);
        const md = when(42);
        try std.testing.expectEqual(ut.ok, utime("/DIR/A.TXT", &cr, &md));
        try std.testing.expectEqual(fake.walk_lba, fake.sector_written.?);
        // the real stamper packed the readings: minute 3 create, minute 42 write
        try std.testing.expectEqual(@as(u16, 3 << 5), std.mem.readInt(u16, fake.sector[46..48], .little));
        try std.testing.expectEqual(@as(u16, 42 << 5), std.mem.readInt(u16, fake.sector[54..56], .little));
    }

    test "FAT falls back to the long name" {
        fake.reset(fat32);
        // "a long name" never packs to 8.3, so utime goes straight to the VFAT chain
        fake.layLongName("a long name.txt", "ALONGN~1TXT", 0);
        const md = when(9);
        try std.testing.expectEqual(ut.ok, utime("/a long name.txt", null, &md));
        try std.testing.expectEqual(@as(u16, 9 << 5), std.mem.readInt(u16, fake.sector[86..88], .little));
        try std.testing.expectEqual(@as(?u64, fake.walk_lba), fake.sector_written);
    }

    test "FAT errors propagate without a write" {
        fake.reset(fat32);
        try std.testing.expectEqual(ut.err_not_found, utime("/A.TXT", null, null));
        fake.reset(fat32);
        fake.sector_read_err = 0x204;
        try std.testing.expectEqual(@as(u16, 0x204), utime("/A.TXT", null, null));
        try std.testing.expectEqual(@as(?u64, null), fake.sector_written);
    }

    test "exFAT stamps the File entry and refreshes the checksum" {
        fake.reset(exfat);
        stageSet("book.epub", 0x20, 0, 0);
        const md = when(17);
        try std.testing.expectEqual(ut.ok, utime("/book.epub", null, &md));
        // the real stamper packed minute 17 and the whole-minute UTC byte
        try std.testing.expectEqual(@as(u32, (@as(u32, 0x5D45) << 16) | (17 << 5)), std.mem.readInt(u32, fake.dir[2][12..16], .little));
        try std.testing.expectEqual(@as(u8, 0x80), fake.dir[2][23]);
        // the checksum refresh folded the post-stamp bytes, checksum field skipped
        var probe: [96]u8 = undefined;
        @memcpy(&probe, @as([*]const u8, @ptrCast(&fake.dir[2]))[0..96]);
        std.mem.writeInt(u16, probe[ut.off_csum..][0..2], 0, .little);
        const csum = fs.exfat_write.exfat_set_checksum(@ptrCast(&probe), 96);
        try std.testing.expectEqual(csum, std.mem.readInt(u16, fake.dir[2][ut.off_csum..][0..2], .little));
        try std.testing.expectEqual(@as(u8, 0xC0), fake.dir[3][0]);
    }

    test "exFAT errors propagate without a write" {
        fake.reset(exfat);
        fake.find_set_err = ut.err_not_found;
        try std.testing.expectEqual(ut.err_not_found, utime("/nope", null, null));
        fake.reset(exfat);
        fake.sector_read_err = 0x205;
        try std.testing.expectEqual(@as(u16, 0x205), utime("/book.epub", null, null));
        try std.testing.expectEqual(@as(?u32, null), fake.written_index);
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};
