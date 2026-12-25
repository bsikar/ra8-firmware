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
//! sibling Zig modules, now an include stub.

const std = @import("std");
const c = @import("fs_api.zig");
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

const ok: u16 = c.k_ra8_ok;
const first_data: u32 = @intCast(c.k_cluster_first_data);

/// Take `prefer` when it names a free data cluster; scan from the hint when
/// it is taken or lies outside the data region.
pub fn internal_exfat_pick_cluster(m: *const c.ra8_fs_mount_t, bmp_lba: u64, prefer: u32, out: *u32) callconv(.c) u16 {
    const past_end: u64 = @as(u64, first_data) + @as(u64, m.count_of_clusters);
    if ((prefer >= first_data) and (@as(u64, prefer) < past_end)) {
        var is_free: u8 = 0;
        const pe = fs_exfat_write.priv_exfat_bitmap_test(m, bmp_lba, prefer, &is_free);
        if (pe != ok) {
            return pe;
        }
        if (is_free != 0) {
            out.* = prefer;
            return ok;
        }
    }
    return fs_exfat_write.priv_exfat_bitmap_scan(m, bmp_lba, 1, out);
}

/// Write a real FAT chain over a contiguous run, ending at `next`: every
/// already-allocated cluster points at its successor (the next integer on a
/// contiguous run) and the tail points at `next`. The caller writes `next`'s
/// end-of-chain marker.
pub fn internal_exfat_materialize_run(m: *const c.ra8_fs_mount_t, first: u32, alloc: u32, tail: u32, next: u32) callconv(.c) u16 {
    if (alloc == 0) return c.k_ra8_err_invalid_state;
    var i: u32 = 0;
    while (i + 1 < alloc) : (i += 1) {
        const here = std.math.add(u32, first, i) catch return c.k_ra8_err_protocol_error;
        const succ = std.math.add(u32, here, 1) catch return c.k_ra8_err_protocol_error;
        const e = fs_fat_entry.priv_fat_set(m, here, succ);
        if (e != ok) {
            return e;
        }
    }
    return fs_fat_entry.priv_fat_set(m, tail, next);
}

