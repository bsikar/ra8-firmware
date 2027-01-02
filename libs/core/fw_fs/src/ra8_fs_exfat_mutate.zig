//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exFAT mutation helpers: locate directory-entry sets on the volume, free
//! cluster runs and bitmap bits, rewrite or retire entry sets, unlink files,
//! rename/move entries within or across directories with I/O error rollback,
//! and list directory contents.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_alloc = @import("ra8_fs_alloc.zig");
const fs_exfat_dir = @import("ra8_fs_exfat_dir.zig");
const fs_exfat_hash = @import("ra8_fs_exfat_hash.zig");
const fs_exfat_read = @import("ra8_fs_exfat_read.zig");
const fs_exfat_write = @import("ra8_fs_exfat_write.zig");
const fs_fat_bytes = @import("ra8_fs_fat_bytes.zig");
const fs_fat_entry = @import("ra8_fs_fat_entry.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");
const fs_time = @import("ra8_fs_time.zig");
const fs_utf = @import("ra8_fs_utf.zig");
const fat_prim = @import("ra8_fs_fat_prim.zig");
const exfat_write = @import("ra8_fs_exfat_write.zig");

const ok: u16 = c.ra8_ok;
const not_found: u16 = c.ra8_err_not_found;
const no_mem: u16 = c.ra8_err_no_mem;
const invalid_arg: u16 = c.ra8_err_invalid_arg;
const access_denied: u16 = c.ra8_err_access_denied;
const protocol_error: u16 = c.ra8_err_protocol_error;
const invalid_size: u16 = c.ra8_err_invalid_size;
const exists: u16 = c.ra8_err_exists;
const hash_off: u32 = @intCast(c.exfat_off_strm_hash);

const first_data: u32 = @intCast(c.cluster_first_data);
const entry_bytes: u32 = @intCast(c.exfat_entry_bytes);
const name_cap: u32 = @intCast(c.exfat_name_cap);
const name_per_entry: u32 = @intCast(c.exfat_name_per_entry);
const scan_limit: u32 = @intCast(c.exfat_scan_limit);
const set_max_entries: u32 = @intCast(c.exfat_set_max_entries);

const entry_eod: u8 = @intCast(c.exfat_entry_eod);
const entry_file: u8 = @intCast(c.exfat_entry_file);
const entry_stream: u8 = @intCast(c.exfat_entry_stream);
const entry_name: u8 = @intCast(c.exfat_entry_name);
const inuse_bit: u8 = @intCast(c.exfat_inuse_bit);
const secflag_no_fat: u8 = @intCast(c.exfat_secflag_no_fat);
const attr_directory: u8 = @intCast(c.exfat_attr_directory);
const attr_read_only: u8 = @intCast(c.exfat_attr_read_only);

const bit_shift: u5 = @intCast(c.exfat_bit_shift);
const bit_mask: u32 = @intCast(c.exfat_bit_mask);
const strm_off_flags: u32 = @intCast(c.exfat_strm_off_flags);
const strm_off_nlen: u32 = @intCast(c.exfat_strm_off_nlen);
const strm_off_clus: u32 = @intCast(c.exfat_strm_off_clus);
const strm_off_dlen: u32 = @intCast(c.exfat_strm_off_dlen);
const off_file_secnt: u32 = @intCast(c.exfat_off_file_secnt);
const off_file_attr: u32 = @intCast(c.exfat_off_file_attr);
const off_file_csum: u32 = @intCast(c.exfat_off_file_csum);
const name_off: u32 = @intCast(c.exfat_name_off);
const name_u8_cap: u32 = @intCast(c.exfat_name_u8_cap);
const max_set_bytes: u32 = @intCast(c.exfat_max_set_bytes);

inline fn rd32(p: [*]const u8, at: u32) u32 {
    return @as(u32, p[at]) | (@as(u32, p[at + 1]) << 8) |
        (@as(u32, p[at + 2]) << 16) | (@as(u32, p[at + 3]) << 24);
}

inline fn rd64(p: [*]const u8, at: u32) u64 {
    return @as(u64, rd32(p, at)) | (@as(u64, rd32(p, at + 4)) << 32);
}

/// Clear `count` bits for `clus` and its successors in the cluster bitmap,
/// keeping the loaded-sector cache across the run and writing the sector
/// back once at the end. Every freed cluster pulls the allocation hint back
/// to the space just released, or the next create would step over it and
/// only find it after a full rescan.
pub fn exfat_bitmap_clear(m: *const c.FsMount, bmp_lba: u64, clus: u32, count: u32) u16 {
    if (count == 0) return ok;
    const bps = fs_prim.bps(m);
    if (bps == 0 or clus < first_data) return protocol_error;
    const start_idx = clus - first_data;
    if (start_idx >= m.count_of_clusters or count > m.count_of_clusters - start_idx) return protocol_error;
    var loaded: u64 = std.math.maxInt(u64);
    const sec = fs_fat_bytes.sec_io();
    var k: u32 = 0;
    while (k < count) : (k += 1) {
        const idx: u32 = start_idx + k;
        const byte_off: u32 = idx >> bit_shift;
        const lba: u64 = bmp_lba + @as(u64, byte_off / bps);
        const byte: u32 = byte_off % bps;
        const bit: u5 = @intCast(idx & bit_mask);
        const e = fs_exfat_write.exfat_bmp_switch(m, lba, &loaded, sec);
        if (e != ok) return e;
        sec[byte] &= ~@as(u8, @truncate(@as(u32, 1) << bit));
        fs_alloc.alloc_hint_lower(m, idx + first_data);
    }
    return fs_prim.write_sector(m, loaded, sec);
}

/// Consume a set's secondary entries, recording positions and matching.
/// Reads the `sc` secondaries following a File entry, snapshots each entry's
/// position into `pos` starting at slot 1, and checks the set against
/// `name`: the first secondary must be a Stream entry with the right
/// NameLength, the rest must be Name entries whose UTF-16 chunks equal the
/// name. The cursor always consumes all `sc` entries so the caller's walk
/// stays aligned. Helper of `exfat_find_set`.
pub fn exfat_take_set(m: *const c.FsMount, cur: *c.ExfatCursor, name: [*]const u16, nlen: u32, sc: u32, pos: [*]c.ExfatSetPos, strm_copy: ?[*]u8, out_match: *u8) u16 {
    if (sc < c.exfat_set_min_entries - 1) return protocol_error;
    var matched: u8 = 1;
    var k: u32 = 0;
    while (k < sc) : (k += 1) {
        var se: [entry_bytes]u8 = @splat(0);
        const r = fs_exfat_read.exfat_next_entry(m, cur, &se);
        if (r != ok) {
            return r;
        }
        // AFTER the read: next_entry may cross a cluster boundary before
        // reading, so the entry lives at the cursor's CURRENT cluster, one
        // slot back (it has already advanced past what it read).
        pos[1 + k] = .{ .cluster = cur.cluster, .index = cur.entry_in_cluster -% 1 };
        if (k == 0) {
            if (se[0] != entry_stream) {
                matched = 0;
                continue;
            }
            if (@as(u32, se[strm_off_nlen]) != nlen) {
                matched = 0;
                continue;
            }
            if (strm_copy) |dst| @memcpy(dst[0..entry_bytes], &se);
            continue;
        }
        if (matched == 0) {
            continue;
        }
        if (se[0] != entry_name) {
            matched = 0;
            continue;
        }
        const cpos: u32 = (k - 1) * name_per_entry;
        if (fs_exfat_read.exfat_name_chunk_eq(&se, name, cpos, nlen) == 0) {
            matched = 0;
        }
    }
    out_match.* = matched;
    return ok;
}

/// Test one File entry set against a needle, recording its positions. On a
/// match fills `pos` and `out_count`; otherwise reports not_found so the
/// caller keeps scanning. Helper of `exfat_find_set`.
pub fn exfat_try_set(m: *const c.FsMount, cur: *c.ExfatCursor, at: c.ExfatSetPos, e: [*]const u8, need: [*]const u16, nlen: u32, pos: [*]c.ExfatSetPos, max_pos: u32, out_count: *u32, file_copy: ?[*]u8, strm_copy: ?[*]u8) u16 {
    const sc: u32 = e[off_file_secnt];
    const total: u32 = 1 +% sc;
    if (total > max_pos) {
        return no_mem;
    }
    pos[0] = at;
    if (file_copy) |dst| @memcpy(dst[0..entry_bytes], e[0..entry_bytes]);
    var matched: u8 = 0;
    const r = exfat_take_set(m, cur, need, nlen, sc, pos, strm_copy, &matched);
    if (r != ok) {
        return r;
    }
    if (matched == 1) {
        out_count.* = total;
        return ok;
    }
    return not_found;
}

/// One aligned walk of a directory, locating the File entry set whose name
/// equals `path`: leading slashes are stripped so "/name" matches as FAT
/// does, every non-File entry is skipped, and a set is consumed whole before
/// it is judged. The set's positions land in `pos` (File entry first), the
/// File and Stream entries land in the copies, and `out_count` carries
/// 1 + SecondaryCount.
pub fn exfat_find_set(m: *const c.FsMount, dir: *const c.ExfatDir, path: [*:0]const u8, pos: [*]c.ExfatSetPos, max_pos: u32, out_count: *u32, file_copy: ?[*]u8, strm_copy: ?[*]u8) u16 {
    var p = path;
    while (p[0] == '/') {
        p += 1;
    }
    var need: [name_cap]u16 = @splat(0);
    var nlen: u32 = 0;
    const ne = fs_exfat_read.exfat_needle_units(m, p, &need, &nlen, not_found);
    if (ne != ok) {
        return ne;
    }
    var cur: c.ExfatCursor = .{};
    fs_exfat_read.exfat_cursor_init(dir, &cur);
    while (cur.scanned < scan_limit) {
        var e: [entry_bytes]u8 = @splat(0);
        var r = fs_exfat_read.exfat_next_entry(m, &cur, &e);
        if (r != ok) {
            return r;
        }
        // AFTER the read (see take_set): the File entry lives at the cursor's
        // current cluster, one slot back, so a set whose File entry is the
        // first of a grown cluster is recorded where it truly is.
        const at: c.ExfatSetPos = .{ .cluster = cur.cluster, .index = cur.entry_in_cluster -% 1 };
        if (e[0] == entry_eod) {
            return not_found;
        }
        if (e[0] != entry_file) {
            continue;
        }
        r = exfat_try_set(m, &cur, at, &e, &need, nlen, pos, max_pos, out_count, file_copy, strm_copy);
        if (r != not_found) {
            return r;
        }
    }
    return protocol_error;
}

/// Rewrite one 32-byte directory entry at a recorded position. Thin wrapper
/// over `exfat_write_dir_set` for a single entry.
pub fn exfat_put_entry(m: *const c.FsMount, where: *const c.ExfatSetPos, entry: [*]const u8) u16 {
    return fs_exfat_write.exfat_write_dir_set(m, where.cluster, where.index, entry, entry_bytes);
}

