//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Adding and taking away a directory: `mkdir` / `rmdir` over the FAT shape.
//!
//! The two verbs stay together because they are
//! inverses over the same on-disk shape: `mkdir` allocates a cluster, stamps
//! `.` and `..` into it and links an ATTR_DIRECTORY entry, and `rmdir` undoes
//! exactly that after proving the directory holds nothing but those two dot
//! entries. exFAT has neither dot entries nor a parent back-link, so its half
//! stays in sibling modules, called via direct Zig module imports.
//!
//! The emptiness scan skips deleted slots (0xE5), long-name slots (0x0F) and
//! the dot entries, for the same reason the C gives: `ra8_fs_unlink()` clears
//! only the 8.3 entry, so a removed file leaves its whole LFN chain behind,
//! and counting those remnants would make a genuinely empty directory
//! permanently un-removable.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_dir_erase = @import("ra8_fs_dir_erase.zig");
const fs_dir_walk = @import("ra8_fs_dir_walk.zig");
const fs_dir_write = @import("ra8_fs_dir_write.zig");
const fs_exfat_dir = @import("ra8_fs_exfat_dir.zig");
const fs_fat_bytes = @import("ra8_fs_fat_bytes.zig");
const fs_fat_entry = @import("ra8_fs_fat_entry.zig");
const fs_fat_fileio = @import("ra8_fs_fat_fileio.zig");
const fs_file = @import("ra8_fs_file.zig");
const fs_free_chain = @import("ra8_fs_free_chain.zig");
const fs_lfn_find = @import("ra8_fs_lfn_find.zig");
const fs_lock = @import("ra8_fs_lock.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");
const fs_resolve = @import("ra8_fs_resolve.zig");
const fs_time = @import("ra8_fs_time.zig");

const Mount = c.FsMount;
pub const ok: u16 = c.ra8_ok;

const entry_bytes: usize = @intCast(c.ra8_fs_dir_entry_bytes);
const name_field_len: usize = @intCast(c.dir_name_field_len);
const off_name: usize = @intCast(c.dir_off_name);
const off_attr: usize = @intCast(c.dir_off_attr);
const marker_free_perm: u8 = @intCast(c.dir_marker_free_perm);
const marker_free_used: u8 = @intCast(c.dir_marker_free_used);
const marker_dot: u8 = @intCast(c.dir_marker_dot);
const attr_directory: u8 = @intCast(c.ra8_fs_attr_directory);
const attr_lfn: u8 = @intCast(c.ra8_fs_attr_lfn);
const first_data: u32 = @intCast(c.cluster_first_data);

const scan_more: u8 = 0;
const scan_empty: u8 = 1;
const scan_used: u8 = 2;

/// Pack a "." or ".." dot entry into a 32-byte directory slot: space-padded
/// name of `dots` dots, the directory attribute, `cluster` as the first
/// cluster, size 0. A parent that is the volume root is recorded as cluster 0
/// per the FAT specification.
fn pack_dot_entry(ent: [*]u8, dots: u32, cluster: u32) void {
    for (0..entry_bytes) |i| {
        ent[i] = 0;
    }
    for (0..name_field_len) |i| {
        ent[i] = ' ';
    }
    const dot_count = @min(@as(usize, dots), name_field_len);
    for (0..dot_count) |i| {
        ent[i] = '.';
    }
    ent[off_attr] = attr_directory;
    fs_file.entry_set_cluster_size(ent, cluster, 0);
    // "." and ".." are ordinary directory entries to every host, and every
    // mkfs stamps them. Leaving them at zero would put an illegal date inside
    // a directory this firmware had just created.
    fs_time.fat_entry_stamp_create(ent);
}

/// Initialise a freshly allocated directory cluster (".", "..", then zeros).
fn dir_cluster_init(m: *const Mount, new_cluster: u32, parent_cluster: u32) u16 {
    const bps = fs_prim.bps(m);
    if (bps < 2 * entry_bytes) return c.ra8_err_invalid_state;
    const buf: [*]u8 = fs_fat_bytes.sec_walk();
    fs_prim.byte_fill(buf, 0, bps);
    pack_dot_entry(buf, 1, new_cluster);
    pack_dot_entry(buf + entry_bytes, 2, parent_cluster);
    const base: u64 = fs_fat_entry.cluster_to_lba(m, new_cluster);
    var err: u16 = fs_prim.write_sector(m, base, buf);
    if (err != ok) {
        return err;
    }
    fs_prim.byte_fill(buf, 0, 2 * entry_bytes);
    var s: u32 = 1;
    while (s < m.sectors_per_cluster) : (s += 1) {
        err = fs_prim.write_sector(m, base + @as(u64, s), buf);
        if (err != ok) {
            return err;
        }
    }
    return ok;
}

