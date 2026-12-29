//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_fs_set_attr`: set or clear the host-controlled attribute bits
//! (read-only, hidden, system, archive) on a file or directory.
//!
//! FAT patches `DIR_Attr` in the short entry, found by 8.3 name first and by
//! long name second. exFAT patches FileAttributes in the File entry, then
//! recomputes the SetChecksum over the whole entry set and rewrites the File
//! entry. The directory walkers stay in the C library; this unit reaches
//! them, and every C type it touches, via `fs_api.zig`.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_exfat_mutate = @import("ra8_fs_exfat_mutate.zig");
const fs_exfat_read = @import("ra8_fs_exfat_read.zig");
const fs_exfat_write = @import("ra8_fs_exfat_write.zig");
const fs_fat_bytes = @import("ra8_fs_fat_bytes.zig");
const fs_file = @import("ra8_fs_file.zig");
const fs_lfn = @import("ra8_fs_lfn.zig");
const fs_lfn_find = @import("ra8_fs_lfn_find.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");
const fs_resolve = @import("ra8_fs_resolve.zig");
const lock = @import("ra8_fs_lock.zig");

const Mount = c.FsMount;
pub const ok: u16 = c.ra8_ok;
pub const err_null_ptr: u16 = c.ra8_err_null_ptr;
pub const err_invalid_arg: u16 = c.ra8_err_invalid_arg;
pub const err_invalid_state: u16 = c.ra8_err_invalid_state;
pub const err_not_found: u16 = c.ra8_err_not_found;

pub const settable: u8 = c.ra8_fs_attr_settable;
const name83_len: usize = @intCast(c.max_8_3_name);
const dirent_len: usize = @intCast(c.ra8_fs_dir_entry_bytes);
const entry_len: usize = @intCast(c.exfat_entry_bytes);
pub const set_max: usize = @intCast(c.exfat_set_max_entries);
pub const off_attr: usize = @intCast(c.exfat_off_file_attr);
pub const off_csum: usize = @intCast(c.exfat_off_file_csum);

fn setAttrFat(m: *const Mount, path: [*:0]const u8, set_mask: u8, clear_mask: u8) u16 {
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
    fs_file.fat_entry_apply_attr(sec + off, set_mask, clear_mask);
    return fs_prim.write_sector(m, lba, sec);
}

fn setAttrExfat(m: *const Mount, path: [*:0]const u8, set_mask: u8, clear_mask: u8) u16 {
    var root: c.ExfatDir = .{};
    fs_exfat_read.exfat_dir_root(m, &root);
    var pos: [set_max]c.ExfatSetPos = @splat(.{});
    var count: u32 = 0;
    var file_e: [entry_len]u8 = @splat(0);
    var strm_e: [entry_len]u8 = @splat(0);
    var err = fs_exfat_mutate.exfat_find_set(m, &root, path, &pos, set_max, &count, &file_e, &strm_e);
    if (err != ok) return err;
    var eset: [set_max * entry_len]u8 = @splat(0);
    const n: usize = @min(count, set_max);
    for (pos[0..n], 0..) |p, k| {
        var one: c.ExfatCursor = .{
            .cluster = p.cluster,
            .entry_in_cluster = p.index,
            .scanned = 0,
            .contig_end = 0,
        };
        err = fs_exfat_read.exfat_next_entry(m, &one, eset[k * entry_len ..].ptr);
        if (err != ok) return err;
    }
    eset[off_attr] = (eset[off_attr] & ~clear_mask) | set_mask;
    const bytes: u32 = @intCast(n * entry_len);
    fs_prim.wr16(eset[off_csum..].ptr, fs_exfat_write.exfat_set_checksum(&eset, bytes));
    return fs_exfat_write.exfat_write_dir_set(m, pos[0].cluster, pos[0].index, &eset, entry_len);
}

fn setAttrLocked(handle: ?*const Mount, path: ?[*:0]const u8, set_mask: u8, clear_mask: u8) u16 {
    const m = handle orelse return err_null_ptr;
    const p = path orelse return err_null_ptr;
    if (m.in_use == 0) return err_invalid_state;
    // Only the four host-controlled bits, and never the same bit both ways.
    if ((set_mask & ~settable) != 0 or (clear_mask & ~settable) != 0 or (set_mask & clear_mask) != 0) {
        return err_invalid_arg;
    }
    var i: usize = 0;
    while (p[i] == '/') i += 1;
    if (p[i] == 0) return err_invalid_arg; // the volume root has no entry to patch
    if (m.type == c.ra8_fs_type_exfat) return setAttrExfat(m, p, set_mask, clear_mask);
    return setAttrFat(m, p, set_mask, clear_mask);
}

