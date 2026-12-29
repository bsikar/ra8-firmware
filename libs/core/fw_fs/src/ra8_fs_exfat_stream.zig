//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exFAT growth (RA8FW-1118 cluster growth, RA8FW-1119 directory growth):
//! pick the next cluster, turn a contiguous run into a real FAT chain, link
//! a freshly allocated cluster onto a file's or directory's allocation, grow
//! one cluster at a time, and rewrite a grown directory's own Stream entry.
//! RA8FW-1120 adds the stream-write half: resolve a byte offset to a
//! sector, zero-fill an unwritten prefix, write the payload, and flush a
//! file's entry set back to the volume. Ported from
//! sibling modules, now an include stub.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_alloc = @import("ra8_fs_alloc.zig");
const fs_exfat_dir = @import("ra8_fs_exfat_dir.zig");
const fs_exfat_read = @import("ra8_fs_exfat_read.zig");
const fs_exfat_write = @import("ra8_fs_exfat_write.zig");
const fs_fat_core = @import("ra8_fs_fat_core.zig");
const fs_fat_entry = @import("ra8_fs_fat_entry.zig");
const fs_fat_fileio = @import("ra8_fs_fat_fileio.zig");
const fs_fat_state = @import("ra8_fs_fat_state.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");
const fs_time = @import("ra8_fs_time.zig");

const ok: u16 = c.ra8_ok;
const first_data: u32 = @intCast(c.cluster_first_data);

/// Take `prefer` when it names a free data cluster; scan from the hint when
/// it is taken or lies outside the data region.
pub fn exfat_pick_cluster(m: *const c.FsMount, bmp_lba: u64, prefer: u32, out: *u32) u16 {
    const past_end: u64 = @as(u64, first_data) + @as(u64, m.count_of_clusters);
    if ((prefer >= first_data) and (@as(u64, prefer) < past_end)) {
        var is_free: u8 = 0;
        const pe = fs_exfat_write.exfat_bitmap_test(m, bmp_lba, prefer, &is_free);
        if (pe != ok) {
            return pe;
        }
        if (is_free != 0) {
            out.* = prefer;
            return ok;
        }
    }
    return fs_exfat_write.exfat_bitmap_scan(m, bmp_lba, 1, out);
}

/// Write a real FAT chain over a contiguous run, ending at `next`: every
/// already-allocated cluster points at its successor (the next integer on a
/// contiguous run) and the tail points at `next`. The caller writes `next`'s
/// end-of-chain marker.
pub fn exfat_materialize_run(m: *const c.FsMount, first: u32, alloc: u32, tail: u32, next: u32) u16 {
    if (alloc == 0) return c.ra8_err_invalid_state;
    var i: u32 = 0;
    while (i + 1 < alloc) : (i += 1) {
        const here = std.math.add(u32, first, i) catch return c.ra8_err_protocol_error;
        const succ = std.math.add(u32, here, 1) catch return c.ra8_err_protocol_error;
        const e = fs_fat_entry.fat_set(m, here, succ);
        if (e != ok) {
            return e;
        }
    }
    return fs_fat_entry.fat_set(m, tail, next);
}

/// Attach a freshly allocated cluster to the file's allocation. Nothing to
/// link while the file owns no clusters or the new cluster continues a
/// NoFatChain run; a broken run is converted to a real chain first, and a
/// chained allocation just links tail to `next`.
pub fn exfat_link_cluster(file: *c.FsFile, next: u32) u16 {
    if (file.alloc_clusters == 0) {
        return ok;
    }
    if ((file.no_fat_chain != 0) and (@as(u64, next) == @as(u64, file.tail_cluster) + 1)) {
        return ok;
    }
    const m = file.mount orelse return c.ra8_err_invalid_state;
    if (file.no_fat_chain != 0) {
        const e = exfat_materialize_run(
            m,
            file.first_cluster,
            file.alloc_clusters,
            file.tail_cluster,
            next,
        );
        if (e != ok) {
            return e;
        }
        file.no_fat_chain = 0;
    } else {
        const e = fs_fat_entry.fat_set(m, file.tail_cluster, next);
        if (e != ok) {
            return e;
        }
    }
    return fs_fat_entry.fat_set(m, next, fs_fat_core.eoc_write(m));
}

/// Add one cluster to a file's allocation: mark it in the bitmap FIRST and
/// only then link it, so a mid-grow failure leaks a cluster (a later fsck
/// reclaims it) instead of leaving the file pointing at a "free" cluster.
pub fn exfat_grow_one(file: *c.FsFile) u16 {
    const m = file.mount orelse return c.ra8_err_invalid_state;
    var bmp_lba: u64 = 0;
    var e = fs_alloc.exfat_bitmap_lba(m, &bmp_lba);
    if (e != ok) {
        return e;
    }
    const prefer: u32 = if (file.alloc_clusters > 0) (file.tail_cluster +| 1) else 0;
    var next: u32 = 0;
    e = exfat_pick_cluster(m, bmp_lba, prefer, &next);
    if (e != ok) {
        return e;
    }
    e = fs_exfat_write.exfat_bitmap_mark(m, bmp_lba, next, 1);
    if (e != ok) {
        return e;
    }
    fs_alloc.alloc_hint_set(m, next +| 1);
    e = exfat_link_cluster(file, next);
    if (e != ok) {
        return e;
    }
    if (file.alloc_clusters == 0) {
        file.first_cluster = next;
        file.cur_cluster = next;
        file.walk_cache_idx = 0;
        file.walk_cache_cluster = next;
    }
    file.tail_cluster = next;
    file.alloc_clusters += 1;
    return ok;
}

/// Grow the file until it owns `need` clusters.
pub fn exfat_ensure_clusters(file: *c.FsFile, need: u32) u16 {
    while (file.alloc_clusters < need) {
        const e = exfat_grow_one(file);
        if (e != ok) {
            return e;
        }
    }
    return ok;
}

// Directory growth (RA8FW-1119): the same allocation with the two things a
// directory needs that a mid-write file does not -- the new cluster is ZEROED
// before it is linked, and the directory's OWN Stream entry in its parent is
// rewritten so DataLength and NoFatChain keep describing the run after the
// mount that grew it is gone.

const max_set_bytes: u32 = @intCast(c.exfat_max_set_bytes);
const set_writable: u32 = @intCast(c.exfat_set_writable);
const entry_bytes: u32 = @intCast(c.exfat_entry_bytes);
const off_file_secnt: u32 = @intCast(c.exfat_off_file_secnt);
const off_file_csum: u32 = @intCast(c.exfat_off_file_csum);
const strm_off_flags: u32 = @intCast(c.exfat_strm_off_flags);
const off_strm_valid: u32 = @intCast(c.exfat_off_strm_valid);
const strm_off_dlen: u32 = @intCast(c.exfat_strm_off_dlen);
const secflag_alloc: u8 = @intCast(c.exfat_secflag_alloc);
const secflag_poss: u8 = @intCast(c.exfat_secflag_poss);

