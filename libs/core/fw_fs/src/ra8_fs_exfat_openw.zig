//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `exfat_open_write`: open an exFAT file for writing or appending,
//! creating it when the leaf is missing.
//!
//! An existing file must be a writable regular file: not a directory, not
//! read-only, and with an entry set short enough to rewrite in place
//! (`exfat_set_writable`). Write mode frees its clusters and truncates;
//! append mode surveys the allocation so the stream can extend it. A missing
//! leaf is linked into the parent as a new, empty set. Path resolution, name
//! conversion, the set lookup, linking, cluster freeing and the set flush stay
//! in C, called via direct Zig module imports.
//!
//! Bounded loops: the FAT survey follows at most `count_of_clusters` links.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_exfat_dir = @import("ra8_fs_exfat_dir.zig");
const fs_exfat_mutate = @import("ra8_fs_exfat_mutate.zig");
const fs_exfat_read = @import("ra8_fs_exfat_read.zig");
const fs_exfat_stream = @import("ra8_fs_exfat_stream.zig");
const fs_exfat_write = @import("ra8_fs_exfat_write.zig");
const fs_fat_entry = @import("ra8_fs_fat_entry.zig");
const fs_fat_state = @import("ra8_fs_fat_state.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");

pub const File = c.FsFile;
const Mount = c.FsMount;
pub const ok: u16 = c.ra8_ok;
const err_invalid_state: u16 = c.ra8_err_invalid_state;
const err_invalid_arg: u16 = c.ra8_err_invalid_arg;
const err_access_denied: u16 = c.ra8_err_access_denied;
const err_no_mem: u16 = c.ra8_err_no_mem;
const err_protocol: u16 = c.ra8_err_protocol_error;
const err_not_supported: u16 = c.ra8_err_not_supported;
const err_not_found: u16 = c.ra8_err_not_found;

const first_data: u32 = @intCast(c.cluster_first_data);
const entry_bytes = c.exfat_entry_bytes;
const set_max = c.exfat_set_max_entries;
const name_cap = c.exfat_name_cap;

fn rd32(p: []const u8, off: usize) u32 {
    return std.mem.readInt(u32, p[off..][0..4], .little);
}

fn rd64(p: []const u8, off: usize) u64 {
    return std.mem.readInt(u64, p[off..][0..8], .little);
}

/// A fresh, empty handle on the set at `head`.
fn seed(f: *File, m: *Mount, head: *const c.ExfatSetPos, count: u32, mode: c.FsMode) void {
    f.mount = m;
    f.first_cluster = 0;
    f.cur_cluster = 0;
    f.walk_cache_idx = 0;
    f.walk_cache_cluster = 0;
    f.size_bytes = 0;
    f.offset = 0;
    f.dir_entry_lba = 0;
    f.dir_entry_idx = 0;
    f.valid_bytes = 0;
    f.entry_set_cluster = head.cluster;
    f.entry_set_index = head.index;
    f.entry_set_count = @intCast(count);
    f.alloc_clusters = 0;
    f.tail_cluster = 0;
    f.mode = mode;
    f.in_use = 1;
    f.no_fat_chain = 1;
    f.dirty = false;
}

fn release(f: *File) void {
    f.in_use = 0;
    f.mount = null;
}