pub fn ra8_fs_set_attr(handle: ?*const Mount, path: ?[*:0]const u8, set_mask: u8, clear_mask: u8) u16 {
    lock.lock_acquire();
    defer lock.lock_release();
    return setAttrLocked(handle, path, set_mask, clear_mask);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // ra8_fs_set_attr on FAT and exFAT (RA8FW-735), against the walker fakes.

    const fs = @import("root.zig");
    const attr = fs.attr;
    const fake = @import("fs_walker_fake.zig");

    const fat16 = fs.c.FsType.fat16;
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
    const read_only: u8 = fs.c.ra8_fs_attr_read_only;
    const hidden: u8 = fs.c.ra8_fs_attr_hidden;
    const archive: u8 = fs.c.ra8_fs_attr_archive;

    fn setAttr(path: ?[*:0]const u8, set: u8, clear: u8) u16 {
        return attr.ra8_fs_set_attr(fake.mount(), path, set, clear);
    }

    test "argument checks: null, unmounted, bad masks, volume root" {
        fake.reset(fat16);
        try std.testing.expectEqual(attr.err_null_ptr, attr.ra8_fs_set_attr(null, "/A.TXT", 0, 0));
        try std.testing.expectEqual(attr.err_null_ptr, setAttr(null, 0, 0));
        try std.testing.expectEqual(attr.err_invalid_arg, setAttr("/A.TXT", 0x10, 0)); // directory bit
        try std.testing.expectEqual(attr.err_invalid_arg, setAttr("/A.TXT", 0, 0x08)); // volume-id bit
        try std.testing.expectEqual(attr.err_invalid_arg, setAttr("/A.TXT", hidden, hidden));
        try std.testing.expectEqual(attr.err_invalid_arg, setAttr("///", read_only, 0));
        fake.mount_store.in_use = 0;
        try std.testing.expectEqual(attr.err_invalid_state, setAttr("/A.TXT", read_only, 0));
        try std.testing.expectEqual(@as(?u64, null), fake.sector_written);
    }

    test "FAT patches DIR_Attr of the 8.3 entry and writes its sector" {
        fake.reset(fat16);
        // the real 8.3 find stops at the first 0x00 slot, so "a.txt" must be the
        // first live entry of the walk buffer
        fake.lay83(0, "A\x20\x20\x20\x20\x20\x20\x20TXT", 0, 0);
        fake.sector[11] = archive;
        try std.testing.expectEqual(attr.ok, setAttr("/A.TXT", read_only | hidden, archive));
        try std.testing.expectEqual(read_only | hidden, fake.sector[11]);
        try std.testing.expectEqual(@as(?u64, fake.walk_lba), fake.sector_written);
    }

    test "FAT falls back to the long name when the 8.3 lookup misses" {
        fake.reset(fat16);
        // "long name" never packs to 8.3, so the lookup goes straight to the chain
        fake.layLongName("long name.txt", "LONGNA~1TXT", 0);
        try std.testing.expectEqual(attr.ok, setAttr("/long name.txt", hidden, 0));
        try std.testing.expectEqual(archive | hidden, fake.sector[32 + 11]);
        try std.testing.expectEqual(@as(?u64, fake.walk_lba), fake.sector_written);
        fake.reset(fat16);
        fake.layLongName("long name.txt", "LONGNA~1TXT", 0);
        try std.testing.expectEqual(attr.ok, setAttr("/long name.txt", hidden, 0));
        try std.testing.expectEqual(@as(?u64, fake.walk_lba), fake.sector_written);
    }

    test "FAT errors propagate without a write" {
        fake.reset(fat16);
        fake.sector_read_err = 0x201; // the "d" component lookup's read fails
        try std.testing.expectEqual(@as(u16, 0x201), setAttr("/d/A.TXT", hidden, 0));
        fake.reset(fat16);
        try std.testing.expectEqual(attr.err_not_found, setAttr("/A.TXT", hidden, 0));
        fake.reset(fat16);
        fake.sector_read_err = 0x202;
        try std.testing.expectEqual(@as(u16, 0x202), setAttr("/A.TXT", hidden, 0));
        try std.testing.expectEqual(@as(?u64, null), fake.sector_written);
    }

    test "exFAT patches FileAttributes and refreshes the set checksum" {
        fake.reset(exfat);
        stageSet("book.epub", archive, 0, 0);
        try std.testing.expectEqual(attr.ok, setAttr("/book.epub", read_only, archive));
        try std.testing.expectEqual(read_only, fake.dir[2][attr.off_attr]);
        // the checksum was refreshed over the real set
        var probe: [96]u8 = undefined;
        @memcpy(&probe, @as([*]const u8, @ptrCast(&fake.dir[2]))[0..96]);
        std.mem.writeInt(u16, probe[attr.off_csum..][0..2], 0, .little);
        const csum = fs.exfat_write.exfat_set_checksum(@ptrCast(&probe), 96);
        try std.testing.expectEqual(csum, std.mem.readInt(u16, fake.dir[2][attr.off_csum..][0..2], .little));
        try std.testing.expectEqual(@as(u8, 0xC0), fake.dir[3][0]); // stream entry untouched
    }

    test "exFAT errors propagate without a write" {
        fake.reset(exfat);
        fake.find_set_err = attr.err_not_found;
        try std.testing.expectEqual(attr.err_not_found, setAttr("/nope", hidden, 0));
        fake.reset(exfat);
        fake.sector_read_err = 0x203;
        try std.testing.expectEqual(@as(u16, 0x203), setAttr("/book.epub", hidden, 0));
        try std.testing.expectEqual(@as(?u32, null), fake.written_index);
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};