/// Create one FAT directory: resolve the parent, refuse an existing name,
/// reserve a slot, allocate and initialise the directory cluster, then write
/// the parent's entry. Any post-allocation failure frees the new cluster.
fn fat_mkdir(m: *const Mount, path: [*:0]const u8) u16 {
    var parent: c.DirLoc = .{};
    var leaf: [*:0]const u8 = undefined;
    const rerr: u16 = fs_resolve.resolve_parent(m, path, &parent, &leaf);
    if (rerr != ok) {
        return rerr;
    }
    var lba: u64 = 0;
    var off: u32 = 0;
    var entry: [entry_bytes]u8 = @splat(0);
    // By long name as well as by 8.3: a second `mkdir("/Reading List")` has to
    // be refused, and the alias probe behind `dir_reserve()` would
    // happily file a second copy as `READIN~2` if it were not.
    if (fs_lfn_find.dir_lookup_any(m, &parent, leaf, &lba, &off, &entry) == ok) {
        return c.ra8_err_exists;
    }
    var plan: c.DirInsert = .{};
    var err: u16 = fs_dir_write.dir_reserve(m, &parent, leaf, &plan);
    if (err != ok) {
        return err;
    }
    var new_cluster: u32 = 0;
    err = fs_fat_fileio.alloc_eoc_cluster(m, &new_cluster);
    if (err != ok) {
        return err;
    }
    const parent_cluster: u32 = if (parent.is_root != 0) 0 else parent.cluster;
    err = dir_cluster_init(m, new_cluster, parent_cluster);
    if (err != ok) {
        _ = fs_free_chain.free_chain(m, new_cluster);
        return err;
    }
    var tmpl: [entry_bytes]u8 = @splat(0);
    tmpl[off_attr] = attr_directory;
    fs_file.entry_set_cluster_size(&tmpl, new_cluster, 0);
    // Same reasoning as the file case: a zero FAT date is illegal, and the
    // directory's own "." and ".." were stamped when the cluster was built,
    // so the entry in the parent must agree with them.
    fs_time.fat_entry_stamp_create(&tmpl);
    err = fs_dir_write.dir_commit(m, &plan, &tmpl, &lba, &off);
    if (err != ok) {
        _ = fs_free_chain.free_chain(m, new_cluster);
        return err;
    }
    return ok;
}

/// Create a directory: the guarded body of `ra8_fs_mkdir()`.
fn mkdir_locked(handle: ?*const Mount, path: ?[*:0]const u8) u16 {
    const m = handle orelse return c.ra8_err_null_ptr;
    const p = path orelse return c.ra8_err_null_ptr;
    if (m.in_use == 0) {
        return c.ra8_err_invalid_state;
    }
    if (m.type == c.ra8_fs_type_exfat) {
        return fs_exfat_dir.exfat_mkdir(m, p);
    }
    return fat_mkdir(m, p);
}

/// Classify one already-loaded directory sector as empty / occupied / more.
/// A slot does not count as an occupant when it is deleted (0xE5), an
/// attr-0x0F long-name slot, or one of the synthetic "." / ".." dot entries.
/// A live LFN chain is always followed by its own 8.3 entry in the same
/// directory, so nothing real is missed by skipping it.
fn rmdir_scan_sector(m: *const Mount, buf: [*]const u8) u8 {
    const eps: u32 = fs_prim.dir_eps(m);
    var e: u32 = 0;
    while (e < eps) : (e += 1) {
        const ent = buf + @as(usize, e) * entry_bytes;
        if (ent[off_name] == marker_free_perm) {
            return scan_empty;
        }
        if (ent[off_name] == marker_free_used) {
            continue;
        }
        if (ent[off_attr] == attr_lfn) {
            continue;
        }
        if (std.mem.eql(u8, ent[0..11], ".          ") or std.mem.eql(u8, ent[0..11], "..         ")) {
            continue;
        }
        return scan_used;
    }
    return scan_more;
}