/// Counts the clusters a file owns and finds its tail, so appends extend it.
pub fn surveyAlloc(f: *File) u16 {
    const m: *const Mount = f.mount orelse return err_invalid_state;
    const cbytes = fs_prim.cluster_bytes(m);
    if (f.first_cluster < first_data or f.size_bytes == 0) {
        f.first_cluster = 0;
        f.alloc_clusters = 0;
        f.tail_cluster = 0;
        f.no_fat_chain = 1;
        return ok;
    }
    if (cbytes == 0 or (f.first_cluster - first_data) >= m.count_of_clusters) return err_protocol;
    if (f.no_fat_chain != 0) {
        const cb64: u64 = cbytes;
        const alloc64: u64 = (f.size_bytes / cb64) + @intFromBool(f.size_bytes % cb64 != 0);
        const avail: u64 = m.count_of_clusters - (f.first_cluster - first_data);
        if (alloc64 == 0 or alloc64 > avail) return err_protocol;
        if (@as(u64, f.first_cluster) + (alloc64 - 1) > std.math.maxInt(u32)) return err_protocol;
        f.alloc_clusters = @intCast(alloc64);
        f.tail_cluster = f.first_cluster + (f.alloc_clusters - 1);
        return ok;
    }
    var clus = f.first_cluster;
    var owned: u32 = 1;
    var guard: u32 = 0;
    while (guard < m.count_of_clusters) : (guard += 1) {
        var next: u32 = 0;
        const e = fs_fat_entry.fat_get(m, clus, &next);
        if (e != ok) return e;
        if (fs_prim.is_eoc(m, next)) {
            f.alloc_clusters = owned;
            f.tail_cluster = clus;
            return ok;
        }
        if (next < first_data or (next - first_data) >= m.count_of_clusters) return err_protocol;
        clus = next;
        owned += 1;
    }
    return err_protocol;
}

fn truncate(f: *File, strm: [*]const u8) u16 {
    const m = f.mount orelse return err_invalid_state;
    const e = fs_exfat_mutate.exfat_free_clusters(m, strm);
    if (e != ok) return e;
    f.first_cluster = 0;
    f.cur_cluster = 0;
    f.walk_cache_idx = 0;
    f.walk_cache_cluster = 0;
    f.size_bytes = 0;
    f.valid_bytes = 0;
    f.offset = 0;
    f.alloc_clusters = 0;
    f.tail_cluster = 0;
    f.no_fat_chain = 1;
    return fs_exfat_stream.exfat_flush_set(f);
}

fn checkFound(count: u32, file_e: []const u8) u16 {
    const attr = file_e[c.exfat_off_file_attr];
    if (attr & c.exfat_attr_directory != 0) return err_invalid_arg;
    if (attr & c.exfat_attr_read_only != 0) return err_access_denied;
    if (count < c.exfat_set_min_entries) return err_protocol;
    if (count > c.exfat_set_writable) return err_not_supported;
    return ok;
}

fn openFound(m: *Mount, mode: c.FsMode, head: *const c.ExfatSetPos, count: u32, file_e: []const u8, strm: []const u8, out: *?*File) u16 {
    var e = checkFound(count, file_e);
    if (e != ok) return e;
    const f: *File = fs_fat_state.alloc_file_slot() orelse return err_no_mem;
    seed(f, m, head, count, mode);
    f.first_cluster = rd32(strm, c.exfat_strm_off_clus);
    f.size_bytes = @intCast(rd64(strm, c.exfat_strm_off_dlen));
    // ValidDataLength is a prefix of DataLength (spec sec 7.4.5); clamp a bad one.
    f.valid_bytes = @intCast(@min(rd64(strm, c.exfat_off_strm_valid), f.size_bytes));
    f.no_fat_chain = if (strm[c.exfat_strm_off_flags] & c.exfat_secflag_no_fat != 0) 1 else 0;
    if (mode == c.ra8_fs_mode_write) {
        e = truncate(f, strm.ptr);
    } else {
        e = surveyAlloc(f);
        f.cur_cluster = f.first_cluster;
        f.walk_cache_cluster = f.first_cluster;
        f.offset = f.size_bytes;
    }
    if (e != ok) {
        release(f);
        return e;
    }
    out.* = f;
    return ok;
}

fn openCreated(m: *Mount, dir: *const c.ExfatDir, name: [*]const u16, nlen: u32, mode: c.FsMode, out: *?*File) u16 {
    const f: *File = fs_fat_state.alloc_file_slot() orelse return err_no_mem;
    var head: c.ExfatSetPos = .{};
    var count: u32 = 0;
    const e = fs_exfat_write.exfat_link(m, dir, name, nlen, &head, &count);
    if (e != ok) {
        release(f);
        return e;
    }
    seed(f, m, &head, count, mode);
    out.* = f;
    return ok;
}