/// Free a file's clusters in the allocation bitmap only: the whole run when
/// the stream says NoFatChain (the full 64-bit DataLength is read, since
/// only the low word under-counted a >4 GiB file's clusters), otherwise the
/// FAT chain cluster by cluster until an end-of-chain marker. A first
/// cluster below the data region or a zero DataLength has nothing to free.
pub fn exfat_free_clusters(m: *const c.FsMount, strm: [*]const u8) u16 {
    const first: u32 = rd32(strm, strm_off_clus);
    const size: u64 = rd64(strm, strm_off_dlen);
    if (first < first_data) {
        return ok;
    }
    if (size == 0) {
        return ok;
    }
    var bmp_lba: u64 = 0;
    const e = fs_alloc.exfat_bitmap_lba(m, &bmp_lba);
    if (e != ok) {
        return e;
    }
    const cluster_bytes = fs_prim.cluster_bytes(m);
    const nofat: u8 = if ((strm[strm_off_flags] & secflag_no_fat) != 0) 1 else 0;
    if (cluster_bytes == 0 or (first - first_data) >= m.count_of_clusters) return protocol_error;
    if (nofat == 1) {
        const cb64: u64 = cluster_bytes;
        const count64: u64 = (size / cb64) + @intFromBool(size % cb64 != 0);
        if (count64 > m.count_of_clusters - (first - first_data)) return protocol_error;
        return exfat_bitmap_clear(m, bmp_lba, first, @intCast(count64));
    }
    var clus = first;
    var guard: u32 = 0;
    while (guard < m.count_of_clusters) : (guard += 1) {
        if (clus < first_data or (clus - first_data) >= m.count_of_clusters) return protocol_error;
        const e2 = exfat_bitmap_clear(m, bmp_lba, clus, 1);
        if (e2 != ok) {
            return e2;
        }
        var next: u32 = 0;
        const e3 = fs_fat_entry.fat_get(m, clus, &next);
        if (e3 != ok) {
            return e3;
        }
        if (fs_prim.is_eoc(m, next)) {
            return ok;
        }
        clus = next;
    }
    return protocol_error;
}

/// Mark every entry of a located set as deleted: each entry is re-read at
/// its recorded position (a single-entry read; contig_end is irrelevant
/// because this cursor never advances past the entry it was aimed at) and
/// rewritten with the in-use bit cleared.
pub fn exfat_drop_set(m: *const c.FsMount, pos: [*]const c.ExfatSetPos, count: u32) u16 {
    var k: u32 = 0;
    while (k < count) : (k += 1) {
        var one: c.ExfatCursor = .{
            .cluster = pos[k].cluster,
            .entry_in_cluster = pos[k].index,
            .scanned = 0,
            .contig_end = 0,
        };
        var entry: [entry_bytes]u8 = @splat(0);
        const e = fs_exfat_read.exfat_next_entry(m, &one, &entry);
        if (e != ok) {
            return e;
        }
        entry[0] &= ~inuse_bit;
        const e2 = exfat_put_entry(m, &pos[k], &entry);
        if (e2 != ok) {
            return e2;
        }
    }
    return ok;
}

/// Unlink a file whose entry set was already located in `dir` by name. A
/// directory's entry set looks like a file's, so it is refused before the
/// chain holding every child could be handed to free_clusters -- silent,
/// unrecoverable loss otherwise. The read-only attribute is honored the
/// same way: a denied unlink is a no-op.
pub fn exfat_unlink_at(m: *const c.FsMount, dir: *const c.ExfatDir, name: [*:0]const u8) u16 {
    var pos: [set_max_entries]c.ExfatSetPos = @splat(.{});
    var count: u32 = 0;
    var file_e: [entry_bytes]u8 = @splat(0);
    var strm_e: [entry_bytes]u8 = @splat(0);
    const e = exfat_find_set(m, dir, name, &pos, set_max_entries, &count, &file_e, &strm_e);
    if (e != ok) {
        return e;
    }
    if ((file_e[off_file_attr] & attr_directory) != 0) {
        return invalid_arg;
    }
    if ((file_e[off_file_attr] & attr_read_only) != 0) {
        return access_denied;
    }
    const de = exfat_drop_set(m, &pos, count);
    if (de != ok) {
        return de;
    }
    return exfat_free_clusters(m, &strm_e);
}

/// Unlink a file by path: resolve the parent directory, then refuse the
/// root itself ("/" resolves to an empty leaf, and the root is not a file).
pub fn exfat_unlink(m: *const c.FsMount, path: [*:0]const u8) u16 {
    var parent: c.ExfatDir = .{};
    var leaf: ?[*:0]const u8 = null;
    const e = fs_exfat_dir.exfat_resolve_parent(m, path, &parent, &leaf);
    if (e != ok) {
        return e;
    }
    const leaf_ptr = leaf orelse return invalid_arg;
    if (fs_exfat_read.strlen(leaf_ptr) == 0) {
        return invalid_arg;
    }
    return exfat_unlink_at(m, &parent, leaf_ptr);
}

inline fn rd16(p: [*]const u8, at: u32) u16 {
    return @as(u16, p[at]) | (@as(u16, p[at + 1]) << 8);
}

/// Assemble a file's directory set under a new name, keeping its data.
/// Starts from the file's current File + Stream entries so every field that
/// is NOT the name rides across untouched: the create / modify timestamps,
/// the attributes, FirstCluster, DataLength, ValidDataLength and the
/// secondary flags. Overwrites exactly what a rename changes -- the File
/// entry's SecondaryCount, the Stream entry's NameLength + NameHash, and a
/// run of Name entries carrying fifteen UTF-16 units apiece. The access
/// stamp is refreshed just before the SetChecksum is recomputed over the
/// whole set. A name of 16+ units needs more than one Name entry, so the
/// built set can be longer OR shorter than the one on the volume; that is
/// why the placement below decides where the result lands.
pub fn exfat_build_rename_set(set: [*]u8, file_e: [*]const u8, strm_e: [*]const u8, new_name: [*]const u16, new_len: u32) u32 {
    const name_entries: u32 = (new_len + name_per_entry - 1) / name_per_entry;
    const sec_count: u32 = 1 + name_entries;
    const total: u32 = (1 + sec_count) * entry_bytes;
    @memset(set[0..total], 0);
    @memcpy(set[0..entry_bytes], file_e[0..entry_bytes]);
    @memcpy(set[entry_bytes .. entry_bytes * 2], strm_e[0..entry_bytes]);
    set[off_file_secnt] = @truncate(sec_count);
    const strm = set[entry_bytes .. entry_bytes * 2];
    strm[strm_off_nlen] = @truncate(new_len);
    fat_prim.wr16(strm[hash_off..].ptr, fs_exfat_hash.exfat_name_hash(new_name, new_len));
    var n: u32 = 0;
    while (n < name_entries) : (n += 1) {
        const ne = set[(2 + n) * entry_bytes .. (3 + n) * entry_bytes];
        ne[0] = entry_name;
        var ch: u32 = 0;
        while (ch < name_per_entry) : (ch += 1) {
            const p: u32 = (n * name_per_entry) + ch;
            if (p < new_len) {
                fat_prim.wr16(ne[name_off + (ch * 2) ..].ptr, new_name[p]);
            }
        }
    }
    // Access stamp only, and before the checksum that covers it. Same
    // reasoning as the FAT rename: the name moved, the bytes did not, so
    // LastModified must not move or every backup tool concludes the file
    // changed.
    fs_time.exfat_file_stamp_access(set);
    fat_prim.wr16(set + off_file_csum, exfat_write.exfat_set_checksum(set, total));
    return total;
}

/// Resolve a rename's two paths to their source and destination parent
/// directories plus both leaves. Supports both same-directory renames and
/// cross-directory moves. Both leaves must be real names -- the volume root
/// is neither renameable nor a legal destination.
pub fn exfat_rename_prepare(
    m: *const c.FsMount,
    old_path: [*:0]const u8,
    new_path: [*:0]const u8,
    out_old_parent: *c.ExfatDir,
    out_new_parent: *c.ExfatDir,
    out_old: *?[*:0]const u8,
    out_new: *?[*:0]const u8,
) u16 {
    var op: c.ExfatDir = .{};
    var ol: ?[*:0]const u8 = null;
    const e1 = fs_exfat_dir.exfat_resolve_parent(m, old_path, &op, &ol);
    if (e1 != ok) {
        return e1;
    }
    var np: c.ExfatDir = .{};
    var nl: ?[*:0]const u8 = null;
    const e2 = fs_exfat_dir.exfat_resolve_parent(m, new_path, &np, &nl);
    if (e2 != ok) {
        return e2;
    }
    const ol_ptr = ol orelse return invalid_arg;
    const nl_ptr = nl orelse return invalid_arg;
    if (fs_exfat_read.strlen(ol_ptr) == 0) {
        return invalid_arg;
    }
    if (fs_exfat_read.strlen(nl_ptr) == 0) {
        return invalid_arg;
    }
    out_old_parent.* = op;
    out_new_parent.* = np;
    out_old.* = ol_ptr;
    out_new.* = nl_ptr;
    return ok;
}

/// Check whether `target_path`'s parent chain passes through `ancestor_cluster`.
/// Prevents moving a directory into itself or into one of its descendants,
/// which would detach the subtree into a cycle and orphan its clusters.
fn exfat_path_has_ancestor(m: *const c.FsMount, ancestor_cluster: u32, target_path: [*:0]const u8, out_found: *bool) u16 {
    out_found.* = false;
    if (ancestor_cluster < first_data) return ok;
    var p = target_path;
    while (p[0] == '/') p += 1;
    var cur: c.ExfatDir = .{};
    fs_exfat_read.exfat_dir_root(m, &cur);
    const path_depth: u32 = @intCast(c.exfat_path_depth);
    var depth: u32 = 0;
    while (depth < path_depth) : (depth += 1) {
        var end = p;
        var nlen: u32 = 0;
        while (end[0] != 0 and end[0] != '/') {
            end += 1;
            nlen += 1;
        }
        if (end[0] == 0) return ok;
        if (nlen == 0 or nlen >= name_u8_cap) return invalid_arg;
        var seg: [name_u8_cap]u8 = @splat(0);
        @memcpy(seg[0..nlen], p[0..nlen]);
        seg[nlen] = 0;
        var strm: [entry_bytes]u8 = @splat(0);
        var attr: u8 = 0;
        const fe = fs_exfat_read.exfat_find(m, &cur, @ptrCast(&seg), &strm, &attr);
        if (fe != ok) return fe;
        if ((attr & attr_directory) == 0) return not_found;
        var next: c.ExfatDir = .{};
        fs_exfat_read.exfat_dir_from_set(m, &strm, &next);
        if (next.cluster == ancestor_cluster) {
            out_found.* = true;
            return ok;
        }
        cur = next;
        p = end;
        while (p[0] == '/') p += 1;
    }
    return invalid_arg;
}

/// Best-effort rollback for a partially or fully written entry set: clears the
/// in-use bit of any slot in `pos[0..count]` that currently carries it, leaving
/// EOD markers (0x00) untouched.
fn exfat_rollback_written_set(m: *const c.FsMount, pos: [*]const c.ExfatSetPos, count: u32) void {
    var k: u32 = 0;
    while (k < count) : (k += 1) {
        var one: c.ExfatCursor = .{
            .cluster = pos[k].cluster,
            .entry_in_cluster = pos[k].index,
            .scanned = 0,
            .contig_end = 0,
        };
        var entry: [entry_bytes]u8 = @splat(0);
        if (fs_exfat_read.exfat_next_entry(m, &one, &entry) != ok) continue;
        if ((entry[0] & inuse_bit) == 0) continue;
        entry[0] &= ~inuse_bit;
        _ = exfat_put_entry(m, &pos[k], &entry);
    }
}