/// Survey a directory's allocation into run coordinates: a contiguous run is
/// pure arithmetic, a FAT-chained one is walked to its tail. A directory
/// always owns at least one cluster, so there is no owns-nothing case.
pub fn exfat_dir_survey(m: ?*const c.FsMount, dir: *const c.ExfatDir, out_alloc: *u32, out_tail: *u32, out_nofat: *u8) u16 {
    if (dir.contig_end != 0) {
        if (dir.contig_end <= dir.cluster) return c.ra8_err_protocol_error;
        out_nofat.* = 1;
        out_alloc.* = dir.contig_end - dir.cluster;
        out_tail.* = dir.contig_end - 1;
        return ok;
    }
    const mount_ptr = m orelse return c.ra8_err_null_ptr;
    out_nofat.* = 0;
    var clus = dir.cluster;
    var held: u32 = 1;
    var guard: u32 = 0;
    while (guard < mount_ptr.count_of_clusters) : (guard += 1) {
        var next: u32 = 0;
        const e = fs_fat_entry.fat_get(mount_ptr, clus, &next);
        if (e != ok) return e;
        if (fs_prim.is_eoc(mount_ptr, next)) {
            out_alloc.* = held;
            out_tail.* = clus;
            return ok;
        }
        if (next < first_data or (next - first_data) >= mount_ptr.count_of_clusters) return c.ra8_err_protocol_error;
        clus = next;
        held += 1;
    }
    return c.ra8_err_protocol_error;
}

/// Attach `next` to a directory's run. Staying contiguous writes nothing;
/// a broken run is converted to a real FAT chain first; a chained run just
/// links its tail. `next` is capped with an end-of-chain marker once it is
/// reachable.
pub fn exfat_dir_link(m: ?*const c.FsMount, first: u32, alloc: u32, tail: u32, nofat: *u8, next: u32) u16 {
    if ((nofat.* != 0) and (@as(u64, next) == @as(u64, tail) + 1)) {
        return ok;
    }
    const mount_ptr = m orelse return c.ra8_err_null_ptr;
    if (nofat.* != 0) {
        const e = exfat_materialize_run(mount_ptr, first, alloc, tail, next);
        if (e != ok) {
            return e;
        }
        nofat.* = 0;
    } else {
        const e = fs_fat_entry.fat_set(mount_ptr, tail, next);
        if (e != ok) {
            return e;
        }
    }
    return fs_fat_entry.fat_set(mount_ptr, next, fs_fat_core.eoc_write(mount_ptr));
}

/// Rewrite a grown directory's own Stream entry in its parent: read the
/// entry set back from the recorded head, patch the Stream entry's flags,
/// ValidDataLength and DataLength (a directory's valid length equals its
/// data length, and both equal the ALLOCATION), recompute the set checksum
/// and write the set back.
pub fn exfat_dir_relen(m: *const c.FsMount, dir: *const c.ExfatDir, new_bytes: u64, nofat: u8) u16 {
    var set: [max_set_bytes]u8 = @splat(0);
    var cur: c.ExfatCursor = .{};
    cur.cluster = dir.self_cluster;
    cur.entry_in_cluster = dir.self_index;
    var e = fs_exfat_read.exfat_next_entry(m, &cur, &set);
    if (e != ok) {
        return e;
    }
    const count: u32 = 1 + @as(u32, set[off_file_secnt]);
    if (count < 2) return c.ra8_err_protocol_error;
    if (count > set_writable) return c.ra8_err_not_supported;
    var k: u32 = 1;
    while (k < count) : (k += 1) {
        e = fs_exfat_read.exfat_next_entry(m, &cur, set[k * entry_bytes ..].ptr);
        if (e != ok) {
            return e;
        }
    }
    const strm = set[entry_bytes..];
    strm[strm_off_flags] = if (nofat != 0) secflag_alloc else secflag_poss;
    fs_fat_core.wr64(strm[off_strm_valid..].ptr, new_bytes);
    fs_fat_core.wr64(strm[strm_off_dlen..].ptr, new_bytes);
    fs_prim.wr16(set[off_file_csum..].ptr, fs_exfat_write.exfat_set_checksum(&set, count * entry_bytes));
    return fs_exfat_write.exfat_write_dir_set(m, dir.self_cluster, dir.self_index, &set, count * entry_bytes);
}

/// The on-disk half of a directory grow: pick a cluster (preferring the
/// tail's successor to stay contiguous), ZERO it before anything links it,
/// mark it used, link it (converting the run to a FAT chain if contiguity
/// broke), and retire the old tail cluster's trailing end-of-directory
/// markers so the walk crosses into the fresh cluster.
pub fn exfat_dir_append(m: *const c.FsMount, dir: *const c.ExfatDir, alloc: u32, tail: u32, nofat: *u8) u16 {
    var bmp_lba: u64 = 0;
    var e = fs_alloc.exfat_bitmap_lba(m, &bmp_lba);
    if (e != ok) {
        return e;
    }
    var next: u32 = 0;
    e = exfat_pick_cluster(m, bmp_lba, tail +| 1, &next);
    if (e != ok) {
        return e;
    }
    e = fs_exfat_dir.exfat_zero_cluster(m, next);
    if (e != ok) {
        return e;
    }
    e = fs_exfat_write.exfat_bitmap_mark(m, bmp_lba, next, 1);
    if (e != ok) {
        return e;
    }
    fs_alloc.alloc_hint_set(m, next +| 1);
    e = exfat_dir_link(m, dir.cluster, alloc, tail, nofat, next);
    if (e != ok) {
        return e;
    }
    return fs_exfat_dir.exfat_seal_cluster(m, tail);
}

/// Grow a directory by one cluster: survey the run, append a zeroed cluster,
/// then rewrite the directory's own Stream entry -- the volume ROOT has no
/// entry set to patch (its extent is the boot-sector FAT chain the link just
/// extended), a subdirectory must update it or the next mount reads the old
/// length and cannot see the cluster this call added.
pub fn exfat_grow_dir(m: *const c.FsMount, dir: *c.ExfatDir) u16 {
    var alloc: u32 = 0;
    var tail: u32 = 0;
    var nofat: u8 = 0;
    var e = exfat_dir_survey(m, dir, &alloc, &tail, &nofat);
    if (e != ok) {
        return e;
    }
    e = exfat_dir_append(m, dir, alloc, tail, &nofat);
    if (e != ok) {
        return e;
    }
    const new_alloc = alloc + 1;
    const cbytes = fs_prim.cluster_bytes(m);
    if (dir.self_cluster >= first_data) {
        e = exfat_dir_relen(m, dir, @as(u64, new_alloc) * cbytes, nofat);
        if (e != ok) {
            return e;
        }
    }
    dir.contig_end = if (nofat != 0) dir.cluster + new_alloc else 0;
    return ok;
}