/// Opens `path` for `mode` (write or append), creating the leaf if missing.
pub fn exfat_open_write(m: *Mount, path: [*:0]const u8, mode: c.FsMode, out: *?*File) u16 {
    var parent: c.ExfatDir = .{};
    var leaf: ?[*:0]const u8 = null;
    var e = fs_exfat_dir.exfat_resolve_parent(m, path, &parent, &leaf);
    if (e != ok) return e;
    const leaf_ptr = leaf orelse return err_invalid_arg;
    var name: [name_cap]u16 = @splat(0);
    var nlen: u32 = 0;
    e = fs_exfat_read.exfat_name_to_units(m, leaf_ptr, &name, &nlen);
    if (e == err_no_mem) return err_invalid_arg; // a name too long to store
    if (e != ok) return e;
    if (nlen == 0) return err_invalid_arg;
    var pos: [set_max]c.ExfatSetPos = @splat(.{});
    var count: u32 = 0;
    var file_e: [entry_bytes]u8 = @splat(0);
    var strm: [entry_bytes]u8 = @splat(0);
    e = fs_exfat_mutate.exfat_find_set(m, &parent, leaf_ptr, &pos, set_max, &count, &file_e, &strm);
    if (e == ok) return openFound(m, mode, &pos[0], count, &file_e, &strm, out);
    if (e != err_not_found) return e;
    return openCreated(m, &parent, &name, nlen, mode, out);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // exFAT open-for-write (RA8FW-755). Real entry sets staged on the walker
    // fake: the root carries a "dir" directory set, its cluster carries f.bin.

    const fs = @import("root.zig");
    const fake = @import("fs_walker_fake.zig");
    const st = fs.fat_state;
    const ow = fs.exfat_openw;

    const write_mode: c.FsMode = c.ra8_fs_mode_write;
    const append_mode: c.FsMode = c.ra8_fs_mode_append;

    const ut_entry_bytes: usize = 32;
    const entry_file: u8 = @intCast(c.exfat_entry_file);
    const entry_stream: u8 = @intCast(c.exfat_entry_stream);
    const entry_name: u8 = 0xC1;
    const off_file_attr: usize = @intCast(c.exfat_off_file_attr);
    const off_file_secnt: usize = @intCast(c.exfat_off_file_secnt);
    const strm_off_flags: usize = @intCast(c.exfat_strm_off_flags);
    const strm_off_nlen: usize = @intCast(c.exfat_strm_off_nlen);
    const off_strm_valid: usize = @intCast(c.exfat_off_strm_valid);
    const strm_off_clus: usize = @intCast(c.exfat_strm_off_clus);
    const strm_off_dlen: usize = @intCast(c.exfat_strm_off_dlen);
    const name_off: usize = @intCast(c.exfat_name_off);
    const no_fat: u8 = @intCast(c.exfat_secflag_no_fat);
    const eoc: u32 = 0xFFFF_FFFF;

    /// The dir cluster hosting f.bin: cluster 3 lands on LBA 2, which the fake
    /// serves from disk[1] (first_data_lba 1, one sector per cluster).
    const dir_clus: u32 = 3;
    const fbin_slot: usize = 2;

    fn wr32(p: []u8, at: usize, v: u32) void {
        p[at] = @truncate(v);
        p[at + 1] = @truncate(v >> 8);
        p[at + 2] = @truncate(v >> 16);
        p[at + 3] = @truncate(v >> 24);
    }

    fn wr64(p: []u8, at: usize, v: u64) void {
        wr32(p, at, @truncate(v));
        wr32(p, at + 4, @truncate(v >> 32));
    }

    fn ut_rd32(p: []const u8, at: usize) u32 {
        return @as(u32, p[at]) | (@as(u32, p[at + 1]) << 8) | (@as(u32, p[at + 2]) << 16) | (@as(u32, p[at + 3]) << 24);
    }

    fn layName(p: []u8, base: usize, name: []const u8) void {
        p[base] = entry_name;
        for (name, 0..) |ch, i| p[base + name_off + i * 2] = ch;
        p[base + name_off + name.len * 2] = 0xFF;
        p[base + name_off + name.len * 2 + 1] = 0xFF;
    }

    /// Lay one real set (File + Stream + secnt - 1 secondaries) at `slot` of a
    /// flat 512-byte sector image.
    fn laySet(p: []u8, slot: usize, name: []const u8, attr: u8, first: u32, dlen: u64, flags: u8, secnt: u8) void {
        const base = slot * ut_entry_bytes;
        p[base] = entry_file;
        p[base + off_file_secnt] = secnt;
        p[base + off_file_attr] = attr;
        const s = base + ut_entry_bytes;
        p[s] = entry_stream;
        p[s + strm_off_flags] = flags;
        p[s + strm_off_nlen] = @intCast(name.len);
        wr32(p, s + strm_off_clus, first);
        wr32(p, s + strm_off_dlen, @truncate(dlen));
        wr32(p, s + strm_off_dlen + 4, @truncate(dlen >> 32));
        wr64(p, s + off_strm_valid, dlen);
        var i: usize = 1;
        while (i < secnt) : (i += 1) {
            layName(p, base + i * ut_entry_bytes + ut_entry_bytes, name);
        }
        // The set's checksum covers the whole set; stamp it real.
        _ = fs.exfat_write.exfat_set_checksum(@ptrCast(&p[base]), @intCast(secnt * ut_entry_bytes + ut_entry_bytes));
    }

    /// An existing file: the root carries a real "dir" directory set whose
    /// cluster holds f.bin's set with the given attributes and stream fields.
    fn existing(attr: u8, clus: u32, len: u64, valid: u64, flags: u8) void {
        existingCount(attr, clus, len, valid, flags, 2);
    }

    fn existingCount(attr: u8, clus: u32, len: u64, valid: u64, flags: u8, secnt: u8) void {
        _ = valid;
        fake.reset(c.ra8_fs_type_exfat);
        fake.mount_store.count_of_clusters = 128;
        // Root: reset stages the two system entries; "dir" follows at slot 2.
        laySet(std.mem.sliceAsBytes(fake.dir[2..5]), 0, "dir", @intCast(c.exfat_attr_directory), dir_clus, 512, no_fat, 2);
        // The dir cluster: two name entries the scan skips, then f.bin's set.
        const d: []u8 = &fake.disk[1];
        d[0] = entry_name;
        d[32] = entry_name;
        laySet(d, fbin_slot, "f.bin", attr, clus, len, flags, secnt);
        // A flags==0 stream walks the FAT: end the chain at its first cluster.
        if (flags == 0) fake.fat[clus] = eoc;
    }

    fn open(mode: c.FsMode, out: *?*ow.File) u16 {
        return ow.exfat_open_write(&fake.mount_store, "/dir/f.bin", mode, out);
    }

    fn openAt(path: [*:0]const u8, mode: c.FsMode, out: *?*ow.File) u16 {
        return ow.exfat_open_write(&fake.mount_store, path, mode, out);
    }

    test "write mode frees the clusters and truncates" {
        existing(0, 10, 8192, 8192, 0);
        var f: ?*ow.File = null;
        try std.testing.expectEqual(ow.ok, open(write_mode, &f));
        const h = f.?;
        try std.testing.expectEqual(@as(u32, 0), h.first_cluster);
        try std.testing.expectEqual(@as(u64, 0), @as(u64, h.size_bytes));
        try std.testing.expectEqual(@as(u32, 3), @as(u32, h.entry_set_count));
        try std.testing.expectEqual(@as(u32, 2), @as(u32, h.entry_set_index));
        try std.testing.expectEqual(@as(u32, 1), @as(u32, h.in_use));
    }

    test "append on a contiguous file sizes the run and clamps valid length" {
        existing(0, 10, 9000, 10000, no_fat);
        var f: ?*ow.File = null;
        try std.testing.expectEqual(ow.ok, open(append_mode, &f));
        const h = f.?;
        try std.testing.expectEqual(@as(u32, 18), h.alloc_clusters); // ceil(9000 / 512)
        try std.testing.expectEqual(@as(u32, 27), h.tail_cluster);
        try std.testing.expectEqual(@as(u64, 9000), @as(u64, h.valid_bytes));
        try std.testing.expectEqual(@as(u64, 9000), @as(u64, h.offset));
        try std.testing.expectEqual(@as(u32, 10), h.cur_cluster);
    }

    test "append on a FAT-chained file walks the chain; a bad link is refused" {
        existing(0, 10, 5000, 5000, 0);
        fake.fat[10] = 11;
        fake.fat[11] = eoc;
        var f: ?*ow.File = null;
        try std.testing.expectEqual(ow.ok, open(append_mode, &f));
        try std.testing.expectEqual(@as(u32, 2), f.?.alloc_clusters);
        try std.testing.expectEqual(@as(u32, 11), f.?.tail_cluster);

        existing(0, 10, 5000, 5000, 0);
        fake.fat[10] = 1;
        f = null;
        try std.testing.expectEqual(@as(u16, c.ra8_err_protocol_error), open(append_mode, &f));
        try std.testing.expect(f == null);
        try std.testing.expectEqual(@as(u32, 0), @as(u32, st.file_slots[1].in_use));
    }

    test "directories, read-only files and unwritable sets are refused" {
        var f: ?*ow.File = null;
        existing(@intCast(c.exfat_attr_directory), 10, 1, 1, 0);
        try std.testing.expectEqual(@as(u16, c.ra8_err_invalid_arg), open(write_mode, &f));
        existing(@intCast(c.exfat_attr_read_only), 10, 1, 1, 0);
        try std.testing.expectEqual(@as(u16, c.ra8_err_access_denied), open(append_mode, &f));
        existingCount(0, 10, 1, 1, 0, 7);
        try std.testing.expectEqual(@as(u16, c.ra8_err_not_supported), open(write_mode, &f));
        existingCount(0, 10, 1, 1, 0, 1);
        try std.testing.expectEqual(@as(u16, c.ra8_err_protocol_error), open(write_mode, &f));
        try std.testing.expect(f == null);
    }

    test "a missing leaf is created as an empty set" {
        fake.reset(c.ra8_fs_type_exfat);
        fake.mount_store.count_of_clusters = 30;
        laySet(std.mem.sliceAsBytes(fake.dir[2..5]), 0, "dir", @intCast(c.exfat_attr_directory), dir_clus, 512, no_fat, 2);
        var f: ?*ow.File = null;
        try std.testing.expectEqual(ow.ok, open(write_mode, &f));
        try std.testing.expectEqual(@as(u32, 3), @as(u32, f.?.entry_set_count));
        try std.testing.expectEqual(@as(u32, 0), f.?.first_cluster);

        fake.reset(c.ra8_fs_type_exfat);
        fake.mount_store.count_of_clusters = 30;
        laySet(std.mem.sliceAsBytes(fake.dir[2..5]), 0, "dir", @intCast(c.exfat_attr_directory), dir_clus, 512, no_fat, 2);
        st.filesFill();
        f = null;
        try std.testing.expectEqual(@as(u16, c.ra8_err_no_mem), open(write_mode, &f));
    }

    test "path, name and lookup errors pass through" {
        var f: ?*ow.File = null;
        fake.reset(c.ra8_fs_type_exfat);
        try std.testing.expectEqual(@as(u16, c.ra8_err_not_found), openAt("/nope/f.bin", write_mode, &f));
        fake.reset(c.ra8_fs_type_exfat);
        var long_name: [67]u8 = @splat('a');
        long_name[66] = 0;
        try std.testing.expectEqual(@as(u16, c.ra8_err_invalid_arg), openAt(long_name[0..66 :0], write_mode, &f));
        fake.reset(c.ra8_fs_type_exfat);
        try std.testing.expectEqual(@as(u16, c.ra8_err_invalid_arg), openAt("", write_mode, &f));
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};