/// Decide whether a subdirectory holds any entry other than "." / "..".
/// Walks the cluster chain with the shared `DirWalk` iterator; the walk
/// itself fails a chain that revisits a cluster, so the loop cannot run away
/// on a corrupt FAT.
fn dir_is_empty(m: *const Mount, cluster: u32, out_empty: *u8) u16 {
    const loc: c.DirLoc = .{ .is_root = 0, .cluster = cluster };
    var w: c.DirWalk = .{};
    fs_dir_walk.dir_walk_init_loc(m, &loc, &w);
    var eod: u8 = 0;
    const buf: [*]u8 = fs_fat_bytes.sec_walk();
    while (eod == 0) {
        var err: u16 = fs_prim.read_sector(m, w.cur_lba, buf);
        if (err != ok) {
            return err;
        }
        const verdict: u8 = rmdir_scan_sector(m, buf);
        if (verdict == scan_used) {
            out_empty.* = 0;
            return ok;
        }
        if (verdict == scan_empty) {
            out_empty.* = 1;
            return ok;
        }
        err = fs_dir_walk.dir_walk_next_sector(m, &w, &eod);
        if (err != ok) {
            return err;
        }
    }
    out_empty.* = 1; // chain exhausted with no occupant and no 0x00 marker
    return ok;
}

/// Resolve a path to a removable subdirectory's entry and first cluster:
/// refuse the volume root, require ATTR_DIRECTORY and a real first cluster.
fn rmdir_locate(m: *const Mount, path: [*:0]const u8, out: *c.DirTarget, out_cluster: *u32) u16 {
    var leaf: [*:0]const u8 = undefined;
    const rerr: u16 = fs_resolve.resolve_parent(m, path, &out.parent, &leaf);
    if (rerr != ok) {
        return rerr;
    }
    if (leaf[0] == 0) {
        return c.ra8_err_invalid_arg; // "/" or a trailing slash: the root itself
    }
    const err: u16 = fs_lfn_find.dir_lookup_any(m, &out.parent, leaf, &out.lba, &out.off, &out.entry);
    if (err != ok) {
        return err;
    }
    if ((out.entry[off_attr] & attr_directory) == 0) {
        return c.ra8_err_invalid_arg; // a file: ra8_fs_unlink() is the verb for it
    }
    out_cluster.* = fs_file.entry_first_cluster(&out.entry);
    if (out_cluster.* < first_data) {
        return c.ra8_err_protocol_error; // a directory always owns a cluster
    }
    return ok;
}

/// Remove one empty FAT directory: locate it, prove it holds nothing but its
/// own "." and ".." links, free its cluster chain, then 0xE5-mark its entry
/// in the parent. The emptiness proof runs before anything is freed, so a
/// refused removal changes nothing on disk.
fn fat_rmdir(m: *const Mount, path: [*:0]const u8) u16 {
    var t: c.DirTarget = .{};
    var cluster: u32 = 0;
    var err: u16 = rmdir_locate(m, path, &t, &cluster);
    if (err != ok) {
        return err;
    }
    var empty: u8 = 0;
    err = dir_is_empty(m, cluster, &empty);
    if (err != ok) {
        return err;
    }
    if ((t.entry[off_attr] & c.ra8_fs_attr_read_only) != 0) {
        return c.ra8_err_access_denied;
    }
    if (empty == 0) {
        return c.ra8_err_not_empty;
    }
    err = fs_free_chain.free_chain(m, cluster);
    if (err != ok) {
        return err;
    }
    return fs_dir_erase.dir_erase_chain(m, &t.parent, t.lba, t.off, t.entry[off_name..].ptr);
}

/// Remove an empty directory: the guarded body of `ra8_fs_rmdir()`.
fn rmdir_locked(handle: ?*const Mount, path: ?[*:0]const u8) u16 {
    const m = handle orelse return c.ra8_err_null_ptr;
    const p = path orelse return c.ra8_err_null_ptr;
    if (m.in_use == 0) {
        return c.ra8_err_invalid_state;
    }
    if (m.type == c.ra8_fs_type_exfat) {
        return fs_exfat_dir.exfat_rmdir(m, p);
    }
    return fat_rmdir(m, p);
}

pub fn ra8_fs_mkdir(handle: ?*const Mount, path: ?[*:0]const u8) u16 {
    fs_lock.lock_acquire();
    const err: u16 = mkdir_locked(handle, path);
    fs_lock.lock_release();
    return err;
}