// Stream write (RA8FW-1120)

const strm_off_clus: u32 = @intCast(c.exfat_strm_off_clus);
const off_file_attr: u32 = @intCast(c.exfat_off_file_attr);
const attr_archive: u8 = @intCast(c.exfat_attr_archive);

/// Resolve the cluster at chain index `idx` of an already-grown file. A
/// contiguous file is arithmetic; a chained one walks the FAT from the
/// forward waypoint the read path maintains, so a sequential write costs one
/// FAT lookup per cluster rather than one per cluster from the head.
pub fn exfat_cluster_at(file: *c.FsFile, idx: u32, out: *u32) u16 {
    if (file.no_fat_chain != 0) {
        out.* = std.math.add(u32, file.first_cluster, idx) catch return c.ra8_err_protocol_error;
        return ok;
    }
    const m = file.mount orelse return c.ra8_err_invalid_state;
    // Nested rather than joined, because only the inner guard has both
    // answers available: by the time a chained file is walked its waypoint
    // is always a real cluster, so a joined condition would carry a branch
    // no input can make false.
    var from = file.first_cluster;
    var hops = idx;
    if (file.walk_cache_cluster >= first_data) {
        if (idx >= file.walk_cache_idx) {
            from = file.walk_cache_cluster;
            hops = idx - file.walk_cache_idx;
        }
    }
    var cur = from;
    var i: u32 = 0;
    while (i < hops) : (i += 1) {
        var next: u32 = 0;
        const e = fs_fat_entry.fat_get(m, cur, &next);
        if (e != ok) {
            return e;
        }
        if (fs_prim.is_eoc(m, next)) {
            return c.ra8_err_invalid_state;
        }
        cur = next;
    }
    file.walk_cache_idx = idx;
    file.walk_cache_cluster = cur;
    out.* = cur;
    return ok;
}

/// Locate byte position `pos` on the volume, allocating to reach it: the one
/// place both the data loop and the gap-filling loop turn a file offset into
/// a sector plus an offset inside it.
pub fn exfat_slice_at(file: *c.FsFile, pos: u64, out_lba: *u64, out_off: *u32, out_room: *u32) u16 {
    const m = file.mount orelse return c.ra8_err_invalid_state;
    const cbytes = fs_prim.cluster_bytes(m);
    const sector = fs_prim.bps(m);
    if (cbytes == 0 or sector == 0) return c.ra8_err_invalid_state;
    const idx64 = pos / cbytes;
    if (idx64 >= std.math.maxInt(u32)) return c.ra8_err_invalid_size;
    const idx: u32 = @intCast(idx64);
    var e = exfat_ensure_clusters(file, idx + 1);
    if (e != ok) {
        return e;
    }
    var cur: u32 = 0;
    e = exfat_cluster_at(file, idx, &cur);
    if (e != ok) {
        return e;
    }
    file.cur_cluster = cur;
    const in_cluster: u32 = @intCast(pos % cbytes);
    out_lba.* = fs_fat_entry.cluster_to_lba(m, cur) + in_cluster / sector;
    out_off.* = in_cluster % sector;
    out_room.* = sector - out_off.*;
    return ok;
}

/// Fill `[valid_bytes, offset)` with real zeros: ValidDataLength is a PREFIX
/// length, so once bytes land beyond it the gap cannot be recorded as
/// unwritten -- the only honest answer is to write the zeros a reader is
/// entitled to see. Each iteration advances `valid_bytes` by at least one
/// byte, so the loop is bounded by the gap it was given.
pub fn exfat_close_gap(file: *c.FsFile) u16 {
    const m = file.mount orelse return c.ra8_err_invalid_state;
    while (file.valid_bytes < file.offset) {
        var lba: u64 = 0;
        var off: u32 = 0;
        var room: u32 = 0;
        var e = exfat_slice_at(file, file.valid_bytes, &lba, &off, &room);
        if (e != ok) {
            return e;
        }
        const gap = file.offset - file.valid_bytes;
        var n = room;
        if (gap < room) {
            n = @intCast(gap);
        }
        e = fs_fat_fileio.write_into_sector(m, lba, off, &fs_fat_state.zero_sector, n);
        if (e != ok) {
            return e;
        }
        file.valid_bytes += n;
    }
    return ok;
}

/// Write `len` bytes at the handle's offset: fill the unwritten prefix first,
/// then stream the payload sector by sector, extending the allocation and
/// both lengths as it goes.
pub fn exfat_write_stream(file: *c.FsFile, buf: [*]const u8, len: u32) u16 {
    const m = file.mount orelse return c.ra8_err_invalid_state;
    if (file.offset > std.math.maxInt(u64) - @as(u64, len)) return c.ra8_err_invalid_size;
    var e = exfat_close_gap(file);
    if (e != ok) {
        return e;
    }
    var consumed: u32 = 0;
    while (consumed < len) {
        var lba: u64 = 0;
        var off: u32 = 0;
        var room: u32 = 0;
        e = exfat_slice_at(file, file.offset, &lba, &off, &room);
        if (e != ok) {
            return e;
        }
        var put = len - consumed;
        if (put > room) {
            put = room;
        }
        e = fs_fat_fileio.write_into_sector(m, lba, off, buf + consumed, put);
        if (e != ok) {
            return e;
        }
        consumed += put;
        file.offset += put;
        if (file.offset > file.valid_bytes) {
            file.valid_bytes = file.offset;
        }
        if (file.offset > file.size_bytes) {
            file.size_bytes = file.offset;
        }
    }
    return ok;
}

/// Patch a Stream-extension entry to describe the handle's current state:
/// the four fields a stream changes, as the full 64-bit lengths the format
/// defines. NoFatChain is asserted only for a file that actually owns
/// clusters; a contiguous run of nothing is a claim fsck checks.
pub fn exfat_patch_stream(file: *const c.FsFile, strm: [*]u8) void {
    var flags: u8 = secflag_poss;
    var first: u32 = 0;
    if (file.alloc_clusters > 0) {
        first = file.first_cluster;
        if (file.no_fat_chain != 0) {
            flags = secflag_alloc;
        }
    }
    strm[strm_off_flags] = flags;
    fs_fat_core.wr32(strm + strm_off_clus, first);
    fs_fat_core.wr64(strm + off_strm_valid, file.valid_bytes);
    fs_fat_core.wr64(strm + strm_off_dlen, file.size_bytes);
}