/// Restore the in-use bit on `pos[0..count]` during rollback of a partial drop.
fn exfat_restore_set(m: *const c.FsMount, pos: [*]const c.ExfatSetPos, count: u32) u16 {
    var k: u32 = 0;
    while (k < count) : (k += 1) {
        var one: c.ExfatCursor = .{
            .cluster = pos[k].cluster,
            .entry_in_cluster = pos[k].index,
            .scanned = 0,
            .contig_end = 0,
        };
        var entry: [entry_bytes]u8 = @splat(0);
        const re = fs_exfat_read.exfat_next_entry(m, &one, &entry);
        if (re != ok) return re;
        entry[0] |= inuse_bit;
        const we = exfat_put_entry(m, &pos[k], &entry);
        if (we != ok) return we;
    }
    return ok;
}

/// Retire `old_pos[0..old_count]` with rollback of `new_pos[0..new_count]` if
/// retiring the source set fails on I/O. If a failure happens after retiring
/// `k > 0` source entries, the already-retired source entries are first restored
/// (re-setting the in-use bit); only if that restore succeeds is the newly
/// written destination set rolled back, guaranteeing the file's clusters are
/// neither duplicated nor orphaned.
fn exfat_drop_old_with_rollback(
    m: *const c.FsMount,
    old_pos: [*]const c.ExfatSetPos,
    old_count: u32,
    new_pos: [*]const c.ExfatSetPos,
    new_count: u32,
) u16 {
    var k: u32 = 0;
    while (k < old_count) : (k += 1) {
        var one: c.ExfatCursor = .{
            .cluster = old_pos[k].cluster,
            .entry_in_cluster = old_pos[k].index,
            .scanned = 0,
            .contig_end = 0,
        };
        var entry: [entry_bytes]u8 = @splat(0);
        const re = fs_exfat_read.exfat_next_entry(m, &one, &entry);
        if (re != ok) {
            if (exfat_restore_set(m, old_pos, k) == ok) {
                exfat_rollback_written_set(m, new_pos, new_count);
            }
            return re;
        }
        entry[0] &= ~inuse_bit;
        const we = exfat_put_entry(m, &old_pos[k], &entry);
        if (we != ok) {
            if (exfat_restore_set(m, old_pos, k) == ok) {
                exfat_rollback_written_set(m, new_pos, new_count);
            }
            return we;
        }
    }
    return ok;
}

/// Write a rebuilt rename set, in place when staying in the same directory with
/// the same entry count, else by relocating into `new_parent` and retiring the
/// source set in `old_parent`. On relocation, a write failure while laying down
/// the new set rolls back any partially written destination slots while leaving
/// the source set intact; a failure while retiring the source set restores the
/// source and rolls back the destination so clusters are never duplicated or
/// orphaned.
pub fn exfat_place_rename(
    m: *const c.FsMount,
    old_parent: *const c.ExfatDir,
    new_parent: *const c.ExfatDir,
    pos: [*]const c.ExfatSetPos,
    old_count: u32,
    set: [*]const u8,
    bytes: u32,
) u16 {
    const new_count: u32 = bytes / entry_bytes;
    if (new_count == 0 or new_count > set_max_entries) return no_mem;
    if (old_parent.cluster == new_parent.cluster and new_count == old_count) {
        var k: u32 = 0;
        while (k < new_count) : (k += 1) {
            const e = exfat_put_entry(m, &pos[k], set[k * entry_bytes ..][0..entry_bytes]);
            if (e != ok) {
                return e;
            }
        }
        return ok;
    }
    var nclus: u32 = 0;
    var nidx: u32 = 0;
    const se = fs_exfat_write.exfat_find_dir_space(m, new_parent, new_count, &nclus, &nidx);
    if (se != ok) {
        return se;
    }
    var new_pos: [set_max_entries]c.ExfatSetPos = @splat(.{});
    var i: u32 = 0;
    while (i < new_count) : (i += 1) {
        new_pos[i] = .{ .cluster = nclus, .index = nidx + i };
    }
    const we = fs_exfat_write.exfat_write_dir_set(m, nclus, nidx, set, bytes);
    if (we != ok) {
        exfat_rollback_written_set(m, &new_pos, new_count);
        return we;
    }
    return exfat_drop_old_with_rollback(m, pos, old_count, &new_pos, new_count);
}

/// Rename or move a file or directory within one parent directory or across
/// directories. The new leaf is converted to UTF-16 up front: the built Name
/// entries and the NameHash both count CODE UNITS, and a UTF-8 argument of the
/// same unit count can be three times as many bytes. A name over the cap is an
/// argument fault, not a full disk. The read-only attribute is honored from the
/// File entry `exfat_find_set` read back, an existing entry under the new name
/// refuses the rename outright, and moving a directory into itself or any of
/// its descendants is rejected with `invalid_arg`.
pub fn exfat_rename(m: *const c.FsMount, old_path: [*:0]const u8, new_path: [*:0]const u8) u16 {
    var old_parent: c.ExfatDir = .{};
    var new_parent: c.ExfatDir = .{};
    var old_name: ?[*:0]const u8 = null;
    var new_name: ?[*:0]const u8 = null;
    const pe = exfat_rename_prepare(m, old_path, new_path, &old_parent, &new_parent, &old_name, &new_name);
    if (pe != ok) {
        return pe;
    }
    const old_n = old_name orelse return invalid_arg;
    const new_n = new_name orelse return invalid_arg;
    var new_units: [name_cap]u16 = @splat(0);
    var new_len: u32 = 0;
    const nue = fs_exfat_read.exfat_needle_units(m, new_n, &new_units, &new_len, invalid_arg);
    if (nue != ok) {
        return nue;
    }
    if (new_len == 0 or new_len > name_cap) return invalid_arg;
    var e_strm: [entry_bytes]u8 = @splat(0);
    var e_attr: u8 = 0;
    const probe_e = fs_exfat_read.exfat_find(m, &new_parent, new_n, &e_strm, &e_attr);
    if (probe_e == ok) return exists;
    if (probe_e != c.ra8_err_not_found) return probe_e;
    var pos: [set_max_entries]c.ExfatSetPos = @splat(.{});
    var count: u32 = 0;
    var file_e: [entry_bytes]u8 = @splat(0);
    var strm_e: [entry_bytes]u8 = @splat(0);
    const fe = exfat_find_set(m, &old_parent, old_n, &pos, set_max_entries, &count, &file_e, &strm_e);
    if (fe != ok) {
        return fe;
    }
    // Honor the read-only attribute before rebuilding or placing the set.
    if ((file_e[off_file_attr] & attr_read_only) != 0) {
        return access_denied;
    }
    // Reject moving a directory into itself or any of its descendants.
    if (old_parent.cluster != new_parent.cluster and (file_e[off_file_attr] & attr_directory) != 0) {
        const dir_clus: u32 = rd32(&strm_e, strm_off_clus);
        if (dir_clus == new_parent.cluster) return invalid_arg;
        var is_desc: bool = false;
        const ce = exfat_path_has_ancestor(m, dir_clus, new_path, &is_desc);
        if (ce != ok) return ce;
        if (is_desc) return invalid_arg;
    }
    var set: [max_set_bytes]u8 = @splat(0);
    const bytes = exfat_build_rename_set(&set, &file_e, &strm_e, &new_units, new_len);
    return exfat_place_rename(m, &old_parent, &new_parent, &pos, count, &set, bytes);
}

/// Consume a set's Name entries and assemble the name as UTF-8.
/// Reads the sc - 1 secondaries that follow the Stream entry, collecting
/// whole UTF-16 code units, then converts the lot to UTF-8 in one step.
/// Non-Name secondaries are consumed and skipped so the caller's cursor
/// stays aligned. Collecting units and converting once is what makes the
/// conversion possible at all: a variable-width encoding cannot be
/// produced one fixed-width unit at a time into a byte-indexed buffer.
/// A set whose units cannot be expressed in UTF-8 at all -- an unpaired
/// surrogate, which no conforming writer produces -- yields an empty name,
/// and listdir reports nothing for that entry rather than a name that
/// would not re-open the file.
pub fn exfat_gather_name(m: *const c.FsMount, cur: *c.ExfatCursor, sc: u32, nlen: u32, name: [*]u8, cap: u32) u16 {
    var units: [name_cap]u16 = @splat(0);
    var got: u32 = 0;
    name[0] = 0;
    var k: u32 = 1;
    while (k < sc) : (k += 1) {
        var ne: [entry_bytes]u8 = @splat(0);
        const r = fs_exfat_read.exfat_next_entry(m, cur, &ne);
        if (r != ok) {
            return r;
        }
        if (ne[0] != entry_name) {
            continue;
        }
        var ch: u32 = 0;
        while (ch < name_per_entry) : (ch += 1) {
            const p: u32 = ((k - 1) * name_per_entry) + ch;
            if (p >= nlen) {
                break;
            }
            if (got < name_cap) {
                units[got] = rd16(&ne, name_off + (ch * 2));
                got += 1;
            }
        }
    }
    if (fs_utf.utf16_to_utf8(&units, got, name, cap) != ok) {
        name[0] = 0;
    }
    return ok;
}

/// Copy one File entry set into a stable directory value. Reads the Stream
/// entry, decides the size a directory reports (0, not its allocation),
/// gathers the name as UTF-8 and fills out -- unless the name is one no
/// UTF-8 string encodes, which is reported as absent rather than as
/// mojibake.
pub fn exfat_list_emit(m: *const c.FsMount, cur: *c.ExfatCursor, e: [*]const u8, out: *c.FsDirent, out_entry: *bool) u16 {
    const sc: u32 = e[off_file_secnt];
    if (sc < c.exfat_set_min_entries - 1) return protocol_error;
    const attr: u8 = e[off_file_attr];
    var strm: [entry_bytes]u8 = @splat(0);
    const r = fs_exfat_read.exfat_next_entry(m, cur, &strm);
    if (r != ok) {
        return r;
    }
    if (strm[0] != entry_stream) {
        return ok;
    }
    // A directory's exFAT DataLength is its ALLOCATION, not a byte count,
    // so reporting it as a size would tell every caller that an empty
    // folder held a cluster's worth of bytes. FAT reports 0 for a directory
    // and so does ra8_fs_stat(); this is the third place that has to agree.
    var size: u64 = rd64(&strm, strm_off_dlen);
    if ((attr & attr_directory) != 0) {
        size = 0;
    }
    const nlen: u32 = strm[strm_off_nlen];
    var name: [name_u8_cap]u8 = @splat(0);
    const r2 = exfat_gather_name(m, cur, sc, nlen, &name, name_u8_cap);
    if (r2 != ok) {
        return r2;
    }
    if (name[0] == 0) {
        return ok; // units no UTF-8 string encodes: report nothing, not a lie
    }
    const max_copy: usize = @min(name.len, out.name.len) - 1;
    var len: usize = 0;
    while (len < max_copy and name[len] != 0) : (len += 1) {}
    @memcpy(out.name[0..len], name[0..len]);
    out.name[len] = 0;
    out.attr = attr;
    out.size_bytes = size;
    out_entry.* = true;
    return ok;
}

