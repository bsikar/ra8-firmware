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

pub export fn ra8_fs_utime(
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