/// Read a file's entry set back into `set`, recording where it lives: the
/// ordinary directory cursor gathers it, so a set that straddles a cluster
/// boundary is read correctly rather than by flat arithmetic that would run
/// off the end of the first cluster.
pub fn exfat_gather_set(file: *const c.FsFile, set: [*]u8, at_file: *c.ExfatSetPos, at_stream: *c.ExfatSetPos) u16 {
    const m = file.mount orelse return c.ra8_err_invalid_state;
    if (file.entry_set_count < 2 or @as(u64, file.entry_set_count) * entry_bytes > max_set_bytes) {
        return c.ra8_err_protocol_error;
    }
    var cur = c.ExfatCursor{ .cluster = file.entry_set_cluster, .entry_in_cluster = file.entry_set_index, .scanned = 0, .contig_end = 0 };
    var k: u32 = 0;
    while (k < file.entry_set_count) : (k += 1) {
        const here = c.ExfatSetPos{ .cluster = cur.cluster, .index = cur.entry_in_cluster };
        const e = fs_exfat_read.exfat_next_entry(m, &cur, set + (k * entry_bytes));
        if (e != ok) {
            return e;
        }
        if (k == 0) {
            at_file.* = here;
        }
        if (k == 1) {
            at_stream.* = here;
        }
    }
    return ok;
}