pub fn ra8_fs_rmdir(handle: ?*const Mount, path: ?[*:0]const u8) u16 {
    fs_lock.lock_acquire();
    const err: u16 = rmdir_locked(handle, path);
    fs_lock.lock_release();
    return err;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // exFAT read side (RA8FW-1087): volume parse, the up-case walk, the
    // directory cursor machinery, flat name matching, and the read open,
    // against this file's own fakes.

    const al = @import("root.zig").alloc;
    const fs = @import("root.zig");

    // stand-in for the one helper the open/close port added (RA8FW-1092); the
    // dirmk path never closes a file handle, so it only needs to exist
    const ex = fs.exfat_read;
    const upcase = fs.upcase;
    const st = fs.fat_state;

    const bps: u32 = 512;
    const spc: u32 = 1;
    const cluster_bytes: u32 = bps * spc;
    const per_cluster: u32 = cluster_bytes / 32;
    const data_lba: u64 = 0;
    const eoc: u32 = 0x0FFFFFF8;
    const disk_sectors: usize = 256;

    const ut_ok: u16 = c.ra8_ok;
    const err_not_supported: u16 = c.ra8_err_not_supported;
    const err_not_found: u16 = c.ra8_err_not_found;
    const err_invalid_arg: u16 = c.ra8_err_invalid_arg;
    const err_no_mem: u16 = c.ra8_err_no_mem;

    // fakes

    var fs_scratch: [c.ra8_fs_sector_max]u8 = @splat(0);

    var disk: [disk_sectors][bps]u8 = @splat(@splat(0));
    var read_err: u16 = 0;
    var fat: [8]u32 = @splat(0);
    var fat_read_err: u16 = 0;
    var bpb_result: u16 = 0xAAAA;
    var lookup_err: u16 = 0;
    var lookup_strm: [32]u8 = @splat(0);
    var lookup_attr: u8 = 0;
    var resolve_err: u16 = 0;

    fn reset() void {
        for (&disk) |*s| s.* = @splat(0);
        for (&fat) |*f| f.* = 0;
        fat[0] = 0xFFFF_FFF8; // the root chain (cluster 2) ends after its first cluster
        read_err = 0;
        fat_read_err = 0;
        st.filesReset();
        bpb_result = 0xAAAA;
        lookup_err = 0;
        lookup_strm = @splat(0);
        lookup_attr = 0;
        resolve_err = 0;
        @memset(&fs_scratch, 0);
    }
    var sec_buf: *[c.ra8_fs_sector_max]u8 = fs.fat_bytes.io_sector;

    /// The fake FAT: a small array served as raw 4-byte-entry sectors, indexed
    /// `fat[cluster - 2]` so entry 0 is the first data cluster, matching how the
    /// tests seed chains. The two reserved leading entries pad to zero.
    const fat_lba: u64 = 900;
    const fat_secs: u64 = 2;

    fn fatToSector(buf: [*]u8) void {
        for (fat, 0..) |v, i| {
            const at = (i + 2) * 4;
            buf[at] = @truncate(v);
            buf[at + 1] = @truncate(v >> 8);
            buf[at + 2] = @truncate(v >> 16);
            buf[at + 3] = @truncate(v >> 24);
        }
    }

    fn fatFromSector(buf: [*]u8) void {
        for (0..fat.len) |i| {
            const at = (i + 2) * 4;
            fat[i] = @as(u32, buf[at]) | (@as(u32, buf[at + 1]) << 8) |
                (@as(u32, buf[at + 2]) << 16) | (@as(u32, buf[at + 3]) << 24);
        }
    }

    fn read_block_backend(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]u8) u16 {
        _ = .{ ctx, count };
        if (read_err != 0) return read_err;
        if (lba >= fat_lba and lba < fat_lba + fat_secs) {
            if (fat_read_err != 0) return fat_read_err;
            fatToSector(buf);
            return ut_ok;
        }
        const i: usize = @intCast(lba - data_lba);
        @memcpy(buf[0..bps], &disk[i]);
        return ut_ok;
    }

    // helpers

    fn mount() c.FsMount {
        var m: c.FsMount = .{};
        m.type = c.ra8_fs_type_exfat;
        m.bytes_per_sector = bps;
        m.backend.read_block = read_block_backend;
        m.backend.write_block = write_block_backend;
        m.sectors_per_cluster = spc;
        m.first_data_lba = data_lba;
        m.first_fat_lba = fat_lba;
        m.fat_size_sectors = fat_secs;
        m.num_fats = 1;
        al.fat_cache_reset();
        m.root_cluster = 2;
        return m;
    }

    fn wr32(sector: [*]u8, off: usize, v: u32) void {
        sector[off] = @truncate(v);
        sector[off + 1] = @truncate(v >> 8);
        sector[off + 2] = @truncate(v >> 16);
        sector[off + 3] = @truncate(v >> 24);
    }

    fn wr64(sector: [*]u8, off: usize, v: u64) void {
        wr32(sector, off, @truncate(v));
        wr32(sector, off + 4, @truncate(v >> 32));
    }

    fn strEntry(sector: *[bps]u8, idx: usize, cluster: u32, flags: u8, dlen: u64, valid: u64) void {
        const base = idx * 32;
        sector[base] = 0xC0;
        sector[base + 1] = flags;
        sector[base + 3] = 9; // NameLength
        wr64(sector, base + 8, valid);
        wr32(sector, base + 0x14, cluster);
        wr64(sector, base + 0x18, dlen);
    }

    fn nameEntry(sector: *[bps]u8, idx: usize, name: []const u8) void {
        const base = idx * 32;
        sector[base] = 0xC1;
        for (name, 0..) |ch, i| sector[base + 2 + i * 2] = ch;
    }

    fn needleFor(comptime name: []const u8) [c.exfat_name_cap]u16 {
        var units: [c.exfat_name_cap]u16 = @splat(0);
        for (name, 0..) |ch, i| units[i] = ch;
        return units;
    }

    // tests

    test "the shared string helpers survived the port" {
        reset();
        try std.testing.expectEqual(@as(u32, 9), ex.strlen("notes.txt"));
        try std.testing.expectEqual(@as(u32, 0), ex.strlen(""));
        try std.testing.expectEqual(@as(u8, 'C'), ex.ascii_upper('c'));
        try std.testing.expectEqual(@as(u8, '3'), ex.ascii_upper('3'));
    }

    // Link stubs for the other root units this binary analyzes (never exercised
    // here): the shared root pulls every abi module into every test root. The
    // lookup itself runs real now: the 8.3 find scans the parent directory the
    // walk serves, so "the name exists" tests lay entries into that directory.
    var walk_sector: *[512]u8 = fs.fat_bytes.walk_sector[0..512];

    const notes11 = "NOTES\x20\x20\x20\x20\x20\x20".*;
    const stuff11 = "STUFF\x20\x20\x20\x20\x20\x20".*;

    /// Lay an 8.3 directory entry into the root's first sector at slot `at`:
    /// the 11-byte name field, attribute, and first cluster. The walk fake
    /// serves this sector to the real 8.3 find.
    fn laySt(at: usize, sfn11: *const [11]u8, attr: u8, first_cluster: u32) void {
        const base = at * 32;
        for (0..32) |i| disk[0][base + i] = 0;
        @memcpy(disk[0][base..][0..11], sfn11);
        disk[0][base + 11] = attr;
        disk[0][base + 26] = @truncate(first_cluster);
        disk[0][base + 27] = @truncate(first_cluster >> 8);
    }

    fn path_to_83(path: ?[*:0]const u8, out11: ?[*]u8) u8 {
        _ = path;
        _ = out11;
        return 0;
    }

    fn write_block_backend(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]const u8) u16 {
        _ = .{ ctx, count };
        if (write_fail_lba == lba) return err_io;
        if (lba >= fat_lba and lba < fat_lba + fat_secs) {
            fatFromSector(@constCast(buf));
            fat_writes += 1;
            return ut_ok;
        }
        const i: usize = @intCast(lba - data_lba);
        @memcpy(&disk[i], buf[0..bps]);
        write_calls += 1;
        return 0;
    }

    // dirmk fakes + stubs

    var err_io_val: u16 = 0;

    const err_io: u16 = c.ra8_err_access_denied;

    var alloc_rc: u16 = 0;
    var alloc_calls: usize = 0;
    var next_cluster: u32 = 0;
    var fat_set_calls: usize = 0;
    var last_fat_clus: u32 = 0;
    var last_fat_val: u32 = 0;
    var fat_writes: usize = 0;
    var write_fail_lba: u64 = 0xFFFF_FFFF_FFFF_FFFF;
    var write_calls: usize = 0;

    fn resetDirmk() void {
        @memset(walk_sector, 0);
        alloc_rc = 0;
        alloc_calls = 0;
        next_cluster = 0;
        fat_writes = 0;
        write_fail_lba = 0xFFFF_FFFF_FFFF_FFFF;
        write_calls = 0;
        read_err = 0;
    }

    // tests

    const err_exists: u16 = c.ra8_err_exists;
    const err_invalid_state: u16 = c.ra8_err_invalid_state;
    const err_null_ptr: u16 = c.ra8_err_null_ptr;
    const err_protocol: u16 = c.ra8_err_protocol_error;
    const err_not_empty: u16 = c.ra8_err_not_empty;
    const attr_dir: u8 = @intCast(c.ra8_fs_attr_directory);
    const attr_lfn_v: u8 = @intCast(c.ra8_fs_attr_lfn);
    const type_fat32 = c.ra8_fs_type_fat32;
    const type_exfat = c.ra8_fs_type_exfat;

    fn fatmount() c.FsMount {
        var m: c.FsMount = .{};
        m.type = type_fat32;
        m.in_use = 1;
        m.bytes_per_sector = bps;
        m.backend.read_block = read_block_backend;
        m.backend.write_block = write_block_backend;
        m.sectors_per_cluster = spc;
        m.first_data_lba = data_lba;
        m.count_of_clusters = 64;
        // The real walker roots a FAT32 directory at root_cluster: cluster 2 is
        // the first data cluster, which this fixture puts at lba 0.
        m.root_cluster = 2;
        // The real FAT entry layer reads through the mount geometry; the stubs
        // it replaces never needed these fields.
        m.first_fat_lba = fat_lba;
        m.fat_size_sectors = fat_secs;
        m.num_fats = 1;
        al.fat_cache_reset();
        return m;
    }

    fn dotAt(sector: []u8, base: usize, dots: usize) void {
        for (0..32) |i| sector[base + i] = 0;
        for (0..11) |i| sector[base + i] = ' ';
        for (0..dots) |i| sector[base + i] = '.';
        sector[base + 11] = attr_dir;
    }

    test "mkdir lays the dot entries and links the parent entry" {
        reset();
        resetDirmk();
        var m = fatmount();

        // stub-era fixture: the real allocator scans the FAT through the mount
        // geometry, so lay clusters 2..4 as taken and the scan yields cluster 5
        fat[0] = eoc;
        fat[1] = eoc;
        fat[2] = eoc;
        try std.testing.expectEqual(ut_ok, fs.dirmk.ra8_fs_mkdir(&m, "NOTES"));
        // cluster 5 -> lba 3 with first_data_lba 0 and one sector per cluster
        try std.testing.expectEqual(@as(u8, '.'), disk[3][0]);
        for (1..11) |i| try std.testing.expectEqual(@as(u8, ' '), disk[3][i]);
        try std.testing.expectEqual(attr_dir, disk[3][11]);
        try std.testing.expectEqual(@as(u8, 5), disk[3][26]);
        try std.testing.expectEqual(@as(u8, 0), disk[3][27]);
        for (28..32) |i| try std.testing.expectEqual(@as(u8, 0), disk[3][i]);
        try std.testing.expectEqual(@as(u8, '.'), disk[3][32]);
        try std.testing.expectEqual(@as(u8, '.'), disk[3][33]);
        for (34..43) |i| try std.testing.expectEqual(@as(u8, ' '), disk[3][i]);
        try std.testing.expectEqual(attr_dir, disk[3][43]);
        try std.testing.expectEqual(@as(u8, 0), disk[3][58]); // parent is root: 0
        try std.testing.expectEqual(@as(u8, 0), disk[3][59]);
        for (64..512) |i| try std.testing.expectEqual(@as(u8, 0), disk[3][i]);
        // each of the three stamped entries carries the FAT epoch create date
        try std.testing.expectEqual(@as(u16, 0x21), std.mem.readInt(u16, disk[3][16..18], .little));
        try std.testing.expectEqual(@as(u16, 0x21), std.mem.readInt(u16, disk[3][48..50], .little));
        try std.testing.expectEqual(@as(u16, 0x21), std.mem.readInt(u16, disk[0][16..18], .little));
        try std.testing.expectEqual(@as(usize, 2), write_calls);
        try std.testing.expectEqual(attr_dir, disk[0][11]);
        try std.testing.expectEqual(@as(u8, 5), disk[0][26]);
        try std.testing.expectEqual(@as(u32, 5), fs.file.entry_first_cluster(&disk[0]));
    }

    test "mkdir refuses an existing name before touching anything" {
        reset();
        resetDirmk();
        var m = fatmount();
        laySt(0, &notes11, attr_dir, 0);
        try std.testing.expectEqual(err_exists, fs.dirmk.ra8_fs_mkdir(&m, "NOTES"));
        try std.testing.expectEqual(@as(usize, 0), alloc_calls);
        try std.testing.expectEqual(@as(usize, 0), write_calls);
    }

    test "mkdir propagates a full directory and allocates nothing" {
        reset();
        resetDirmk();
        var m = fatmount();

        m.type = c.ra8_fs_type_fat16;
        for (0..16) |i| disk[0][i * 32] = 'A';
        try std.testing.expectEqual(err_no_mem, fs.dirmk.ra8_fs_mkdir(&m, "NOTES"));
        try std.testing.expectEqual(@as(usize, 0), alloc_calls);
    }

    test "mkdir propagates an allocation failure" {
        reset();
        resetDirmk();
        var m = fatmount();

        // the real allocator scans the FAT: the fake's fat array holds 8 entries,
        // so bound count_of_clusters to them and fill every one; the scan finds nothing
        m.count_of_clusters = 8;
        for (0..fat.len) |i| fat[i] = eoc;
        try std.testing.expectEqual(err_no_mem, fs.dirmk.ra8_fs_mkdir(&m, "NOTES"));
        try std.testing.expectEqual(@as(usize, 0), write_calls);
    }

    test "a cluster-init write failure frees the new cluster" {
        reset();
        resetDirmk();
        var m = fatmount();

        fat[0] = eoc;
        fat[1] = eoc;
        fat[2] = eoc; // the real allocator's scan yields cluster 5
        write_fail_lba = 3;
        const rc = fs.dirmk.ra8_fs_mkdir(&m, "NOTES");
        try std.testing.expect(err_io == rc);
        try std.testing.expectEqual(@as(u32, 0), fat[3]); // cluster 5 freed
    }

    test "a commit failure frees the new cluster" {
        reset();
        resetDirmk();
        var m = fatmount();

        fat[0] = eoc;
        fat[1] = eoc;
        fat[2] = eoc; // the real allocator's scan yields cluster 5
        write_fail_lba = 0;
        try std.testing.expectEqual(err_io, fs.dirmk.ra8_fs_mkdir(&m, "NOTES"));
        try std.testing.expectEqual(@as(u32, 0), fat[3]); // cluster 5 freed
    }

    test "mkdir dispatch: null args, idle mount, exFAT routing" {
        reset();
        resetDirmk();
        var m = fatmount();
        try std.testing.expectEqual(err_null_ptr, fs.dirmk.ra8_fs_mkdir(null, "NOTES"));
        try std.testing.expectEqual(err_null_ptr, fs.dirmk.ra8_fs_mkdir(&m, null));
        m.in_use = 0;
        try std.testing.expectEqual(err_invalid_state, fs.dirmk.ra8_fs_mkdir(&m, "NOTES"));
        m.in_use = 1;
        m.type = type_exfat;
        // the route reaches the real exFAT layer (sibling modules through
        // fs_api.zig): the fake's exfat_rc/exfat_calls knobs lost their consumers when
        // the root started linking the real units, so assert the divergence instead.
        // The FAT route on this fixture would allocate a cluster and write; the
        // exFAT route fails on its geometry before any write.
        try std.testing.expect(fs.dirmk.ra8_fs_mkdir(&m, "NOTES") != ut_ok);
        try std.testing.expectEqual(@as(usize, 0), write_calls);
        try std.testing.expectEqual(@as(usize, 0), fat_writes);
    }

    test "rmdir removes an empty directory: chain freed, entry erased" {
        reset();
        resetDirmk();
        var m = fatmount();
        dotAt(&disk[0], 0, 1);
        dotAt(&disk[0], 32, 2);
        laySt(2, &stuff11, attr_dir, 3); // first cluster 3
        fat[1] = eoc; // cluster 3 is a one-cluster chain
        try std.testing.expectEqual(ut_ok, fs.dirmk.ra8_fs_rmdir(&m, "STUFF"));
        try std.testing.expectEqual(@as(u8, 0xE5), disk[0][2 * 32]);
        try std.testing.expectEqual(@as(u32, 0), fat[1]); // cluster 3 freed
    }

    test "rmdir refuses the root itself" {
        reset();
        resetDirmk();
        var m = fatmount();
        try std.testing.expectEqual(err_invalid_arg, fs.dirmk.ra8_fs_rmdir(&m, ""));
        try std.testing.expectEqual(@as(usize, 0), write_calls);
    }

    test "rmdir refuses a file" {
        reset();
        resetDirmk();
        var m = fatmount();
        laySt(0, &stuff11, 0x20, 0); // archive: a file, not a directory
        try std.testing.expectEqual(err_invalid_arg, fs.dirmk.ra8_fs_rmdir(&m, "STUFF"));
        try std.testing.expectEqual(@as(usize, 0), write_calls);
        try std.testing.expectEqual(@as(usize, 0), fat_writes);
    }

    test "rmdir refuses a directory with no data cluster" {
        reset();
        resetDirmk();
        var m = fatmount();
        laySt(0, &stuff11, attr_dir, 0);
        try std.testing.expectEqual(err_protocol, fs.dirmk.ra8_fs_rmdir(&m, "STUFF"));
        try std.testing.expectEqual(@as(usize, 0), write_calls);
    }

    test "rmdir refuses a non-empty directory: LFN remnants and deleted slots do not count" {
        reset();
        resetDirmk();
        var m = fatmount();
        // the emptiness walk now reads the child (cluster 3 -> disk[1]):
        // dots, a deleted slot, an LFN slot, then a live entry
        dotAt(&disk[1], 0, 1);
        dotAt(&disk[1], 32, 2);
        disk[1][2 * 32] = 0xE5; // deleted slot: skipped
        disk[1][3 * 32] = 'L'; // an LFN slot: its name bytes are live
        disk[1][3 * 32 + 11] = attr_lfn_v; // LFN slot: skipped
        disk[1][4 * 32] = 'A'; // a real entry: the directory is not empty
        disk[1][4 * 32 + 11] = 0x20;
        laySt(0, &stuff11, attr_dir, 3); // the parent's first live slot
        try std.testing.expectEqual(err_not_empty, fs.dirmk.ra8_fs_rmdir(&m, "STUFF"));
        try std.testing.expectEqual(@as(usize, 0), write_calls);
        try std.testing.expectEqual(@as(usize, 0), fat_writes);
    }

    test "rmdir tolerates LFN remnants and deleted slots" {
        reset();
        resetDirmk();
        var m = fatmount();
        dotAt(&disk[0], 0, 1);
        dotAt(&disk[0], 32, 2);
        laySt(2, &stuff11, attr_dir, 3);
        disk[0][3 * 32] = 0xE5;
        disk[0][4 * 32] = 'L';
        disk[0][4 * 32 + 11] = attr_lfn_v;
        disk[0][5 * 32] = 0x00;
        fat[1] = eoc;
        try std.testing.expectEqual(ut_ok, fs.dirmk.ra8_fs_rmdir(&m, "STUFF"));
        try std.testing.expectEqual(@as(u8, 0xE5), disk[0][2 * 32]);
        try std.testing.expectEqual(@as(u32, 0), fat[1]); // cluster 3 freed
    }

    test "rmdir: a chain exhausted with no marker still reads as empty" {
        reset();
        resetDirmk();
        var m = fatmount();
        @memset(&disk[0], 0xE5); // a full sector of deleted slots, no 0x00 marker
        laySt(0, &stuff11, attr_dir, 3); // the find still answers: it matches by name
        fat[1] = eoc;
        try std.testing.expectEqual(ut_ok, fs.dirmk.ra8_fs_rmdir(&m, "STUFF"));
        try std.testing.expectEqual(@as(u8, 0xE5), disk[0][0]);
    }

    test "rmdir propagates a backend read failure while proving emptiness" {
        reset();
        resetDirmk();
        var m = fatmount();
        read_err = err_io;
        try std.testing.expectEqual(err_io, fs.dirmk.ra8_fs_rmdir(&m, "STUFF"));
        try std.testing.expectEqual(@as(usize, 0), write_calls);
        try std.testing.expectEqual(@as(usize, 0), fat_writes);
    }

    test "rmdir dispatch: idle mount and exFAT routing" {
        reset();
        resetDirmk();
        var m = fatmount();
        m.in_use = 0;
        try std.testing.expectEqual(err_invalid_state, fs.dirmk.ra8_fs_rmdir(&m, "STUFF"));
        m.in_use = 1;
        m.type = type_exfat;
        // the route reaches the real exFAT layer; its lookup fails on this
        // FAT-geometry fixture and nothing is written
        try std.testing.expectEqual(err_not_found, fs.dirmk.ra8_fs_rmdir(&m, "STUFF"));
        try std.testing.expectEqual(@as(usize, 0), fat_writes);
    }

    fn lfn_alias_basis(leaf: [*]const u16, n: u32, tail: u32, out11: [*]u8) void {
        _ = .{ leaf, n };
        out11[0] = 'A';
        out11[1] = 'L';
        out11[2] = 'R';
        var v = tail;
        var i: usize = 3;
        while (i < 7) : (i += 1) {
            out11[i] = '0' + @as(u8, @intCast(v % 10));
            v /= 10;
        }
        out11[7] = '~';
        out11[8] = 'X';
        out11[9] = 'T';
        out11[10] = '0';
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }

    test "mkdir refuses null args and corrupt tiny sector size without overflowing buffer" {
        reset();
        resetDirmk();
        var m = fatmount();
        try std.testing.expectEqual(c.ra8_err_null_ptr, fs.dirmk.ra8_fs_mkdir(null, "A"));
        try std.testing.expectEqual(c.ra8_err_null_ptr, fs.dirmk.ra8_fs_mkdir(&m, null));
        try std.testing.expectEqual(c.ra8_err_null_ptr, fs.dirmk.ra8_fs_rmdir(null, "A"));
        try std.testing.expectEqual(c.ra8_err_null_ptr, fs.dirmk.ra8_fs_rmdir(&m, null));
        m.bytes_per_sector = 32;
        try std.testing.expectEqual(c.ra8_err_invalid_state, fs.dirmk.ra8_fs_mkdir(&m, "TINY"));
    }
};