/// Attach a freshly allocated cluster to the file's allocation. Nothing to
/// link while the file owns no clusters or the new cluster continues a
/// NoFatChain run; a broken run is converted to a real chain first, and a
/// chained allocation just links tail to `next`.
pub fn internal_exfat_link_cluster(file: *c.ra8_fs_file_t, next: u32) callconv(.c) u16 {
    if (file.alloc_clusters == 0) {
        return ok;
    }
    if ((file.no_fat_chain != 0) and (@as(u64, next) == @as(u64, file.tail_cluster) + 1)) {
        return ok;
    }
    const m = file.mount orelse return c.k_ra8_err_invalid_state;
    if (file.no_fat_chain != 0) {
        const e = internal_exfat_materialize_run(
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
        const e = fs_fat_entry.priv_fat_set(m, file.tail_cluster, next);
        if (e != ok) {
            return e;
        }
    }
    return fs_fat_entry.priv_fat_set(m, next, fs_fat_core.priv_eoc_write(m));
}

/// Add one cluster to a file's allocation: mark it in the bitmap FIRST and
/// only then link it, so a mid-grow failure leaks a cluster (a later fsck
/// reclaims it) instead of leaving the file pointing at a "free" cluster.
pub fn internal_exfat_grow_one(file: *c.ra8_fs_file_t) callconv(.c) u16 {
    const m = file.mount orelse return c.k_ra8_err_invalid_state;
    var bmp_lba: u64 = 0;
    var e = fs_alloc.priv_exfat_bitmap_lba(m, &bmp_lba);
    if (e != ok) {
        return e;
    }
    const prefer: u32 = if (file.alloc_clusters > 0) (file.tail_cluster +| 1) else 0;
    var next: u32 = 0;
    e = internal_exfat_pick_cluster(m, bmp_lba, prefer, &next);
    if (e != ok) {
        return e;
    }
    e = fs_exfat_write.priv_exfat_bitmap_mark(m, bmp_lba, next, 1);
    if (e != ok) {
        return e;
    }
    fs_alloc.priv_alloc_hint_set(m, next +| 1);
    e = internal_exfat_link_cluster(file, next);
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
pub fn priv_exfat_ensure_clusters(file: *c.ra8_fs_file_t, need: u32) callconv(.c) u16 {
    while (file.alloc_clusters < need) {
        const e = internal_exfat_grow_one(file);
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

const max_set_bytes: u32 = @intCast(c.k_exfat_max_set_bytes);
const set_writable: u32 = @intCast(c.k_exfat_set_writable);
const entry_bytes: u32 = @intCast(c.k_exfat_entry_bytes);
const off_file_secnt: u32 = @intCast(c.k_exfat_off_file_secnt);
const off_file_csum: u32 = @intCast(c.k_exfat_off_file_csum);
const strm_off_flags: u32 = @intCast(c.k_exfat_strm_off_flags);
const off_strm_valid: u32 = @intCast(c.k_exfat_off_strm_valid);
const strm_off_dlen: u32 = @intCast(c.k_exfat_strm_off_dlen);
const secflag_alloc: u8 = @intCast(c.k_exfat_secflag_alloc);
const secflag_poss: u8 = @intCast(c.k_exfat_secflag_poss);

/// Survey a directory's allocation into run coordinates: a contiguous run is
/// pure arithmetic, a FAT-chained one is walked to its tail. A directory
/// always owns at least one cluster, so there is no owns-nothing case.
pub fn internal_exfat_dir_survey(m: ?*const c.ra8_fs_mount_t, dir: *const c.exfat_dir_t, out_alloc: *u32, out_tail: *u32, out_nofat: *u8) callconv(.c) u16 {
    if (dir.contig_end != 0) {
        if (dir.contig_end <= dir.cluster) return c.k_ra8_err_protocol_error;
        out_nofat.* = 1;
        out_alloc.* = dir.contig_end - dir.cluster;
        out_tail.* = dir.contig_end - 1;
        return ok;
    }
    const m_ptr = m orelse return c.k_ra8_err_null_ptr;
    out_nofat.* = 0;
    var clus = dir.cluster;
    var held: u32 = 1;
    var guard: u32 = 0;
    while (guard < m_ptr.count_of_clusters) : (guard += 1) {
        var next: u32 = 0;
        const e = fs_fat_entry.priv_fat_get(m_ptr, clus, &next);
        if (e != ok) return e;
        if (fs_prim.priv_is_eoc(m_ptr, next) != 0) {
            out_alloc.* = held;
            out_tail.* = clus;
            return ok;
        }
        if (next < first_data or (next - first_data) >= m_ptr.count_of_clusters) return c.k_ra8_err_protocol_error;
        clus = next;
        held += 1;
    }
    return c.k_ra8_err_protocol_error;
}

/// Attach `next` to a directory's run. Staying contiguous writes nothing;
/// a broken run is converted to a real FAT chain first; a chained run just
/// links its tail. `next` is capped with an end-of-chain marker once it is
/// reachable.
pub fn internal_exfat_dir_link(m: ?*const c.ra8_fs_mount_t, first: u32, alloc: u32, tail: u32, nofat: *u8, next: u32) callconv(.c) u16 {
    if ((nofat.* != 0) and (@as(u64, next) == @as(u64, tail) + 1)) {
        return ok;
    }
    const m_ptr = m orelse return c.k_ra8_err_null_ptr;
    if (nofat.* != 0) {
        const e = internal_exfat_materialize_run(m_ptr, first, alloc, tail, next);
        if (e != ok) {
            return e;
        }
        nofat.* = 0;
    } else {
        const e = fs_fat_entry.priv_fat_set(m_ptr, tail, next);
        if (e != ok) {
            return e;
        }
    }
    return fs_fat_entry.priv_fat_set(m_ptr, next, fs_fat_core.priv_eoc_write(m_ptr));
}

/// Rewrite a grown directory's own Stream entry in its parent: read the
/// entry set back from the recorded head, patch the Stream entry's flags,
/// ValidDataLength and DataLength (a directory's valid length equals its
/// data length, and both equal the ALLOCATION), recompute the set checksum
/// and write the set back.
pub fn internal_exfat_dir_relen(m: *const c.ra8_fs_mount_t, dir: *const c.exfat_dir_t, new_bytes: u64, nofat: u8) callconv(.c) u16 {
    var set: [max_set_bytes]u8 = @splat(0);
    var cur = std.mem.zeroes(c.exfat_cursor_t);
    cur.cluster = dir.self_cluster;
    cur.entry_in_cluster = dir.self_index;
    var e = fs_exfat_read.priv_exfat_next_entry(m, &cur, &set);
    if (e != ok) {
        return e;
    }
    const count: u32 = 1 + @as(u32, set[off_file_secnt]);
    if (count < 2) return c.k_ra8_err_protocol_error;
    if (count > set_writable) return c.k_ra8_err_not_supported;
    var k: u32 = 1;
    while (k < count) : (k += 1) {
        e = fs_exfat_read.priv_exfat_next_entry(m, &cur, set[k * entry_bytes ..].ptr);
        if (e != ok) {
            return e;
        }
    }
    const strm = set[entry_bytes..];
    strm[strm_off_flags] = if (nofat != 0) secflag_alloc else secflag_poss;
    fs_fat_core.priv_wr64(strm[off_strm_valid..].ptr, new_bytes);
    fs_fat_core.priv_wr64(strm[strm_off_dlen..].ptr, new_bytes);
    fs_prim.priv_wr16(set[off_file_csum..].ptr, fs_exfat_write.priv_exfat_set_checksum(&set, count * entry_bytes));
    return fs_exfat_write.priv_exfat_write_dir_set(m, dir.self_cluster, dir.self_index, &set, count * entry_bytes);
}

/// The on-disk half of a directory grow: pick a cluster (preferring the
/// tail's successor to stay contiguous), ZERO it before anything links it,
/// mark it used, link it (converting the run to a FAT chain if contiguity
/// broke), and retire the old tail cluster's trailing end-of-directory
/// markers so the walk crosses into the fresh cluster.
pub fn internal_exfat_dir_append(m: *const c.ra8_fs_mount_t, dir: *const c.exfat_dir_t, alloc: u32, tail: u32, nofat: *u8) callconv(.c) u16 {
    var bmp_lba: u64 = 0;
    var e = fs_alloc.priv_exfat_bitmap_lba(m, &bmp_lba);
    if (e != ok) {
        return e;
    }
    var next: u32 = 0;
    e = internal_exfat_pick_cluster(m, bmp_lba, tail +| 1, &next);
    if (e != ok) {
        return e;
    }
    e = fs_exfat_dir.priv_exfat_zero_cluster(m, next);
    if (e != ok) {
        return e;
    }
    e = fs_exfat_write.priv_exfat_bitmap_mark(m, bmp_lba, next, 1);
    if (e != ok) {
        return e;
    }
    fs_alloc.priv_alloc_hint_set(m, next +| 1);
    e = internal_exfat_dir_link(m, dir.cluster, alloc, tail, nofat, next);
    if (e != ok) {
        return e;
    }
    return fs_exfat_dir.priv_exfat_seal_cluster(m, tail);
}

/// Grow a directory by one cluster: survey the run, append a zeroed cluster,
/// then rewrite the directory's own Stream entry -- the volume ROOT has no
/// entry set to patch (its extent is the boot-sector FAT chain the link just
/// extended), a subdirectory must update it or the next mount reads the old
/// length and cannot see the cluster this call added.
pub fn priv_exfat_grow_dir(m: *const c.ra8_fs_mount_t, dir: *c.exfat_dir_t) callconv(.c) u16 {
    var alloc: u32 = 0;
    var tail: u32 = 0;
    var nofat: u8 = 0;
    var e = internal_exfat_dir_survey(m, dir, &alloc, &tail, &nofat);
    if (e != ok) {
        return e;
    }
    e = internal_exfat_dir_append(m, dir, alloc, tail, &nofat);
    if (e != ok) {
        return e;
    }
    const new_alloc = alloc + 1;
    const cbytes = fs_prim.priv_cluster_bytes(m);
    if (dir.self_cluster >= first_data) {
        e = internal_exfat_dir_relen(m, dir, @as(u64, new_alloc) * cbytes, nofat);
        if (e != ok) {
            return e;
        }
    }
    dir.contig_end = if (nofat != 0) dir.cluster + new_alloc else 0;
    return ok;
}

// Stream write (RA8FW-1120)

const strm_off_clus: u32 = @intCast(c.k_exfat_strm_off_clus);
const off_file_attr: u32 = @intCast(c.k_exfat_off_file_attr);
const attr_archive: u8 = @intCast(c.k_exfat_attr_archive);

/// Resolve the cluster at chain index `idx` of an already-grown file. A
/// contiguous file is arithmetic; a chained one walks the FAT from the
/// forward waypoint the read path maintains, so a sequential write costs one
/// FAT lookup per cluster rather than one per cluster from the head.
pub fn internal_exfat_cluster_at(file: *c.ra8_fs_file_t, idx: u32, out: *u32) callconv(.c) u16 {
    if (file.no_fat_chain != 0) {
        out.* = std.math.add(u32, file.first_cluster, idx) catch return c.k_ra8_err_protocol_error;
        return ok;
    }
    const m = file.mount orelse return c.k_ra8_err_invalid_state;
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
        const e = fs_fat_entry.priv_fat_get(m, cur, &next);
        if (e != ok) {
            return e;
        }
        if (fs_prim.priv_is_eoc(m, next) != 0) {
            return c.k_ra8_err_invalid_state;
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
pub fn internal_exfat_slice_at(file: *c.ra8_fs_file_t, pos: u64, out_lba: *u64, out_off: *u32, out_room: *u32) callconv(.c) u16 {
    const m = file.mount orelse return c.k_ra8_err_invalid_state;
    const cbytes = fs_prim.priv_cluster_bytes(m);
    const sector = fs_prim.priv_bps(m);
    if (cbytes == 0 or sector == 0) return c.k_ra8_err_invalid_state;
    const idx64 = pos / cbytes;
    if (idx64 >= std.math.maxInt(u32)) return c.k_ra8_err_invalid_size;
    const idx: u32 = @intCast(idx64);
    var e = priv_exfat_ensure_clusters(file, idx + 1);
    if (e != ok) {
        return e;
    }
    var cur: u32 = 0;
    e = internal_exfat_cluster_at(file, idx, &cur);
    if (e != ok) {
        return e;
    }
    file.cur_cluster = cur;
    const in_cluster: u32 = @intCast(pos % cbytes);
    out_lba.* = fs_fat_entry.priv_cluster_to_lba(m, cur) + in_cluster / sector;
    out_off.* = in_cluster % sector;
    out_room.* = sector - out_off.*;
    return ok;
}

/// Fill `[valid_bytes, offset)` with real zeros: ValidDataLength is a PREFIX
/// length, so once bytes land beyond it the gap cannot be recorded as
/// unwritten -- the only honest answer is to write the zeros a reader is
/// entitled to see. Each iteration advances `valid_bytes` by at least one
/// byte, so the loop is bounded by the gap it was given.
pub fn internal_exfat_close_gap(file: *c.ra8_fs_file_t) callconv(.c) u16 {
    const m = file.mount orelse return c.k_ra8_err_invalid_state;
    while (file.valid_bytes < file.offset) {
        var lba: u64 = 0;
        var off: u32 = 0;
        var room: u32 = 0;
        var e = internal_exfat_slice_at(file, file.valid_bytes, &lba, &off, &room);
        if (e != ok) {
            return e;
        }
        const gap = file.offset - file.valid_bytes;
        var n = room;
        if (gap < room) {
            n = @intCast(gap);
        }
        e = fs_fat_fileio.priv_write_into_sector(m, lba, off, &fs_fat_state.k_zero_sector, n);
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
pub fn priv_exfat_write_stream(file: *c.ra8_fs_file_t, buf: [*]const u8, len: u32) callconv(.c) u16 {
    const m = file.mount orelse return c.k_ra8_err_invalid_state;
    if (file.offset > std.math.maxInt(u64) - @as(u64, len)) return c.k_ra8_err_invalid_size;
    var e = internal_exfat_close_gap(file);
    if (e != ok) {
        return e;
    }
    var consumed: u32 = 0;
    while (consumed < len) {
        var lba: u64 = 0;
        var off: u32 = 0;
        var room: u32 = 0;
        e = internal_exfat_slice_at(file, file.offset, &lba, &off, &room);
        if (e != ok) {
            return e;
        }
        var put = len - consumed;
        if (put > room) {
            put = room;
        }
        e = fs_fat_fileio.priv_write_into_sector(m, lba, off, buf + consumed, put);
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
pub fn internal_exfat_patch_stream(file: *const c.ra8_fs_file_t, strm: [*]u8) callconv(.c) void {
    var flags: u8 = secflag_poss;
    var first: u32 = 0;
    if (file.alloc_clusters > 0) {
        first = file.first_cluster;
        if (file.no_fat_chain != 0) {
            flags = secflag_alloc;
        }
    }
    strm[strm_off_flags] = flags;
    fs_fat_core.priv_wr32(strm + strm_off_clus, first);
    fs_fat_core.priv_wr64(strm + off_strm_valid, file.valid_bytes);
    fs_fat_core.priv_wr64(strm + strm_off_dlen, file.size_bytes);
}

/// Read a file's entry set back into `set`, recording where it lives: the
/// ordinary directory cursor gathers it, so a set that straddles a cluster
/// boundary is read correctly rather than by flat arithmetic that would run
/// off the end of the first cluster.
pub fn internal_exfat_gather_set(file: *const c.ra8_fs_file_t, set: [*]u8, at_file: *c.exfat_setpos_t, at_stream: *c.exfat_setpos_t) callconv(.c) u16 {
    const m = file.mount orelse return c.k_ra8_err_invalid_state;
    if (file.entry_set_count < 2 or @as(u64, file.entry_set_count) * entry_bytes > max_set_bytes) {
        return c.k_ra8_err_protocol_error;
    }
    var cur = c.exfat_cursor_t{ .cluster = file.entry_set_cluster, .entry_in_cluster = file.entry_set_index, .scanned = 0, .contig_end = 0 };
    var k: u32 = 0;
    while (k < file.entry_set_count) : (k += 1) {
        const here = c.exfat_setpos_t{ .cluster = cur.cluster, .index = cur.entry_in_cluster };
        const e = fs_exfat_read.priv_exfat_next_entry(m, &cur, set + (k * entry_bytes));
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
pub fn priv_exfat_flush_set(file: *c.ra8_fs_file_t) callconv(.c) u16 {
    const m = file.mount orelse return c.k_ra8_err_invalid_state;
    if (file.entry_set_count < 2 or @as(u64, file.entry_set_count) * entry_bytes > max_set_bytes) {
        return c.k_ra8_err_protocol_error;
    }
    var set: [max_set_bytes]u8 = @splat(0);
    var at_file = c.exfat_setpos_t{ .cluster = 0, .index = 0 };
    var at_stream = c.exfat_setpos_t{ .cluster = 0, .index = 0 };
    var e = internal_exfat_gather_set(file, &set, &at_file, &at_stream);
    if (e != ok) {
        return e;
    }
    fs_time.priv_exfat_file_stamp_write(&set);
    // A write also sets the archive attribute: the convention a backup tool
    // clears and the OS re-sets on modification. The low byte of the 16-bit
    // FileAttributes field carries it; the other bits are preserved.
    set[off_file_attr] |= attr_archive;
    internal_exfat_patch_stream(file, set[entry_bytes..].ptr);
    fs_prim.priv_wr16(set[off_file_csum..].ptr, fs_exfat_write.priv_exfat_set_checksum(&set, file.entry_set_count * entry_bytes));
    e = fs_exfat_write.priv_exfat_write_dir_set(m, at_file.cluster, at_file.index, &set, entry_bytes);
    if (e != ok) {
        return e;
    }
    return fs_exfat_write.priv_exfat_write_dir_set(m, at_stream.cluster, at_stream.index, set[entry_bytes..].ptr, entry_bytes);
}