/// Flush a file's entry set: stamp, patch the Stream entry, recompute the
/// set checksum, and write the File and Stream entries back at the
/// coordinates the gather recorded. Stamp and patch happen BEFORE the
/// checksum: it covers every byte both touch, so the other order writes a
/// set a host fsck rejects.
pub fn exfat_flush_set(file: *c.FsFile) u16 {
    const m = file.mount orelse return c.ra8_err_invalid_state;
    if (file.entry_set_count < 2 or @as(u64, file.entry_set_count) * entry_bytes > max_set_bytes) {
        return c.ra8_err_protocol_error;
    }
    var set: [max_set_bytes]u8 = @splat(0);
    var at_file = c.ExfatSetPos{ .cluster = 0, .index = 0 };
    var at_stream = c.ExfatSetPos{ .cluster = 0, .index = 0 };
    var e = exfat_gather_set(file, &set, &at_file, &at_stream);
    if (e != ok) {
        return e;
    }
    fs_time.exfat_file_stamp_write(&set);
    // A write also sets the archive attribute: the convention a backup tool
    // clears and the OS re-sets on modification. The low byte of the 16-bit
    // FileAttributes field carries it; the other bits are preserved.
    set[off_file_attr] |= attr_archive;
    exfat_patch_stream(file, set[entry_bytes..].ptr);
    fs_prim.wr16(set[off_file_csum..].ptr, fs_exfat_write.exfat_set_checksum(&set, file.entry_set_count * entry_bytes));
    e = fs_exfat_write.exfat_write_dir_set(m, at_file.cluster, at_file.index, &set, entry_bytes);
    if (e != ok) {
        return e;
    }
    return fs_exfat_write.exfat_write_dir_set(m, at_stream.cluster, at_stream.index, set[entry_bytes..].ptr, entry_bytes);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // exFAT growth (RA8FW-1118 cluster growth, RA8FW-1119 directory growth):
    // cluster pick, run materialization, NoFatChain linking, one-cluster
    // growth, the ensure loop, the directory side of the same machinery --
    // survey, link, entry-set rewrite, append and grow-dir -- and the
    // stream-write half (RA8FW-1120): cluster_at, slice_at, close_gap,
    // write_stream, patch_stream, gather_set and flush_set -- against a
    // small disk-backed backend with a real FAT and bitmap window.

    const fs = @import("root.zig");
    const st = fs.exfat_stream;
    const al = fs.alloc;

    const bps: u32 = 512;
    const spc: u32 = 1;
    const data_lba: u64 = 1000;
    const disk_sectors: usize = 8;
    const fat_lba: u64 = 900;
    const fat_secs: u64 = 2;
    const bmp_lba_want: u64 = 1002;

    const ut_ok: u16 = c.ra8_ok;
    const eoc: u32 = c.cluster_eoc_write_exfat;
    const ut_first_data: u32 = @intCast(c.cluster_first_data);

    // fakes

    var disk: [disk_sectors][bps]u8 = @splat(@splat(0));
    var fat: [8]u32 = @splat(0);
    var read_err: u16 = 0;
    var write_err: u16 = 0;

    fn reset() void {
        for (&disk) |*s| s.* = @splat(0);
        for (&fat) |*f| f.* = 0;
        read_err = 0;
        write_err = 0;
        al.alloc_state_reset();
        // the real table stands in: fill every file slot, none stays free
        while (true) {
            const f = fs.fat_state.alloc_file_slot();
            if (f == null) break;
            f.?.in_use = 1;
        }
    }

    /// The fake FAT: `fat[cluster - 2]`, entry 0 is the first data cluster.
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
            fatToSector(buf);
            return ut_ok;
        }
        const i: usize = @intCast(lba - data_lba);
        @memcpy(buf[0..bps], &disk[i]);
        return ut_ok;
    }

    fn write_block_backend(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]const u8) u16 {
        _ = .{ ctx, count };
        if (write_err != 0) return write_err;
        if (lba >= fat_lba and lba < fat_lba + fat_secs) {
            fatFromSector(@constCast(buf));
            return ut_ok;
        }
        const i: usize = @intCast(lba - data_lba);
        @memcpy(&disk[i], buf[0..bps]);
        return ut_ok;
    }

    var sec_buf: *[c.ra8_fs_sector_max]u8 = fs.fat_bytes.io_sector;

    // --- directory-growth fakes (RA8FW-1119): zero, seal, the entry cursor, ---
    // --- the set checksum and the set write-back, each mirroring the real ----
    // --- behavior against the fake disk --------------------------------------

    const err_not_found: u16 = @intCast(c.ra8_err_not_found);
    const entry_eod: u8 = 0x00;
    const entry_file: u8 = 0x85;
    const inuse_bit: u8 = 0x80;

    /// Stage a minimal File + Stream entry set at `cluster`/`idx` on the fake
    /// disk, with an intentionally stale set checksum.
    fn stageSet(cluster: u32, idx: u32, secnt: u8) void {
        const ci: usize = @intCast(cluster - ut_first_data);
        disk[ci][idx * 32] = entry_file;
        disk[ci][idx * 32 + 1] = secnt;
        disk[ci][idx * 32 + 2] = 0x12;
        disk[ci][idx * 32 + 3] = 0x34;
        const so: usize = (idx + 1) * 32;
        disk[ci][so] = 0xC0;
        disk[ci][so + 1] = 0x01; // AllocationPossible, NoFatChain clear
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
        m.count_of_clusters = 64;
        m.root_cluster = 2;
        al.fat_cache_reset();
        return m;
    }

    /// The stub-era find_bitmap answered with a canned cluster; the real one
    /// walks the root dir for the $Bitmap primary entry. Lay it: first cluster 4
    /// (lba 1002, the bitmap window), 8 bytes for the 64-cluster volume.
    fn layBitmap() void {
        disk[0][0] = @intCast(c.exfat_entry_bitmap);
        std.mem.writeInt(u32, disk[0][@intCast(c.exfat_strm_off_clus)..][0..4], 4, .little);
        std.mem.writeInt(u32, disk[0][@intCast(c.exfat_strm_off_dlen)..][0..4], 8, .little);
    }

    fn bindAndLba(m: *c.FsMount) u64 {
        layBitmap();
        al.alloc_state_bind(m);
        var lba: u64 = 0;
        std.debug.assert(al.exfat_bitmap_lba(m, &lba) == ut_ok);
        return lba;
    }

    fn fatAt(cluster: u32) u32 {
        return fat[cluster - 2];
    }

    fn setChecksum(set: []const u8) u16 {
        var cs: u16 = 0;
        for (set, 0..) |b, i| {
            if (i == 2 or i == 3) continue;
            const hi: u16 = if ((cs & 1) != 0) 0x8000 else 0;
            cs = hi +% (cs >> 1) +% @as(u16, b);
        }
        return cs;
    }

    // tests

    test "grow_one seeds an empty allocation at the first free cluster" {
        reset();
        var m = mount();
        var f: c.FsFile = .{};
        f.mount = &m;
        const lba = bindAndLba(&m);
        try std.testing.expectEqual(bmp_lba_want, lba);

        try std.testing.expectEqual(ut_ok, st.exfat_ensure_clusters(&f, 2));
        try std.testing.expectEqual(@as(u32, 2), f.alloc_clusters);
        try std.testing.expectEqual(@as(u32, 2), f.first_cluster);
        try std.testing.expectEqual(@as(u32, 2), f.cur_cluster);
        try std.testing.expectEqual(@as(u32, 3), f.tail_cluster);
        try std.testing.expectEqual(@as(u32, 2), f.walk_cache_cluster);
        try std.testing.expectEqual(@as(u32, 3), fatAt(2));
        try std.testing.expectEqual(eoc, fatAt(3));
        try std.testing.expectEqual(@as(u8, 0b11), disk[2][0]);
        try std.testing.expectEqual(@as(u32, 4), al.alloc_hint_get(&m));
    }

    test "pick_cluster prefers a free preference and scans around a taken one" {
        reset();
        var m = mount();
        const lba = bindAndLba(&m);
        var out: u32 = 0;
        try std.testing.expectEqual(ut_ok, st.exfat_pick_cluster(&m, lba, 7, &out));
        try std.testing.expectEqual(@as(u32, 7), out);

        disk[2][0] |= 1 << 5; // cluster 7 busy
        al.alloc_hint_set(&m, 4);
        try std.testing.expectEqual(ut_ok, st.exfat_pick_cluster(&m, lba, 7, &out));
        try std.testing.expectEqual(@as(u32, 4), out);
    }

    test "pick_cluster scans when the preference is outside the data region" {
        reset();
        var m = mount();
        const lba = bindAndLba(&m);
        var out: u32 = 0;
        try std.testing.expectEqual(ut_ok, st.exfat_pick_cluster(&m, lba, 1, &out));
        try std.testing.expectEqual(ut_first_data, out);
        try std.testing.expectEqual(ut_ok, st.exfat_pick_cluster(&m, lba, ut_first_data + 64, &out));
        try std.testing.expectEqual(ut_first_data, out);
    }

    test "materialize_run chains the run and points the tail at next" {
        reset();
        var m = mount();
        try std.testing.expectEqual(ut_ok, st.exfat_materialize_run(&m, 3, 3, 5, 9));
        try std.testing.expectEqual(@as(u32, 4), fatAt(3));
        try std.testing.expectEqual(@as(u32, 5), fatAt(4));
        try std.testing.expectEqual(@as(u32, 9), fatAt(5));
    }

    test "link_cluster leaves an empty allocation untouched" {
        reset();
        var m = mount();
        var f: c.FsFile = .{};
        f.mount = &m;
        try std.testing.expectEqual(ut_ok, st.exfat_link_cluster(&f, 5));
        try std.testing.expectEqual(@as(u32, 0), fat[0]);
        try std.testing.expectEqual(@as(u32, 0), fat[3]);
    }

    test "link_cluster keeps a NoFatChain run contiguous without FAT writes" {
        reset();
        var m = mount();
        var f: c.FsFile = .{};
        f.mount = &m;
        f.no_fat_chain = 1;
        f.first_cluster = 5;
        f.alloc_clusters = 3;
        f.tail_cluster = 7;
        try std.testing.expectEqual(ut_ok, st.exfat_link_cluster(&f, 8));
        try std.testing.expectEqual(@as(u32, 1), f.no_fat_chain);
        for (fat) |v| try std.testing.expectEqual(@as(u32, 0), v);
    }

    test "link_cluster converts a broken NoFatChain run into a real chain" {
        reset();
        var m = mount();
        var f: c.FsFile = .{};
        f.mount = &m;
        f.no_fat_chain = 1;
        f.first_cluster = 5;
        f.alloc_clusters = 3;
        f.tail_cluster = 7;
        disk[2][0] = 0b01111000; // clusters 5..8 busy, 9 free
        _ = bindAndLba(&m);
        al.alloc_hint_set(&m, 9);

        try std.testing.expectEqual(ut_ok, st.exfat_grow_one(&f));
        try std.testing.expectEqual(@as(u32, 0), f.no_fat_chain);
        try std.testing.expectEqual(@as(u32, 4), f.alloc_clusters);
        try std.testing.expectEqual(@as(u32, 9), f.tail_cluster);
        try std.testing.expectEqual(@as(u32, 6), fatAt(5));
        try std.testing.expectEqual(@as(u32, 7), fatAt(6));
        try std.testing.expectEqual(@as(u32, 9), fatAt(7));
        try std.testing.expectEqual(eoc, fatAt(9));
    }

    test "grow_one extends a chained allocation from the tail" {
        reset();
        var m = mount();
        var f: c.FsFile = .{};
        f.mount = &m;
        f.no_fat_chain = 0;
        f.first_cluster = 2;
        f.alloc_clusters = 1;
        f.tail_cluster = 2;
        disk[2][0] = 0b1; // cluster 2 busy
        _ = bindAndLba(&m);
        al.alloc_hint_set(&m, 3);

        try std.testing.expectEqual(ut_ok, st.exfat_grow_one(&f));
        try std.testing.expectEqual(@as(u32, 2), f.alloc_clusters);
        try std.testing.expectEqual(@as(u32, 3), f.tail_cluster);
        try std.testing.expectEqual(@as(u32, 3), fatAt(2));
        try std.testing.expectEqual(eoc, fatAt(3));
    }

    test "ensure_clusters tops the allocation up to the ask" {
        reset();
        var m = mount();
        var f: c.FsFile = .{};
        f.mount = &m;
        _ = bindAndLba(&m);

        try std.testing.expectEqual(ut_ok, st.exfat_ensure_clusters(&f, 3));
        try std.testing.expectEqual(@as(u32, 3), f.alloc_clusters);
        try std.testing.expectEqual(@as(u32, 4), f.tail_cluster);
        try std.testing.expectEqual(@as(u32, 3), fatAt(2));
        try std.testing.expectEqual(@as(u32, 4), fatAt(3));
        try std.testing.expectEqual(eoc, fatAt(4));
    }

    test "a backend write failure surfaces from grow_one before anything links" {
        reset();
        var m = mount();
        var f: c.FsFile = .{};
        f.mount = &m;
        al.alloc_state_bind(&m);
        write_err = 7;

        const e = st.exfat_ensure_clusters(&f, 1);
        try std.testing.expect(e != ut_ok);
        try std.testing.expectEqual(@as(u32, 0), f.alloc_clusters);
    }

    // directory growth

    test "dir_survey reads a contiguous run arithmetically" {
        reset();
        var dir: c.ExfatDir = .{};
        dir.cluster = 5;
        dir.contig_end = 8;
        var alloc: u32 = 0;
        var tail: u32 = 0;
        var nofat: u8 = 0;
        try std.testing.expectEqual(ut_ok, st.exfat_dir_survey(null, &dir, &alloc, &tail, &nofat));
        try std.testing.expectEqual(@as(u32, 3), alloc);
        try std.testing.expectEqual(@as(u32, 7), tail);
        try std.testing.expectEqual(@as(u8, 1), nofat);
    }

    test "dir_survey walks a FAT chain to its tail" {
        reset();
        var m = mount();
        fat[3] = 6;
        fat[4] = 7;
        fat[5] = eoc;
        var dir: c.ExfatDir = .{};
        dir.cluster = 5;
        var alloc: u32 = 0;
        var tail: u32 = 0;
        var nofat: u8 = 0xFF;
        try std.testing.expectEqual(ut_ok, st.exfat_dir_survey(&m, &dir, &alloc, &tail, &nofat));
        try std.testing.expectEqual(@as(u32, 3), alloc);
        try std.testing.expectEqual(@as(u32, 7), tail);
        try std.testing.expectEqual(@as(u8, 0), nofat);
    }

    test "dir_survey faults when a chained run points below the heap" {
        reset();
        var m = mount();
        fat[3] = 0; // free entry: invalid successor inside a chain
        var dir: c.ExfatDir = .{};
        dir.cluster = 5;
        var alloc: u32 = 0;
        var tail: u32 = 0;
        var nofat: u8 = 0;
        const e = st.exfat_dir_survey(&m, &dir, &alloc, &tail, &nofat);
        try std.testing.expect(e != ut_ok);
    }

    test "dir_link keeps a contiguous run contiguous without FAT writes" {
        reset();
        var nofat: u8 = 1;
        try std.testing.expectEqual(ut_ok, st.exfat_dir_link(null, 5, 3, 7, &nofat, 8));
        try std.testing.expectEqual(@as(u8, 1), nofat);
        for (fat) |v| try std.testing.expectEqual(@as(u32, 0), v);
    }

    test "dir_link converts a broken contiguous run into a real chain" {
        reset();
        var m = mount();
        var nofat: u8 = 1;
        try std.testing.expectEqual(ut_ok, st.exfat_dir_link(&m, 5, 3, 7, &nofat, 9));
        try std.testing.expectEqual(@as(u8, 0), nofat);
        try std.testing.expectEqual(@as(u32, 6), fatAt(5));
        try std.testing.expectEqual(@as(u32, 7), fatAt(6));
        try std.testing.expectEqual(@as(u32, 9), fatAt(7));
        try std.testing.expectEqual(eoc, fatAt(9));
    }

    test "dir_link links a chained run's tail" {
        reset();
        var m = mount();
        var nofat: u8 = 0;
        try std.testing.expectEqual(ut_ok, st.exfat_dir_link(&m, 5, 3, 7, &nofat, 9));
        try std.testing.expectEqual(@as(u8, 0), nofat);
        try std.testing.expectEqual(@as(u32, 9), fatAt(7));
        try std.testing.expectEqual(eoc, fatAt(9));
    }

    test "dir_relen patches the stream entry and rewrites the set" {
        reset();
        var m = mount();
        stageSet(7, 0, 1); // File + Stream at cluster 7, entry 0
        var dir: c.ExfatDir = .{};
        dir.cluster = 5;
        dir.contig_end = 6;
        dir.self_cluster = 7;
        dir.self_index = 0;

        try std.testing.expectEqual(ut_ok, st.exfat_dir_relen(&m, &dir, 1024, 1));
        // the real set write-back lands on the volume: cluster 7's sector
        try std.testing.expectEqual(@as(u8, 0x03), disk[5][32 + @as(usize, @intCast(c.exfat_strm_off_flags))]); // alloc | nofat
        try std.testing.expectEqual(@as(u64, 1024), rd64(disk[5][32..], @intCast(c.exfat_strm_off_dlen)));
        try std.testing.expectEqual(@as(u64, 1024), rd64(disk[5][32..], @intCast(c.exfat_off_strm_valid)));
        try std.testing.expectEqual(setChecksum(disk[5][0..64]), rd16(disk[5][0..], @intCast(c.exfat_off_file_csum)));
    }

    test "dir_relen refuses a set beyond the writable cap" {
        reset();
        var m = mount();
        stageSet(7, 0, 7); // 1 + 7 = 8 entries, one past the writable cap
        var dir: c.ExfatDir = .{};
        dir.self_cluster = 7;
        dir.self_index = 0;
        const e = st.exfat_dir_relen(&m, &dir, 1024, 1);
        try std.testing.expectEqual(@as(u16, @intCast(c.ra8_err_not_supported)), e);
    }

    test "dir_append zeroes the new cluster before linking and seals the old tail" {
        reset();
        var m = mount();
        _ = bindAndLba(&m);
        disk[2][0] = 0x08; // cluster 5 used, 6.. free
        disk[6][10] = 0xAB; // garbage in the cluster about to be picked
        disk[5][0] = 0x00; // trailing EOD marker in the old tail
        var dir: c.ExfatDir = .{};
        dir.cluster = 5;
        var nofat: u8 = 1;

        try std.testing.expectEqual(ut_ok, st.exfat_dir_append(&m, &dir, 3, 7, &nofat));
        try std.testing.expectEqual(@as(u8, 0), disk[6][10]); // zeroed before linking
        try std.testing.expectEqual(@as(u8, 0x48), disk[2][0]); // 5 and 8 marked used
        try std.testing.expectEqual(@as(u32, 9), al.alloc_hint_get(&m));
        for (fat) |v| try std.testing.expectEqual(@as(u32, 0), v); // stayed contiguous
        try std.testing.expectEqual(@as(u8, 0x05), disk[5][0]); // EOD retired
    }

    test "grow_dir grows a subdirectory and rewrites its own entry set" {
        reset();
        var m = mount();
        _ = bindAndLba(&m);
        disk[2][0] = 0x08; // cluster 5 used, 6.. free
        disk[4][3] = 0xAB; // garbage in the cluster about to be picked
        stageSet(7, 0, 1); // the subdirectory's own set, in its parent
        var dir: c.ExfatDir = .{};
        dir.cluster = 5;
        dir.contig_end = 6;
        dir.self_cluster = 7;
        dir.self_index = 0;

        try std.testing.expectEqual(ut_ok, st.exfat_grow_dir(&m, &dir));
        try std.testing.expectEqual(@as(u8, 0), disk[4][3]); // new cluster zeroed
        try std.testing.expectEqual(@as(u8, 0x18), disk[2][0]); // 5 and 6 marked used
        try std.testing.expectEqual(@as(u8, 0x05), disk[3][0]); // old tail sealed
        try std.testing.expectEqual(setChecksum(disk[5][0..64]), rd16(disk[5][0..], @intCast(c.exfat_off_file_csum))); // set rewritten
        try std.testing.expectEqual(@as(u8, 0x03), disk[5][33]); // NoFatChain flag back on
        try std.testing.expectEqual(@as(u64, 1024), std.mem.readInt(u64, disk[5][40..48], .little));
        try std.testing.expectEqual(@as(u32, 7), dir.contig_end);
    }

    test "grow_dir leaves the root's entry set alone" {
        reset();
        var m = mount();
        _ = bindAndLba(&m);
        disk[2][0] = 0x08; // cluster 5 used, 6.. free
        stageSet(7, 0, 1); // a subdirectory's set sits elsewhere on the volume
        var dir: c.ExfatDir = .{};
        dir.cluster = 5;
        dir.contig_end = 6; // the root carries no self_cluster

        try std.testing.expectEqual(ut_ok, st.exfat_grow_dir(&m, &dir));
        try std.testing.expectEqual(@as(u16, 0x3412), rd16(disk[5][0..], 2)); // that set untouched
        try std.testing.expectEqual(@as(u8, 0x01), disk[5][33]);
        try std.testing.expectEqual(@as(u8, 0x18), disk[2][0]);
        try std.testing.expectEqual(@as(u32, 7), dir.contig_end);
    }

    test "grow_dir extends a chained directory over the FAT" {
        reset();
        var m = mount();
        _ = bindAndLba(&m);
        disk[2][0] = 0x08; // cluster 5 used, 6.. free
        fat[3] = eoc; // a chained one-cluster directory
        stageSet(7, 0, 1);
        var dir: c.ExfatDir = .{};
        dir.cluster = 5;
        dir.self_cluster = 7;
        dir.self_index = 0;

        try std.testing.expectEqual(ut_ok, st.exfat_grow_dir(&m, &dir));
        try std.testing.expectEqual(@as(u32, 6), fatAt(5)); // tail linked
        try std.testing.expectEqual(eoc, fatAt(6)); // new tail capped
        try std.testing.expectEqual(@as(u8, 0x01), disk[5][33]); // NoFatChain stays clear
        try std.testing.expectEqual(@as(u64, 1024), std.mem.readInt(u64, disk[5][40..48], .little));
        try std.testing.expectEqual(@as(u32, 0), dir.contig_end);
    }

    // stream write (RA8FW-1120)

    fn rd16(buf: []const u8, off: usize) u16 {
        return @as(u16, buf[off]) | (@as(u16, buf[off + 1]) << 8);
    }

    fn rd32(buf: []const u8, off: usize) u32 {
        return @as(u32, buf[off]) | (@as(u32, buf[off + 1]) << 8) |
            (@as(u32, buf[off + 2]) << 16) | (@as(u32, buf[off + 3]) << 24);
    }

    fn rd64(buf: []const u8, off: usize) u64 {
        return @as(u64, rd32(buf, off)) | (@as(u64, rd32(buf, off + 4)) << 32);
    }

    test "cluster_at is arithmetic on a contiguous file" {
        reset();
        var m = mount();
        var f: c.FsFile = .{};
        f.mount = &m;
        f.no_fat_chain = 1;
        f.first_cluster = 5;
        var out: u32 = 0;
        try std.testing.expectEqual(ut_ok, st.exfat_cluster_at(&f, 2, &out));
        try std.testing.expectEqual(@as(u32, 7), out);
    }

    test "cluster_at walks a chain from the waypoint and faults past its end" {
        reset();
        var m = mount();
        var f: c.FsFile = .{};
        f.mount = &m;
        f.first_cluster = 2;
        fat[0] = 3; // cluster 2 -> 3
        fat[1] = eoc; // cluster 3 -> EOC
        var out: u32 = 0;
        try std.testing.expectEqual(ut_ok, st.exfat_cluster_at(&f, 1, &out));
        try std.testing.expectEqual(@as(u32, 3), out);
        try std.testing.expectEqual(@as(u32, 1), f.walk_cache_idx);
        try std.testing.expectEqual(@as(u32, 3), f.walk_cache_cluster);
        try std.testing.expectEqual(c.ra8_err_invalid_state, st.exfat_cluster_at(&f, 2, &out));
        // A backward seek restarts from the chain head, not the waypoint.
        try std.testing.expectEqual(ut_ok, st.exfat_cluster_at(&f, 0, &out));
        try std.testing.expectEqual(@as(u32, 2), out);
    }

    test "slice_at grows the allocation and lands the sector" {
        reset();
        var m = mount();
        var f: c.FsFile = .{};
        f.mount = &m;
        _ = bindAndLba(&m);
        var lba: u64 = 0;
        var off: u32 = 0;
        var room: u32 = 0;
        try std.testing.expectEqual(ut_ok, st.exfat_slice_at(&f, 600, &lba, &off, &room));
        try std.testing.expectEqual(@as(u32, 2), f.alloc_clusters);
        try std.testing.expectEqual(data_lba + 1, lba);
        try std.testing.expectEqual(@as(u32, 88), off);
        try std.testing.expectEqual(@as(u32, bps - 88), room);
        try std.testing.expectEqual(@as(u32, 3), f.cur_cluster);
    }

    test "close_gap zero-fills the unwritten prefix" {
        reset();
        var m = mount();
        var f: c.FsFile = .{};
        f.mount = &m;
        f.no_fat_chain = 1;
        f.first_cluster = 2;
        f.alloc_clusters = 1;
        f.valid_bytes = 0;
        f.offset = 5;
        f.size_bytes = 5;
        @memset(disk[0][0..10], 0xAA);
        try std.testing.expectEqual(ut_ok, st.exfat_close_gap(&f));
        for (disk[0][0..5]) |b| try std.testing.expectEqual(@as(u8, 0), b);
        try std.testing.expectEqual(@as(u8, 0xAA), disk[0][5]);
        try std.testing.expectEqual(@as(u64, 5), f.valid_bytes);
    }

    test "write_stream fills the gap then appends across a cluster boundary" {
        reset();
        var m = mount();
        var f: c.FsFile = .{};
        f.mount = &m;
        _ = bindAndLba(&m);
        disk[2][0] = 0x01; // the root's own cluster is taken: the file lands off it
        f.valid_bytes = 0;
        f.offset = 3; // positioned past the prefix: a hole to fill first
        f.size_bytes = 3;
        var buf = "hello".*;
        try std.testing.expectEqual(ut_ok, st.exfat_write_stream(&f, &buf, 5));
        try std.testing.expectEqual(@as(u8, 0), disk[1][0]);
        try std.testing.expectEqual(@as(u8, 0), disk[1][2]);
        try std.testing.expectEqual(@as(u8, 'h'), disk[1][3]);
        try std.testing.expectEqual(@as(u64, 8), f.valid_bytes);
        try std.testing.expectEqual(@as(u64, 8), f.offset);
        try std.testing.expectEqual(@as(u64, 8), f.size_bytes);

        var big: [600]u8 = @splat(0xB7);
        try std.testing.expectEqual(ut_ok, st.exfat_write_stream(&f, &big, 600));
        try std.testing.expectEqual(@as(u32, 2), f.alloc_clusters);
        try std.testing.expectEqual(@as(u64, 608), f.size_bytes);
    }

    test "flush_set stamps, patches, archives and re-checksums the set" {
        reset();
        var m = mount();
        var f: c.FsFile = .{};
        f.mount = &m;
        stageSet(2, 0, 2);
        f.entry_set_cluster = 2;
        f.entry_set_index = 0;
        f.entry_set_count = 2;
        f.alloc_clusters = 1;
        f.first_cluster = 2;
        f.no_fat_chain = 1;
        f.valid_bytes = 5;
        f.size_bytes = 5;
        try std.testing.expectEqual(ut_ok, st.exfat_flush_set(&f));
        // File entry: the archive bit is set and the checksum covers every byte
        // but its own two.
        try std.testing.expectEqual(@as(u8, 0x20), disk[0][@intCast(c.exfat_off_file_attr)] & 0x20);
        const cs = setChecksum(disk[0][0..64]);
        try std.testing.expectEqual(cs, rd16(disk[0][0..], @intCast(c.exfat_off_file_csum)));
        // Stream entry: allocated and contiguous, FirstCluster 2, lengths 5.
        try std.testing.expectEqual(@as(u8, 0x03), disk[0][32 + @as(usize, @intCast(c.exfat_strm_off_flags))]);
        const so: usize = 32;
        try std.testing.expectEqual(@as(u32, 2), rd32(disk[0][so..], @intCast(c.exfat_strm_off_clus)));
        try std.testing.expectEqual(@as(u64, 5), rd64(disk[0][so..], @intCast(c.exfat_off_strm_valid)));
        try std.testing.expectEqual(@as(u64, 5), rd64(disk[0][so..], @intCast(c.exfat_strm_off_dlen)));
    }

    test "flush_set keeps an empty file's stream entry cluster-free" {
        reset();
        var m = mount();
        var f: c.FsFile = .{};
        f.mount = &m;
        stageSet(2, 0, 2);
        f.entry_set_cluster = 2;
        f.entry_set_index = 0;
        f.entry_set_count = 2;
        try std.testing.expectEqual(ut_ok, st.exfat_flush_set(&f));
        try std.testing.expectEqual(@as(u8, 0x01), disk[0][32 + @as(usize, @intCast(c.exfat_strm_off_flags))]);
        try std.testing.expectEqual(@as(u32, 0), rd32(disk[0][32..], @intCast(c.exfat_strm_off_clus)));
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }

    test "exfat_stream hardening: null mount, zero geometry, oversized entry_set_count, and u64 offset overflow" {
        reset();
        var m = mount();
        var f: c.FsFile = .{};
        var lba: u64 = 0;
        var off: u32 = 0;
        var room: u32 = 0;
        const payload = "data";

        // Null mount returns invalid_state instead of trapping on file.mount.?.
        try std.testing.expectEqual(c.ra8_err_invalid_state, st.exfat_grow_one(&f));
        try std.testing.expectEqual(c.ra8_err_invalid_state, st.exfat_slice_at(&f, 0, &lba, &off, &room));
        try std.testing.expectEqual(c.ra8_err_invalid_state, st.exfat_write_stream(&f, payload, 4));
        try std.testing.expectEqual(c.ra8_err_invalid_state, st.exfat_flush_set(&f));

        // Zero sector/cluster size returns invalid_state rather than dividing by zero.
        f.mount = &m;
        m.bytes_per_sector = 0;
        try std.testing.expectEqual(c.ra8_err_invalid_state, st.exfat_slice_at(&f, 0, &lba, &off, &room));
        m.bytes_per_sector = bps;

        // Offset near maxInt(u64) fails cleanly with invalid_size without wrapping.
        f.offset = std.math.maxInt(u64) - 2;
        try std.testing.expectEqual(c.ra8_err_invalid_size, st.exfat_write_stream(&f, payload, 4));

        // Corrupt entry_set_count (< 2 or exceeding max_set_bytes) returns protocol_error instead of overflowing stack buffer.
        f.entry_set_count = 1;
        try std.testing.expectEqual(c.ra8_err_protocol_error, st.exfat_flush_set(&f));
        f.entry_set_count = 99;
        try std.testing.expectEqual(c.ra8_err_protocol_error, st.exfat_flush_set(&f));

        // Contiguous cluster index overflow returns protocol_error instead of panicking.
        f.no_fat_chain = 1;
        f.first_cluster = std.math.maxInt(u32);
        var out_c: u32 = 0;
        try std.testing.expectEqual(c.ra8_err_protocol_error, st.exfat_cluster_at(&f, 1, &out_c));
    }
};