/// Advance a directory cursor to the next visible entry. Walks until a File
/// entry set yields a real name or the directory ends; anything that is not
/// a File entry (deleted, volume-label, up-case, bitmap, GUID) is skipped,
/// and a set whose name cannot be UTF-8 is skipped too. Exhausting the
/// scan limit without reaching an end-of-directory marker is a protocol
/// error: a directory that big is not a directory we wrote.
pub fn exfat_dir_next(m: *const c.FsMount, cur: *c.ExfatCursor, out: *c.FsDirent, out_entry: *bool) u16 {
    out_entry.* = false;
    while (cur.scanned < scan_limit) {
        var entry: [entry_bytes]u8 = @splat(0);
        const err = fs_exfat_read.exfat_next_entry(m, cur, &entry);
        if (err == not_found) {
            return ok;
        }
        if (err != ok) {
            return err;
        }
        if (entry[0] == entry_eod) {
            return ok;
        }
        if (entry[0] != entry_file) {
            continue;
        }
        const e2 = exfat_list_emit(m, cur, &entry, out, out_entry);
        if (e2 != ok) {
            return e2;
        }
        if (out_entry.*) {
            return ok;
        }
    }
    return invalid_size;
}

/// List a directory through the caller's callback: one stable dirent value
/// per visible entry, walking until the directory ends or the backend
/// fails. The callback runs on every emitted entry; an error or an
/// exhausted cursor ends the walk and is returned as-is.
pub fn exfat_listdir(m: *const c.FsMount, dir: *const c.ExfatDir, cb: c.FsListDirCb, ctx: ?*anyopaque) u16 {
    const callback = cb orelse return c.ra8_err_null_ptr;
    var cur: c.ExfatCursor = .{};
    fs_exfat_read.exfat_cursor_init(dir, &cur);
    while (true) {
        var entry: c.FsDirent = .{};
        var present: bool = false;
        const err = exfat_dir_next(m, &cur, &entry, &present);
        if (err != ok or !present) {
            return err;
        }
        callback(@ptrCast(&entry.name), entry.attr, entry.size_bytes, ctx);
    }
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // exFAT mutation helpers: bitmap clearing with
    // the scan hint, set consumption and lookup through a scripted directory
    // cursor, entry rewrite, cluster freeing (contiguous run and FAT chain),
    // the entry-set drop and the unlink guards -- against a scripted backend.

    const fs = @import("root.zig");
    const mu = fs.exfat_mutate;
    const al = fs.alloc;

    const bps: u32 = 512;
    const ut_ok: u16 = c.ra8_ok;
    const ut_not_found: u16 = c.ra8_err_not_found;
    const ut_no_mem: u16 = c.ra8_err_no_mem;
    const ut_invalid_arg: u16 = c.ra8_err_invalid_arg;
    const ut_access_denied: u16 = c.ra8_err_access_denied;
    const ut_protocol_error: u16 = c.ra8_err_protocol_error;
    const ut_first_data: u32 = @intCast(c.cluster_first_data);
    const ut_entry_bytes: usize = @intCast(c.exfat_entry_bytes);
    const ut_set_max_entries: usize = @intCast(c.exfat_set_max_entries);

    const bmp_lba: u64 = 1002;
    const dir_cluster: u32 = 7;
    const eoc_test: u32 = 0xFFFF_FFFF;

    // fakes

    var sec_buf: *[c.ra8_fs_sector_max]u8 = fs.fat_bytes.io_sector;
    var bmp_store: [4][bps]u8 = @splat(@splat(0));
    var bmp_err: u16 = 0;
    var bmp_calls: u32 = 0;
    var last_write_lba: u64 = 0;
    var write_count: u32 = 0;
    var write_err: u16 = 0;
    var write_fail_at: ?u32 = null;
    var write_lbas: [16]u64 = @splat(0);
    var use_cluster_mem: bool = false;
    var cluster_mem: [16][bps]u8 = @splat(@splat(0));
    var bmp_lba_calls: u32 = 0;

    var script: [12][ut_entry_bytes]u8 = undefined;
    var script_len: usize = 0;
    var script_idx: usize = 0;
    var script_err: u16 = 0;

    var fat_tbl: [32]u32 = @splat(0);

    fn reset() void {
        @memset(sec_buf, 0);
        for (&bmp_store) |*s| s.* = @splat(0);
        bmp_err = 0;
        bmp_calls = 0;
        last_write_lba = 0;
        write_count = 0;
        write_err = 0;
        write_fail_at = null;
        write_lbas = @splat(0);
        use_cluster_mem = false;
        for (&cluster_mem) |*s| s.* = @splat(0);
        bmp_lba_calls = 0;
        script_len = 0;
        script_idx = 0;
        script_err = 0;
        script_start = 0;
        root_tree = false;
        last_writes = @splat(@splat(0));
        fat_tbl = @splat(0);
        al.fat_cache_reset();
    }

    const first_fat_lba: u64 = 900;
    const fat_secs: u64 = 2;
    var script_start: usize = 0; // slot the first script entry sits in
    var root_tree: bool = false; // LBA 0 serves a real root: the dir set + $Bitmap
    var last_writes: [8][bps]u8 = undefined; // every sector the backend took

    fn layDirSet(buf: *[bps]u8, slot: usize, name: []const u16, clus: u32) void {
        const base = slot * ut_entry_bytes;
        buf[base] = 0x85; // File entry, directory, in use
        buf[base + 1] = 2; // SecondaryCount
        wr32(buf[base..], @intCast(c.exfat_off_file_attr), @intCast(c.exfat_attr_directory));
        buf[base + ut_entry_bytes] = @intCast(c.exfat_entry_stream);
        buf[base + ut_entry_bytes + @as(usize, @intCast(c.exfat_strm_off_flags))] = @intCast(c.exfat_secflag_no_fat);
        buf[base + ut_entry_bytes + @as(usize, @intCast(c.exfat_strm_off_nlen))] = @intCast(name.len);
        wr32(buf[base + ut_entry_bytes ..], @intCast(c.exfat_strm_off_clus), clus);
        buf[base + 2 * ut_entry_bytes] = @intCast(c.exfat_entry_name);
        for (name, 0..) |u, i| wr16(buf[base + 2 * ut_entry_bytes ..], 2 + i * 2, u);
        for (name.len..15) |i| wr16(buf[base + 2 * ut_entry_bytes ..], 2 + i * 2, 0xFFFF);
    }

    fn fillScript(lba: u64, buf: *[bps]u8) void {
        @memset(buf, 0);
        if (script_len == 0 and !root_tree) {
            // Root fixture for the free-cluster path: the $Bitmap entry
            // find_bitmap looks for. Cluster N maps to LBA N here, so first
            // cluster bmp_lba lands the bitmap at bmp_lba.
            buf[0] = 0x81; // allocation bitmap
            wr32(buf, @intCast(c.exfat_strm_off_clus), @intCast(bmp_lba));
            wr32(buf, @intCast(c.exfat_strm_off_dlen), 1024);
            return;
        }
        if (root_tree and lba == 0) {
            // A walkable root served ONLY at LBA 0 (the root cluster maps to
            // LBA 0): the "dir" set points at dir_cluster, the "d" set at
            // cluster 8, and the $Bitmap entry lets unlink's cluster freeing
            // find the bitmap. Cluster N maps to LBA N here.
            const dn_dir = [_]u16{ 'd', 'i', 'r' };
            const dn_d = [_]u16{'d'};
            layDirSet(buf, 0, &dn_dir, dir_cluster);
            layDirSet(buf, 3, &dn_d, 8);
            buf[6 * ut_entry_bytes] = 0x81; // $Bitmap
            wr32(buf[6 * ut_entry_bytes ..], @intCast(c.exfat_strm_off_clus), @intCast(bmp_lba));
            wr32(buf[6 * ut_entry_bytes ..], @intCast(c.exfat_strm_off_dlen), 1024);
            return;
        }
        var i: usize = 0;
        while (i < script_start) : (i += 1) buf[i * ut_entry_bytes] = entry_eod_b;
        for (script[0..script_len], 0..) |e, k| {
            @memcpy(buf[(script_start + k) * ut_entry_bytes ..][0..entry_bytes], &e);
        }
        var j: usize = script_start + script_len;
        while (j * ut_entry_bytes < bps) : (j += 1) buf[j * ut_entry_bytes] = entry_eod_b;
    }

    fn fatToSector(buf: *[bps]u8) void {
        @memset(buf, 0);
        for (fat_tbl, 0..) |v, i| wr32(buf, (i + ut_first_data) * 4, v);
    }

    fn testReadBackend(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]u8) u16 {
        _ = .{ ctx, count };
        if (lba >= bmp_lba and lba < bmp_lba + 4) {
            if (bmp_err != 0) return bmp_err;
            @memcpy(buf[0..bps], &bmp_store[@intCast(lba - bmp_lba)]);
            bmp_lba_calls += 1;
            return 0;
        }
        if (lba >= first_fat_lba and lba < first_fat_lba + fat_secs) {
            fatToSector(buf[0..bps]);
            return 0;
        }
        if (script_err != 0) return script_err;
        if (use_cluster_mem and lba < cluster_mem.len) {
            @memcpy(buf[0..bps], &cluster_mem[@intCast(lba)]);
            return 0;
        }
        fillScript(lba, buf[0..bps]);
        return 0;
    }

    fn testWriteBackend(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]const u8) u16 {
        _ = .{ ctx, count };
        if (write_fail_at) |target| {
            if (write_count == target) {
                write_fail_at = null;
                return if (write_err != 0) write_err else c.ra8_err_hw_error;
            }
        } else if (write_err != 0) {
            return write_err;
        }
        if (write_count < last_writes.len) {
            @memcpy(&last_writes[write_count], buf[0..bps]);
        }
        if (write_count < write_lbas.len) {
            write_lbas[write_count] = lba;
        }
        write_count += 1;
        last_write_lba = lba;
        if (use_cluster_mem and lba < cluster_mem.len) {
            @memcpy(&cluster_mem[@intCast(lba)], buf[0..bps]);
        }
        if (lba >= bmp_lba and lba < bmp_lba + 4) {
            @memcpy(&bmp_store[@intCast(lba - bmp_lba)], buf[0..bps]);
        }
        return 0;
    }

    fn mkMount() c.FsMount {
        var m: c.FsMount = .{};
        m.count_of_clusters = 1024;
        // bps reads this: it was the only unset field the volume math
        // divides by, and zero here caused 32 division-by-zero crashes.
        m.bytes_per_sector = bps;
        m.sectors_per_cluster = 1;
        // Cluster N maps to LBA N, so dir clusters and the recorded write
        // positions stay readable in the assertions.
        m.first_data_lba = 2;
        m.first_fat_lba = first_fat_lba;
        m.fat_size_sectors = fat_secs;
        m.num_fats = 1;
        // The real IO path fail-closes on a null backend (not_supported), so
        // every mount carries the scripted one the stub-era seams replaced.
        m.backend.read_block = testReadBackend;
        m.backend.write_block = testWriteBackend;
        return m;
    }

    fn wr16(p: []u8, at: usize, v: u16) void {
        p[at] = @truncate(v);
        p[at + 1] = @truncate(v >> 8);
    }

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

    fn mkFile(secnt: u8, attr: u8) [ut_entry_bytes]u8 {
        var e: [ut_entry_bytes]u8 = @splat(0);
        e[0] = @intCast(c.exfat_entry_file);
        e[1] = secnt;
        e[4] = attr;
        return e;
    }

    fn mkStream(nlen: u8, first: u32, size: u64, nofat: bool) [ut_entry_bytes]u8 {
        var e: [ut_entry_bytes]u8 = @splat(0);
        e[0] = @intCast(c.exfat_entry_stream);
        e[@intCast(c.exfat_strm_off_flags)] = if (nofat) @intCast(c.exfat_secflag_no_fat) else 0;
        e[@intCast(c.exfat_strm_off_nlen)] = nlen;
        wr32(&e, @intCast(c.exfat_strm_off_clus), first);
        wr64(&e, @intCast(c.exfat_strm_off_dlen), size);
        return e;
    }

    fn mkName(units: []const u16) [ut_entry_bytes]u8 {
        var e: [ut_entry_bytes]u8 = @splat(0);
        e[0] = @intCast(c.exfat_entry_name);
        for (units, 0..) |u, i| {
            wr16(&e, 2 + i * 2, u);
        }
        for (units.len..15) |i| {
            wr16(&e, 2 + i * 2, 0xFFFF);
        }
        return e;
    }

    fn mkUnits(name: []const u8) [16]u16 {
        var u: [16]u16 = @splat(0);
        for (name, 0..) |ch, i| u[i] = ch;
        return u;
    }

    // tests

    fn dirDummy() c.ExfatDir {
        var d: c.ExfatDir = .{};
        d.cluster = dir_cluster;
        return d;
    }

    test "bitmap clear clears bits across bytes and lowers the hint per cluster" {
        reset();
        @memset(&bmp_store[0], 0xFF);
        var m = mkMount();
        al.alloc_state_bind(&m);
        const e = mu.exfat_bitmap_clear(&m, bmp_lba, ut_first_data, 9);
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expectEqual(@as(u32, 1), write_count);
        try std.testing.expectEqual(bmp_lba, last_write_lba);
        try std.testing.expectEqual(@as(u8, 0x00), bmp_store[0][0]);
        try std.testing.expectEqual(@as(u8, 0xFE), bmp_store[0][1]);
        // The real hint only lowers below its seed, so nine lowerings of the
        // nine cleared clusters leave it pinned at first_data.
        try std.testing.expectEqual(ut_first_data, al.alloc_hint_get(&m));
    }

    test "bitmap clear propagates the backend error" {
        reset();
        @memset(&bmp_store[0], 0xFF);
        var m = mkMount();
        bmp_err = c.ra8_err_not_supported; // ra8_err_io gone post-port
        const e = mu.exfat_bitmap_clear(&m, bmp_lba, ut_first_data, 1);
        try std.testing.expectEqual(c.ra8_err_not_supported, e);
        try std.testing.expectEqual(@as(u32, 0), write_count);
    }

    test "take set consumes secondaries, records positions and matches" {
        reset();
        const units = mkUnits("AB");
        script[0] = mkStream(2, 11, 512, false);
        script[1] = mkName(units[0..2]);
        script_len = 2;
        script_start = 2;
        var cur: c.ExfatCursor = .{ .cluster = dir_cluster, .entry_in_cluster = 2, .scanned = 0, .contig_end = 0 };
        var pos: [ut_set_max_entries]c.ExfatSetPos = @splat(.{});
        var strm_copy: [ut_entry_bytes]u8 = @splat(0);
        var matched: u8 = 0;
        const e = mu.exfat_take_set(&m0, &cur, &units, 2, 2, &pos, &strm_copy, &matched);
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expectEqual(@as(u8, 1), matched);
        try std.testing.expectEqual(@as(u8, @intCast(c.exfat_entry_stream)), strm_copy[0]);
        try std.testing.expectEqual(dir_cluster, pos[1].cluster);
        try std.testing.expectEqual(@as(u32, 2), pos[1].index);
        try std.testing.expectEqual(dir_cluster, pos[2].cluster);
        try std.testing.expectEqual(@as(u32, 3), pos[2].index);
    }

    test "take set reports a name-length mismatch without stopping" {
        reset();
        const units = mkUnits("AB");
        script[0] = mkStream(3, 11, 512, false);
        script[1] = mkName(units[0..2]);
        script_len = 2;
        script_start = 2;
        var cur: c.ExfatCursor = .{ .cluster = dir_cluster, .entry_in_cluster = 2, .scanned = 0, .contig_end = 0 };
        var pos: [ut_set_max_entries]c.ExfatSetPos = @splat(.{});
        var strm_copy: [ut_entry_bytes]u8 = @splat(0);
        var matched: u8 = 1;
        const e = mu.exfat_take_set(&m0, &cur, &units, 2, 2, &pos, &strm_copy, &matched);
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expectEqual(@as(u8, 0), matched);
        // the cursor still consumed both secondaries
        try std.testing.expectEqual(@as(u32, 4), cur.entry_in_cluster);
    }

    test "try set rejects oversized sets and reports not-found on mismatch" {
        reset();
        const units = mkUnits("AB");
        var pos: [ut_set_max_entries]c.ExfatSetPos = @splat(.{});
        var count: u32 = 0;
        var file_copy: [ut_entry_bytes]u8 = @splat(0);
        var strm_copy: [ut_entry_bytes]u8 = @splat(0);

        const file_big = mkFile(3, 0);
        script[0] = mkStream(2, 11, 512, false);
        script[1] = mkName(units[0..2]);
        script[2] = mkName(units[0..2]);
        script_len = 3;
        var cur: c.ExfatCursor = .{ .cluster = dir_cluster, .entry_in_cluster = 0, .scanned = 0, .contig_end = 0 };
        var e = mu.exfat_try_set(&m0, &cur, pos[0], &file_big, &units, 2, &pos, 2, &count, &file_copy, &strm_copy);
        try std.testing.expectEqual(ut_no_mem, e);

        reset();
        // A 3-secondary File entry consumes ALL three secondaries: stream plus
        // two Name entries. The stub-era fixture stopped at one Name, so the
        // real walk hit the EOD and reported not-found.
        script[0] = mkStream(2, 11, 512, false);
        script[1] = mkName(units[0..2]);
        script[2] = mkName(units[0..2]);
        script_len = 3;
        cur = .{ .cluster = dir_cluster, .entry_in_cluster = 0, .scanned = 0, .contig_end = 0 };
        e = mu.exfat_try_set(&m0, &cur, pos[0], &file_big, &units, 2, &pos, 4, &count, &file_copy, &strm_copy);
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expectEqual(@as(u32, 4), count); // 1 + SecondaryCount(3)
        try std.testing.expectEqual(@as(u8, @intCast(c.exfat_entry_file)), file_copy[0]);

        reset();
        script[0] = mkStream(5, 11, 512, false);
        script[1] = mkName(units[0..2]);
        script_len = 2;
        cur = .{ .cluster = dir_cluster, .entry_in_cluster = 0, .scanned = 0, .contig_end = 0 };
        e = mu.exfat_try_set(&m0, &cur, pos[0], &file_big, &units, 2, &pos, 4, &count, &file_copy, &strm_copy);
        try std.testing.expectEqual(ut_not_found, e);
    }

    test "find set skips non-file entries and locates a matching set" {
        reset();
        const units = mkUnits("AB");
        script[0] = mkName(units[0..2]); // a stray Name entry is skipped
        script[1] = mkFile(2, 0);
        script[2] = mkStream(2, 11, 512, false);
        script[3] = mkName(units[0..2]);
        script_len = 4;
        var m = mkMount();
        const dir = dirDummy();
        var pos: [ut_set_max_entries]c.ExfatSetPos = @splat(.{});
        var count: u32 = 0;
        var file_copy: [ut_entry_bytes]u8 = @splat(0);
        var strm_copy: [ut_entry_bytes]u8 = @splat(0);
        const e = mu.exfat_find_set(&m, &dir, "AB", &pos, ut_set_max_entries, &count, &file_copy, &strm_copy);
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expectEqual(@as(u32, 3), count);
        try std.testing.expectEqual(dir_cluster, pos[0].cluster);
        try std.testing.expectEqual(@as(u32, 1), pos[0].index);
        try std.testing.expectEqual(@as(u32, 2), pos[1].index);
        try std.testing.expectEqual(@as(u32, 3), pos[2].index);
        try std.testing.expectEqual(@as(u8, @intCast(c.exfat_entry_file)), file_copy[0]);
        try std.testing.expectEqual(@as(u8, @intCast(c.exfat_entry_stream)), strm_copy[0]);
    }

    test "find set handles a leading slash and stops at end-of-directory" {
        reset();
        const units = mkUnits("AB");
        script[0] = mkFile(2, 0);
        script[1] = mkStream(2, 11, 512, false);
        script[2] = mkName(units[0..2]);
        script_len = 3;
        var m = mkMount();
        const dir = dirDummy();
        var pos: [ut_set_max_entries]c.ExfatSetPos = @splat(.{});
        var count: u32 = 0;
        var file_copy: [ut_entry_bytes]u8 = @splat(0);
        var strm_copy: [ut_entry_bytes]u8 = @splat(0);
        const e = mu.exfat_find_set(&m, &dir, "/AB", &pos, ut_set_max_entries, &count, &file_copy, &strm_copy);
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expectEqual(@as(u32, 3), count);

        reset();
        script[0] = mkName(units[0..2]);
        script_len = 1;
        const e2 = mu.exfat_find_set(&m, &dir, "AB", &pos, ut_set_max_entries, &count, &file_copy, &strm_copy);
        try std.testing.expectEqual(ut_not_found, e2);
    }

    test "put entry rewrites the recorded position" {
        reset();
        var m = mkMount();
        var where: c.ExfatSetPos = .{ .cluster = 9, .index = 4 };
        var entry: [ut_entry_bytes]u8 = @splat(0);
        entry[0] = 0x05;
        const e = mu.exfat_put_entry(&m, &where, &entry);
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expectEqual(@as(u32, 1), write_count);
        try std.testing.expectEqual(@as(u64, 9), last_write_lba); // cluster 9 -> LBA 9
        try std.testing.expectEqual(@as(u8, 0x05), last_writes[0][4 * ut_entry_bytes]);
    }

    test "free clusters clears a contiguous run sized from the 64-bit length" {
        reset();
        var m = mkMount();
        al.alloc_state_bind(&m);
        @memset(&bmp_store[0], 0xFF); // the on-disk bitmap: clusters 0..15 used
        const strm = mkStream(2, 5, 1024, true);
        const e = mu.exfat_free_clusters(&m, &strm);
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expectEqual(@as(u32, 1), write_count);
        // clusters 5 and 6 -> indices 3 and 4 -> byte 0 bits 3 and 4
        try std.testing.expectEqual(@as(u8, 0xE7), bmp_store[0][0]);
        try std.testing.expectEqual(ut_first_data, al.alloc_hint_get(&m));
    }

    test "free clusters walks a FAT chain to end-of-chain" {
        reset();
        var m = mkMount();
        @memset(&bmp_store[0], 0xFF); // the on-disk bitmap: clusters 0..15 used
        const strm = mkStream(2, 5, 1024, false);
        fat_tbl[5 - ut_first_data] = 6;
        fat_tbl[6 - ut_first_data] = eoc_test;
        const e = mu.exfat_free_clusters(&m, &strm);
        try std.testing.expectEqual(ut_ok, e);
        // one write per bitmap_clear call: the chain frees clusters 5 and 6 in
        // two clears, so two sectors hit the backend.
        try std.testing.expectEqual(@as(u32, 2), write_count);
        try std.testing.expectEqual(@as(u8, 0xE7), bmp_store[0][0]);
    }

    test "free clusters reports a chain that never ends" {
        reset();
        var m = mkMount();
        const strm = mkStream(2, 5, 1024, false);
        fat_tbl[5 - ut_first_data] = 6;
        fat_tbl[6 - ut_first_data] = 7;
        const e = mu.exfat_free_clusters(&m, &strm);
        try std.testing.expectEqual(ut_protocol_error, e);
    }

    test "free clusters ignores a tiny first cluster and a zero length" {
        reset();
        var m = mkMount();
        const tiny = mkStream(2, 1, 512, true);
        try std.testing.expectEqual(ut_ok, mu.exfat_free_clusters(&m, &tiny));
        const empty = mkStream(2, 5, 0, true);
        try std.testing.expectEqual(ut_ok, mu.exfat_free_clusters(&m, &empty));
        try std.testing.expectEqual(@as(u32, 0), bmp_lba_calls);
        try std.testing.expectEqual(@as(u32, 0), write_count);
    }

    test "drop set clears the in-use bit at each recorded position" {
        reset();
        script_start = 4; // the entries must sit where the recorded positions point
        var m = mkMount();
        var pos: [2]c.ExfatSetPos = .{ .{ .cluster = 9, .index = 4 }, .{ .cluster = 9, .index = 5 } };
        script[0] = mkFile(2, 0);
        script[1] = mkStream(2, 11, 512, false);
        script_len = 2;
        const e = mu.exfat_drop_set(&m, &pos, 2);
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expectEqual(@as(u32, 2), write_count);
        try std.testing.expectEqual(@as(u64, 9), last_write_lba);
        try std.testing.expectEqual(@as(u8, 0x05), last_writes[0][4 * ut_entry_bytes]);
        try std.testing.expectEqual(entry_stream_b & ~inuse, last_writes[1][5 * ut_entry_bytes]);
    }

    test "unlink at refuses directories and read-only files" {
        reset();
        var m = mkMount();
        const dir = dirDummy();
        script[0] = mkFile(2, @intCast(c.exfat_attr_directory));
        script[1] = mkStream(2, 11, 512, false);
        script[2] = mkName(mkUnits("AB")[0..2]);
        script_len = 3;
        const e = mu.exfat_unlink_at(&m, &dir, "AB");
        try std.testing.expectEqual(ut_invalid_arg, e);
        try std.testing.expectEqual(@as(u32, 0), write_count);

        reset();
        script[0] = mkFile(2, @intCast(c.exfat_attr_read_only));
        script[1] = mkStream(2, 11, 512, false);
        script[2] = mkName(mkUnits("AB")[0..2]);
        script_len = 3;
        const e2 = mu.exfat_unlink_at(&m, &dir, "AB");
        try std.testing.expectEqual(ut_access_denied, e2);
    }

    test "unlink at drops the set and frees the clusters" {
        reset();
        root_tree = true; // the root carries the $Bitmap the freeing path finds
        var m = mkMount();
        @memset(&bmp_store[0], 0xFF); // the on-disk bitmap: clusters 0..15 used
        const dir = dirDummy();
        const units = mkUnits("AB");
        script[0] = mkFile(2, 0x20);
        script[1] = mkStream(2, 5, 1024, true);
        script[2] = mkName(units[0..2]);
        script_len = 3;
        const e = mu.exfat_unlink_at(&m, &dir, "AB");
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expectEqual(@as(u32, 4), write_count); // 3 set drops + the bitmap
        try std.testing.expectEqual(@as(u8, 0xE7), bmp_store[0][0]);
    }

    test "unlink refuses an empty leaf and unlinks a file by path" {
        reset();
        var m = mkMount();
        const e = mu.exfat_unlink(&m, "/");
        try std.testing.expectEqual(ut_invalid_arg, e);

        reset();
        root_tree = true;
        const units = mkUnits("AB");
        script[0] = mkFile(2, 0x20);
        script[1] = mkStream(2, 5, 1024, true);
        script[2] = mkName(units[0..2]);
        script_len = 3;
        const e2 = mu.exfat_unlink(&m, "/dir/AB");
        try std.testing.expectEqual(ut_ok, e2);
        try std.testing.expectEqual(@as(u32, 4), write_count); // 3 set drops + the bitmap
    }

    // m0 seeds through mkMount: a zeroed mount had bytes_per_sector 0, and the
    // rename/list paths that walk directories with it divided by it in fat_get.
    var m0: c.FsMount = mkMount();

    // rename / listdir state

    const ut_exists: u16 = c.ra8_err_exists;
    const ut_invalid_size: u16 = c.ra8_err_invalid_size;

    const entry_file_b: u8 = @intCast(c.exfat_entry_file);
    const entry_stream_b: u8 = @intCast(c.exfat_entry_stream);
    const entry_name_b: u8 = @intCast(c.exfat_entry_name);
    const entry_eod_b: u8 = @intCast(c.exfat_entry_eod);
    const inuse: u8 = @intCast(c.exfat_inuse_bit);
    const ut_name_u8_cap: usize = @intCast(c.exfat_name_u8_cap);
    const ut_scan_limit: u32 = @intCast(c.exfat_scan_limit);
    const off_file_attr_i: usize = @intCast(c.exfat_off_file_attr);
    const strm_nlen_i: usize = @intCast(c.exfat_strm_off_nlen);
    const strm_dlen_i: usize = @intCast(c.exfat_strm_off_dlen);
    const name_off_i: usize = @intCast(c.exfat_name_off);
    const file_csum_i: usize = @intCast(c.exfat_off_file_csum);
    const strm_hash_i: usize = @intCast(c.exfat_off_strm_hash);

    var find_err: u16 = ut_not_found;
    var space_err: u16 = 0;
    var space_clus: u32 = 0;
    var space_idx: u32 = 0;
    var hash_calls: u32 = 0;
    var stamp_calls: u32 = 0;
    var csum_calls: u32 = 0;
    var utf_err: u16 = 0;
    var cb_n: usize = 0;
    var cb_names: [8][32]u8 = undefined;

    fn rd16v(p: []const u8, at: usize) u16 {
        return @as(u16, p[at]) | (@as(u16, p[at + 1]) << 8);
    }

    fn rd32v(p: []const u8, at: usize) u32 {
        return @as(u32, p[at]) | (@as(u32, p[at + 1]) << 8) | (@as(u32, p[at + 2]) << 16) | (@as(u32, p[at + 3]) << 24);
    }

    fn mkGarbage(t: u8) [ut_entry_bytes]u8 {
        var e: [ut_entry_bytes]u8 = @splat(0);
        e[0] = t;
        return e;
    }

    fn mkUnits19(name: []const u8) [19]u16 {
        var u: [19]u16 = @splat(0);
        for (name, 0..) |ch, i| u[i] = ch;
        return u;
    }

    fn freshCursor(at: u32) c.ExfatCursor {
        return .{ .cluster = dir_cluster, .entry_in_cluster = at, .scanned = 0, .contig_end = 0 };
    }

    fn listCb(name: [*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) void {
        _ = attr;
        _ = size;
        _ = ctx;
        var i: usize = 0;
        while (name[i] != 0) : (i += 1) {}
        @memcpy(cb_names[cb_n][0..i], name[0..i]);
        cb_names[cb_n][i] = 0; // the callback buffer is the test's own: terminate it
        cb_n += 1;
    }

    // rename tests

    test "build rename set keeps every non-name field and pads to entry boundaries" {
        reset();
        var file_e = mkFile(2, 0x20);
        file_e[12] = 0xAB; // LastModified rides across untouched
        file_e[21] = 0x99; // LastModifiedUtc rides across untouched
        var strm_e = mkStream(2, 11, 512, false);
        strm_e[2] = 7; // stale SecondaryCount is overwritten
        const units = mkUnits("XY");
        var set: [c.exfat_max_set_bytes]u8 = @splat(0);
        const n = mu.exfat_build_rename_set(&set, &file_e, &strm_e, &units, 2);
        try std.testing.expectEqual(@as(u32, 96), n);
        try std.testing.expectEqual(@as(u8, 2), set[1]); // SecondaryCount = 1 + 1 name entry
        try std.testing.expectEqual(file_e[12], set[12]);
        try std.testing.expectEqual(file_e[21], set[21]);
        // LastAccessed is stamped for real: no clock bound in tests, so the
        // epoch reading (1980-01-01 00:00:00, 0x210000) is what lands, with
        // OffsetValid clear.
        try std.testing.expectEqual(@as(u32, 0x210000), rd32v(&set, @intCast(c.exfat_off_file_atime)));
        try std.testing.expectEqual(@as(u8, 0), set[@intCast(c.exfat_off_file_autc)]);
        try std.testing.expectEqual(@as(u16, 0xD11F), rd16v(&set, file_csum_i)); // real set checksum over the whole set (epoch access stamp included)
        try std.testing.expectEqual(@as(u8, 2), set[ut_entry_bytes + strm_nlen_i]);
        try std.testing.expectEqual(@as(u16, 0x8037), rd16v(&set, ut_entry_bytes + strm_hash_i)); // real rotate-add hash of "XY"
        try std.testing.expectEqual(entry_name_b, set[2 * ut_entry_bytes]);
        try std.testing.expectEqual(@as(u8, 'X'), set[2 * ut_entry_bytes + name_off_i]);
        try std.testing.expectEqual(@as(u8, 0), set[2 * ut_entry_bytes + name_off_i + 1]);
        try std.testing.expectEqual(@as(u8, 'Y'), set[2 * ut_entry_bytes + name_off_i + 2]);
        try std.testing.expectEqual(@as(u8, 0), set[2 * ut_entry_bytes + name_off_i + 4]);
        // The real port writes the stamp and checksum it computes, not the
        // stub-era counter knobs, so the knobs are retired here.
    }

    test "build rename set grows a second name entry with zero padding" {
        reset();
        var file_e = mkFile(2, 0x20);
        var strm_e = mkStream(2, 11, 512, false);
        const units = mkUnits19("ABCDEFGHIJKLMNOPQRS"); // 19 units
        var set: [c.exfat_max_set_bytes]u8 = @splat(0);
        const n = mu.exfat_build_rename_set(&set, &file_e, &strm_e, &units, 19);
        try std.testing.expectEqual(@as(u32, 128), n);
        try std.testing.expectEqual(@as(u8, 3), set[1]); // SecondaryCount = 1 + 2
        try std.testing.expectEqual(@as(u8, 19), set[ut_entry_bytes + strm_nlen_i]);
        try std.testing.expectEqual(@as(u8, 'A'), set[2 * ut_entry_bytes + name_off_i]);
        try std.testing.expectEqual(@as(u8, 'O'), set[2 * ut_entry_bytes + name_off_i + 14 * 2]);
        try std.testing.expectEqual(entry_name_b, set[3 * ut_entry_bytes]);
        try std.testing.expectEqual(@as(u8, 'P'), set[3 * ut_entry_bytes + name_off_i]);
        try std.testing.expectEqual(@as(u8, 'S'), set[3 * ut_entry_bytes + name_off_i + 3 * 2]);
        try std.testing.expectEqual(@as(u8, 0), set[3 * ut_entry_bytes + name_off_i + 4 * 2]);
    }

    test "rename prepare resolves same and cross-directory parents and refuses empty leaves" {
        reset();
        root_tree = true;
        var old_p: c.ExfatDir = .{};
        var new_p: c.ExfatDir = .{};
        var ol: ?[*:0]const u8 = null;
        var nl: ?[*:0]const u8 = null;
        const e = mu.exfat_rename_prepare(&m0, "/d/AB", "/d/XY", &old_p, &new_p, &ol, &nl);
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expectEqual(@as(u32, 8), old_p.cluster);
        try std.testing.expectEqual(@as(u32, 8), new_p.cluster);
        try std.testing.expectEqualStrings("AB", std.mem.sliceTo(ol.?, 0));
        try std.testing.expectEqualStrings("XY", std.mem.sliceTo(nl.?, 0));

        const e_cross = mu.exfat_rename_prepare(&m0, "/d/AB", "/dir/XY", &old_p, &new_p, &ol, &nl);
        try std.testing.expectEqual(ut_ok, e_cross);
        try std.testing.expectEqual(@as(u32, 8), old_p.cluster);
        try std.testing.expectEqual(@as(u32, dir_cluster), new_p.cluster);
        try std.testing.expectEqualStrings("AB", std.mem.sliceTo(ol.?, 0));
        try std.testing.expectEqualStrings("XY", std.mem.sliceTo(nl.?, 0));

        const e2 = mu.exfat_rename_prepare(&m0, "/d/AB", "/d/", &old_p, &new_p, &ol, &nl);
        try std.testing.expectEqual(ut_invalid_arg, e2);
    }

    test "place rename rewrites every slot when the entry count and parent are unchanged" {
        reset();
        var pos: [3]c.ExfatSetPos = undefined;
        pos[0] = .{ .cluster = dir_cluster, .index = 0 };
        pos[1] = .{ .cluster = dir_cluster, .index = 1 };
        pos[2] = .{ .cluster = dir_cluster, .index = 2 };
        var set: [96]u8 = @splat(0);
        set[0] = entry_file_b;
        set[32] = entry_stream_b;
        set[64] = entry_name_b;
        const dir = dirDummy();
        const e = mu.exfat_place_rename(&m0, &dir, &dir, &pos, 3, &set, 96);
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expectEqual(@as(u32, 3), write_count);
        try std.testing.expectEqual(@as(u64, dir_cluster), last_write_lba);
        const fresh: [3]u8 = .{ entry_file_b, entry_stream_b, entry_name_b };
        var k: usize = 0;
        while (k < 3) : (k += 1) {
            try std.testing.expectEqual(fresh[k], last_writes[k][k * ut_entry_bytes]);
        }
    }

    test "place rename relocates a longer set, then retires the old one" {
        reset();
        const units = mkUnits("AB");
        script[0] = mkFile(2, 0x20);
        script[1] = mkStream(2, 5, 1024, true);
        script[2] = mkName(units[0..2]);
        script_len = 3;
        var pos: [3]c.ExfatSetPos = undefined;
        pos[0] = .{ .cluster = dir_cluster, .index = 0 };
        pos[1] = .{ .cluster = dir_cluster, .index = 1 };
        pos[2] = .{ .cluster = dir_cluster, .index = 2 };
        var set: [128]u8 = @splat(0);
        set[0] = 0x99;
        const dir = dirDummy();
        const e = mu.exfat_place_rename(&m0, &dir, &dir, &pos, 3, &set, 128);
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expectEqual(@as(u32, 7), write_count);
        try std.testing.expectEqual(@as(u64, dir_cluster), last_write_lba);
        try std.testing.expectEqual(@as(u8, 0x99), last_writes[0][3 * ut_entry_bytes]);
        const dropped: [3]u8 = .{ entry_file_b, entry_stream_b, entry_name_b };
        var k: usize = 0;
        while (k < 3) : (k += 1) {
            try std.testing.expectEqual(dropped[k] & ~inuse, last_writes[k + 4][k * ut_entry_bytes]);
        }
    }

    test "place rename propagates the free-slot failure" {
        reset();
        script_err = c.ra8_err_not_supported;
        var pos: [3]c.ExfatSetPos = undefined;
        pos[0] = .{ .cluster = dir_cluster, .index = 0 };
        pos[1] = .{ .cluster = dir_cluster, .index = 1 };
        pos[2] = .{ .cluster = dir_cluster, .index = 2 };
        var set: [128]u8 = @splat(0);
        const dir = dirDummy();
        const e = mu.exfat_place_rename(&m0, &dir, &dir, &pos, 3, &set, 128);
        try std.testing.expectEqual(c.ra8_err_not_supported, e);
        try std.testing.expectEqual(@as(u32, 0), write_count);
    }

    test "place rename cross-dir rolls back partial destination write on I/O error" {
        reset();
        use_cluster_mem = true;
        const src_clus: u32 = 8;
        const dst_clus: u32 = dir_cluster;
        const units = mkUnits("AB");
        @memcpy(cluster_mem[src_clus][0..ut_entry_bytes], &mkFile(2, 0x20));
        @memcpy(cluster_mem[src_clus][ut_entry_bytes .. 2 * ut_entry_bytes], &mkStream(2, 5, 1024, true));
        @memcpy(cluster_mem[src_clus][2 * ut_entry_bytes .. 3 * ut_entry_bytes], &mkName(units[0..2]));
        var pos: [3]c.ExfatSetPos = .{
            .{ .cluster = src_clus, .index = 0 },
            .{ .cluster = src_clus, .index = 1 },
            .{ .cluster = src_clus, .index = 2 },
        };
        var set: [96]u8 = @splat(0);
        @memcpy(set[0..ut_entry_bytes], &mkFile(2, 0x20));
        @memcpy(set[ut_entry_bytes .. 2 * ut_entry_bytes], &mkStream(2, 5, 1024, true));
        @memcpy(set[2 * ut_entry_bytes .. 3 * ut_entry_bytes], &mkName(mkUnits("XY")[0..2]));
        const old_dir: c.ExfatDir = .{ .cluster = src_clus };
        const new_dir: c.ExfatDir = .{ .cluster = dst_clus };

        write_fail_at = 1;
        const e = mu.exfat_place_rename(&m0, &old_dir, &new_dir, &pos, 3, &set, 96);
        try std.testing.expectEqual(@as(u16, c.ra8_err_hw_error), e);
        try std.testing.expectEqual(@as(u8, 0), cluster_mem[dst_clus][0] & inuse);
        try std.testing.expectEqual(entry_file_b, cluster_mem[src_clus][0]);
        try std.testing.expectEqual(entry_stream_b, cluster_mem[src_clus][ut_entry_bytes]);
        try std.testing.expectEqual(entry_name_b, cluster_mem[src_clus][2 * ut_entry_bytes]);
    }

    test "place rename cross-dir rolls back destination and restores source if source drop fails" {
        reset();
        use_cluster_mem = true;
        const src_clus: u32 = 8;
        const dst_clus: u32 = dir_cluster;
        const units = mkUnits("AB");
        @memcpy(cluster_mem[src_clus][0..ut_entry_bytes], &mkFile(2, 0x20));
        @memcpy(cluster_mem[src_clus][ut_entry_bytes .. 2 * ut_entry_bytes], &mkStream(2, 5, 1024, true));
        @memcpy(cluster_mem[src_clus][2 * ut_entry_bytes .. 3 * ut_entry_bytes], &mkName(units[0..2]));
        var pos: [3]c.ExfatSetPos = .{
            .{ .cluster = src_clus, .index = 0 },
            .{ .cluster = src_clus, .index = 1 },
            .{ .cluster = src_clus, .index = 2 },
        };
        var set: [96]u8 = @splat(0);
        @memcpy(set[0..ut_entry_bytes], &mkFile(2, 0x20));
        @memcpy(set[ut_entry_bytes .. 2 * ut_entry_bytes], &mkStream(2, 5, 1024, true));
        @memcpy(set[2 * ut_entry_bytes .. 3 * ut_entry_bytes], &mkName(mkUnits("XY")[0..2]));
        const old_dir: c.ExfatDir = .{ .cluster = src_clus };
        const new_dir: c.ExfatDir = .{ .cluster = dst_clus };

        write_fail_at = 4;
        const e = mu.exfat_place_rename(&m0, &old_dir, &new_dir, &pos, 3, &set, 96);
        try std.testing.expectEqual(@as(u16, c.ra8_err_hw_error), e);
        try std.testing.expectEqual(entry_file_b, cluster_mem[src_clus][0]);
        try std.testing.expectEqual(entry_stream_b, cluster_mem[src_clus][ut_entry_bytes]);
        try std.testing.expectEqual(entry_name_b, cluster_mem[src_clus][2 * ut_entry_bytes]);
        try std.testing.expectEqual(@as(u8, 0), cluster_mem[dst_clus][0] & inuse);
        try std.testing.expectEqual(@as(u8, 0), cluster_mem[dst_clus][ut_entry_bytes] & inuse);
        try std.testing.expectEqual(@as(u8, 0), cluster_mem[dst_clus][2 * ut_entry_bytes] & inuse);
    }

    test "rename refuses an existing new name before anything is written" {
        reset();
        root_tree = true;
        const units = mkUnits("AB");
        script[0] = mkFile(2, 0x20);
        script[1] = mkStream(2, 5, 1024, false);
        script[2] = mkName(units[0..2]);
        script[3] = mkFile(2, 0x20);
        script[4] = mkStream(2, 6, 512, false);
        script[5] = mkName(mkUnits("XY")[0..2]);
        script_len = 6;
        const e = mu.exfat_rename(&m0, "/d/AB", "/d/XY");
        try std.testing.expectEqual(ut_exists, e);
        try std.testing.expectEqual(@as(u32, 0), write_count);
    }

    test "rename moves a file across directories and rejects directory cycles" {
        reset();
        use_cluster_mem = true;
        const dn_dir = [_]u16{ 'd', 'i', 'r' };
        const dn_d = [_]u16{'d'};
        layDirSet(&cluster_mem[0], 0, &dn_dir, dir_cluster);
        layDirSet(&cluster_mem[0], 3, &dn_d, 8);
        const units = mkUnits("AB");
        @memcpy(cluster_mem[8][0..ut_entry_bytes], &mkFile(2, 0x20));
        @memcpy(cluster_mem[8][ut_entry_bytes .. 2 * ut_entry_bytes], &mkStream(2, 5, 1024, true));
        @memcpy(cluster_mem[8][2 * ut_entry_bytes .. 3 * ut_entry_bytes], &mkName(units[0..2]));

        const e = mu.exfat_rename(&m0, "/d/AB", "/dir/XY");
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expectEqual(@as(u8, 0), cluster_mem[8][0] & inuse);
        try std.testing.expectEqual(entry_file_b, cluster_mem[dir_cluster][0]);
        try std.testing.expectEqual(entry_stream_b, cluster_mem[dir_cluster][ut_entry_bytes]);
        try std.testing.expectEqual(entry_name_b, cluster_mem[dir_cluster][2 * ut_entry_bytes]);
        try std.testing.expectEqual(@as(u8, 'X'), cluster_mem[dir_cluster][2 * ut_entry_bytes + name_off_i]);
        try std.testing.expectEqual(@as(u8, 'Y'), cluster_mem[dir_cluster][2 * ut_entry_bytes + name_off_i + 2]);
        try std.testing.expectEqual(@as(u32, 5), rd32v(&cluster_mem[dir_cluster], ut_entry_bytes + @as(usize, @intCast(c.exfat_strm_off_clus))));

        const cycle_e = mu.exfat_rename(&m0, "/d", "/d/SELF");
        try std.testing.expectEqual(ut_invalid_arg, cycle_e);
    }

    test "rename honors the read-only attribute" {
        reset();
        root_tree = true;
        const units = mkUnits("AB");
        script[0] = mkFile(2, @intCast(c.exfat_attr_read_only));
        script[1] = mkStream(2, 5, 1024, false);
        script[2] = mkName(units[0..2]);
        script_len = 3;
        const e = mu.exfat_rename(&m0, "/d/AB", "/d/XY");
        try std.testing.expectEqual(ut_access_denied, e);
        try std.testing.expectEqual(@as(u32, 0), write_count);
    }

    test "rename rebuilds the set and places it when the count is unchanged" {
        reset();
        root_tree = true;
        const units = mkUnits("AB");
        script[0] = mkFile(2, 0x20);
        script[1] = mkStream(2, 5, 1024, false);
        script[2] = mkName(units[0..2]);
        script_len = 3;
        const e = mu.exfat_rename(&m0, "/d/AB", "/d/XY");
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expectEqual(@as(u32, 3), write_count);
        // The count-unchanged path rewrites IN PLACE: the set stays in use, so
        // the type bytes are live entries, not retired ones. The real hash,
        // checksum, and access stamp are what the written slots carry.
        try std.testing.expectEqual(entry_file_b, last_writes[0][0 * ut_entry_bytes]);
        try std.testing.expectEqual(entry_stream_b, last_writes[1][1 * ut_entry_bytes]);
        try std.testing.expectEqual(entry_name_b, last_writes[2][2 * ut_entry_bytes]);
        try std.testing.expectEqual(@as(u8, 'X'), last_writes[2][2 * ut_entry_bytes + name_off_i]);
        try std.testing.expectEqual(@as(u8, 'Y'), last_writes[2][2 * ut_entry_bytes + name_off_i + 2]);
        try std.testing.expectEqual(@as(u16, 0x8037), rd16v(&last_writes[1], ut_entry_bytes + strm_hash_i));
        try std.testing.expectEqual(@as(u32, 0x210000), rd32v(&last_writes[0], @intCast(c.exfat_off_file_atime)));
        try std.testing.expectEqual(@as(u16, 0x51D2), rd16v(&last_writes[0], file_csum_i));
    }

    // listdir tests

    test "gather name consumes secondaries and converts the units once" {
        reset();
        const units = mkUnits("AB");
        script[0] = mkName(units[0..2]);
        script[1] = mkGarbage(0x99); // a non-Name secondary is skipped
        script_len = 2;
        script_start = 2;
        var cur = freshCursor(2);
        var name: [ut_name_u8_cap]u8 = @splat(0);
        const e = mu.exfat_gather_name(&m0, &cur, 3, 2, &name, @intCast(ut_name_u8_cap));
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expectEqual(@as(u8, 'A'), name[0]);
        try std.testing.expectEqual(@as(u8, 'B'), name[1]);
        try std.testing.expectEqual(@as(u8, 0), name[2]);
        try std.testing.expectEqual(@as(u32, 2), cur.scanned); // both secondaries consumed
    }

    test "gather name yields nothing for units no UTF-8 string encodes" {
        reset();
        // A surrogate half is a unit no UTF-8 string encodes: the gatherer
        // reports ok and emits nothing rather than mojibake.
        var ne = mkName(mkUnits("X")[0..1]);
        wr16(&ne, name_off_i, 0xD800);
        script[0] = ne;
        script_len = 1;
        var cur = freshCursor(0);
        var name: [ut_name_u8_cap]u8 = @splat(0);
        var e = mu.exfat_gather_name(&m0, &cur, 2, 1, &name, @intCast(ut_name_u8_cap));
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expectEqual(@as(u8, 0), name[0]);

        // An encodable non-ASCII unit converts: E9 is "e" with an acute accent
        // (two UTF-8 bytes 0xC3 0xA9), not garbage to refuse.
        ne = mkName(mkUnits("X")[0..1]);
        wr16(&ne, name_off_i, 0x00E9);
        script[0] = ne;
        script_len = 1;
        cur = freshCursor(0);
        name = @splat(0);
        e = mu.exfat_gather_name(&m0, &cur, 2, 1, &name, @intCast(ut_name_u8_cap));
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expectEqual(@as(u8, 0xC3), name[0]);
        try std.testing.expectEqual(@as(u8, 0xA9), name[1]);
        try std.testing.expectEqual(@as(u8, 0), name[2]);
    }

    test "gather name propagates a backend failure mid-set" {
        reset();
        script_err = c.ra8_err_not_supported;
        var cur = freshCursor(0);
        var name: [ut_name_u8_cap]u8 = @splat(0);
        const e = mu.exfat_gather_name(&m0, &cur, 3, 2, &name, @intCast(ut_name_u8_cap));
        try std.testing.expectEqual(c.ra8_err_not_supported, e);
    }

    test "list emit reports a directory with zero size and a file with its bytes" {
        reset();
        const units = mkUnits("HI");
        var file_e = mkFile(2, @intCast(c.exfat_attr_directory));
        script[0] = mkStream(2, 5, 4096, true); // a directory's allocation, not a size
        script[1] = mkName(units[0..2]);
        script_len = 2;
        var cur = freshCursor(0);
        var out: c.FsDirent = .{};
        var present = false;
        const e = mu.exfat_list_emit(&m0, &cur, &file_e, &out, &present);
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expect(present);
        try std.testing.expectEqual(@as(u64, 0), out.size_bytes);
        try std.testing.expectEqual(@as(u8, @intCast(c.exfat_attr_directory)), out.attr);
        try std.testing.expectEqualStrings("HI", std.mem.sliceTo(&out.name, 0));

        reset();
        file_e = mkFile(2, 0x20);
        script[0] = mkStream(2, 5, 1234, true);
        script[1] = mkName(units[0..2]);
        script_len = 2;
        cur = freshCursor(0);
        out = .{};
        present = false;
        const e2 = mu.exfat_list_emit(&m0, &cur, &file_e, &out, &present);
        try std.testing.expectEqual(ut_ok, e2);
        try std.testing.expect(present);
        try std.testing.expectEqual(@as(u64, 1234), out.size_bytes);
    }

    test "list emit skips a non-stream secondary and an unconvertible name" {
        reset();
        var file_e = mkFile(2, 2); // SecondaryCount says one more entry follows
        script[0] = mkGarbage(0x55); // not a Stream entry
        script_len = 1;
        var cur = freshCursor(0);
        var out: c.FsDirent = .{};
        var present = false;
        const e = mu.exfat_list_emit(&m0, &cur, &file_e, &out, &present);
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expect(!present);

        reset();
        var ne = mkName(mkUnits("X")[0..1]);
        wr16(&ne, name_off_i, 0xD800); // a surrogate: no UTF-8 string encodes it
        script[0] = mkStream(2, 5, 100, false);
        script[1] = ne;
        script_len = 2;
        file_e = mkFile(2, 0x20);
        cur = freshCursor(0);
        out = .{};
        present = false;
        const e2 = mu.exfat_list_emit(&m0, &cur, &file_e, &out, &present);
        try std.testing.expectEqual(ut_ok, e2);
        try std.testing.expect(!present);
    }

    test "dir next skips junk, emits a set and ends at EOD" {
        reset();
        const units = mkUnits("AB");
        script[0] = mkGarbage(0x55);
        script[1] = mkFile(2, 0x20);
        script[2] = mkStream(2, 5, 1234, true);
        script[3] = mkName(units[0..2]);
        script[4] = mkGarbage(entry_eod_b);
        script_len = 5;
        var cur = freshCursor(0);
        var out: c.FsDirent = .{};
        var present = false;
        const e = mu.exfat_dir_next(&m0, &cur, &out, &present);
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expect(present);
        try std.testing.expectEqualStrings("AB", std.mem.sliceTo(&out.name, 0));
        try std.testing.expectEqual(@as(u64, 1234), out.size_bytes);

        var out2: c.FsDirent = .{};
        var present2 = false;
        const e2 = mu.exfat_dir_next(&m0, &cur, &out2, &present2);
        try std.testing.expectEqual(ut_ok, e2);
        try std.testing.expect(!present2);
    }

    test "dir next reports a clean end when the backend runs dry" {
        reset();
        var cur = freshCursor(0);
        var out: c.FsDirent = .{};
        var present = true;
        const e = mu.exfat_dir_next(&m0, &cur, &out, &present);
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expect(!present);
    }

    test "dir next reports invalid size past the scan limit" {
        reset();
        var cur = freshCursor(0);
        cur.scanned = ut_scan_limit;
        var out: c.FsDirent = .{};
        var present = false;
        const e = mu.exfat_dir_next(&m0, &cur, &out, &present);
        try std.testing.expectEqual(ut_invalid_size, e);
    }

    test "listdir walks a whole directory through the callback" {
        reset();
        const units_ab = mkUnits("AB");
        const units_cd = mkUnits("CD");
        script[0] = mkFile(2, 0x20);
        script[1] = mkStream(2, 5, 100, false);
        script[2] = mkName(units_ab[0..2]);
        script[3] = mkFile(2, @intCast(c.exfat_attr_directory));
        script[4] = mkStream(2, 6, 4096, true);
        script[5] = mkName(units_cd[0..2]);
        script[6] = mkGarbage(entry_eod_b);
        script_len = 7;
        cb_n = 0;
        const dir = dirDummy();
        const e = mu.exfat_listdir(&m0, &dir, listCb, null);
        try std.testing.expectEqual(ut_ok, e);
        try std.testing.expectEqual(@as(usize, 2), cb_n);
        try std.testing.expectEqualStrings("AB", std.mem.sliceTo(&cb_names[0], 0));
        try std.testing.expectEqualStrings("CD", std.mem.sliceTo(&cb_names[1], 0));
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};
