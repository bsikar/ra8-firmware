//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FAT read / write / seek / tell / size I/O.
//!
//! The read side positions to the cluster
//! covering the file offset (a sequential-read waypoint cache keeps a long
//! read from re-walking the chain from the head), serves zeros past exFAT's
//! `ValidDataLength`, and streams sector slices out. The write side grows
//! the chain cluster by cluster with its own forward waypoint, patches the
//! on-disk dir entry with the new cluster and size, and refuses a write
//! that would push a FAT file past the 4 GiB `DIR_FileSize` ceiling.
//! `alloc_eoc_cluster` and `write_into_sector` live here too:
//! every other port that grows a chain or does a read-modify-write reaches
//! them through these exports.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_exfat_stream = @import("ra8_fs_exfat_stream.zig");
const fs_fat_bytes = @import("ra8_fs_fat_bytes.zig");
const fs_fat_core = @import("ra8_fs_fat_core.zig");
const fs_fat_dir = @import("ra8_fs_fat_dir.zig");
const fs_fat_entry = @import("ra8_fs_fat_entry.zig");
const fs_file = @import("ra8_fs_file.zig");
const fs_lock = @import("ra8_fs_lock.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");
const fs_stat = @import("ra8_fs_stat.zig");
const fs_time = @import("ra8_fs_time.zig");

const Mount = c.FsMount;
pub const File = c.FsFile;
const Mode = c.FsMode;
const ok: u16 = c.ra8_ok;
const err_null_ptr: u16 = c.ra8_err_null_ptr;
const err_invalid_state: u16 = c.ra8_err_invalid_state;
const err_invalid_size: u16 = c.ra8_err_invalid_size;
const err_invalid_arg: u16 = c.ra8_err_invalid_arg;
const err_not_found: u16 = c.ra8_err_not_found;
const err_access_denied: u16 = c.ra8_err_access_denied;
const attr_read_only: u8 = @intCast(c.ra8_fs_attr_read_only);

const first_data: u32 = @intCast(c.cluster_first_data);
const max_file_bytes: u64 = @intCast(c.ra8_fs_fat_max_file_bytes);
const type_exfat = c.ra8_fs_type_exfat;
const mode_read = c.ra8_fs_mode_read;
const mode_write = c.ra8_fs_mode_write;
const attr_archive: u8 = @intCast(c.ra8_fs_attr_archive);

/// Walk `n` clusters forward from `start` along the FAT chain. The read
/// path uses this to position to the cluster covering `file->offset`; it
/// stops early on EOC and reports where it got to.
pub fn skip_clusters(m: *const Mount, start: u32, n: u32, out: *u32) u16 {
    if (n > m.count_of_clusters) return err_invalid_state;
    var cur = start;
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        var next: u32 = 0;
        const e = fs_fat_entry.fat_get(m, cur, &next);
        if (e != ok) {
            return e;
        }
        if (fs_prim.is_eoc(m, next)) {
            out.* = cur;
            return err_invalid_state;
        }
        cur = next;
    }
    out.* = cur;
    return ok;
}

/// Read up to one sector's worth of bytes at the file's current offset:
/// resolve the cluster covering `file->offset`, read the containing sector,
/// copy the relevant slice into `buf`. The offset is NOT advanced here;
/// the caller does that.
///
/// The read accelerator: a sequential read advances the offset one cluster
/// at a time, so a FAT file resumes the walk from the cached forward
/// waypoint (`walk_cache_cluster` at `walk_cache_idx`) instead of
/// re-walking from the chain head on every sector -- O(n) over a file,
/// not the O(n^2) a per-sector walk-from-head would cost. The cache is
/// used only when it names a real data cluster AND the target is at or
/// ahead of it; a backward seek re-walks from the head. exFAT contiguous
/// files (`no_fat_chain`) have no valid FAT chain at all: the clusters are
/// sequential from the first one.
pub fn read_one_chunk(file: *File, buf: [*]u8, remaining: u32, out_take: *u32) u16 {
    const m = file.mount orelse return err_invalid_state;
    const cluster_bytes = fs_prim.cluster_bytes(m);
    const bps = fs_prim.bps(m);
    if (cluster_bytes == 0 or bps == 0) return err_invalid_state;
    const cluster_idx64 = file.offset / cluster_bytes;
    if (cluster_idx64 > std.math.maxInt(u32)) return err_invalid_size;
    const cluster_idx_now: u32 = @intCast(cluster_idx64);
    var target: u32 = 0;
    if (file.no_fat_chain != 0) {
        target = std.math.add(u32, file.first_cluster, cluster_idx_now) catch return err_invalid_state;
    } else {
        var walk_from = file.first_cluster;
        var walk_n = cluster_idx_now;
        if (file.walk_cache_cluster >= first_data and cluster_idx_now >= file.walk_cache_idx) {
            walk_from = file.walk_cache_cluster;
            walk_n = cluster_idx_now - file.walk_cache_idx;
        }
        const werr = skip_clusters(m, walk_from, walk_n, &target);
        if (werr != ok) {
            return werr;
        }
        file.walk_cache_idx = cluster_idx_now;
        file.walk_cache_cluster = target;
    }
    file.cur_cluster = target;
    const off_in_cluster: u32 = @intCast(file.offset % cluster_bytes);
    const sector_in_cluster = off_in_cluster / bps;
    const off_in_sector = off_in_cluster % bps;
    const lba = fs_fat_entry.cluster_to_lba(m, file.cur_cluster) + @as(u64, sector_in_cluster);
    const sec = fs_fat_bytes.sec_io();
    const err = fs_prim.read_sector(m, lba, sec);
    if (err != ok) {
        return err;
    }
    var take = bps - off_in_sector;
    if (take > remaining) {
        take = remaining;
    }
    fs_prim.byte_copy(buf, sec + off_in_sector, take);
    out_take.* = take;
    return ok;
}

/// Read one span, serving zeros past exFAT's ValidDataLength (spec sec
/// 7.4.5): the prefix below `valid_bytes` was written, everything from
/// there to `DataLength` was never initialised and must read as zero -- the
/// clusters behind it still hold whatever the previous tenant left, so
/// serving them raw would hand a caller another file's data. A FAT handle
/// has no such split -- `DIR_FileSize` IS the written length -- so it takes
/// the same path with the two bounds equal and never reaches the hole arm.
pub fn read_span(file: *File, buf: [*]u8, remaining: u32, out_take: *u32) u16 {
    const m = file.mount orelse return err_invalid_state;
    const valid: u64 = if (m.type == type_exfat) file.valid_bytes else file.size_bytes;
    if (file.offset >= valid) {
        @memset(buf[0..remaining], 0);
        out_take.* = remaining;
        return ok;
    }
    var want = remaining;
    const cap = valid - file.offset;
    if (want > cap) {
        want = @intCast(cap);
    }
    return read_one_chunk(file, buf, want, out_take);
}

/// Read bytes -- the guarded body of `ra8_fs_read`. Loops on
/// `read_span`, advancing the offset after each chunk; stops at
/// EOF or when `max_len` is met.
pub fn read_locked(file_opt: ?*File, buf_opt: ?[*]u8, max_len: u32, got_len_opt: ?*u32) u16 {
    const file = file_opt orelse return err_null_ptr;
    const buf = buf_opt orelse return err_null_ptr;
    const got_len = got_len_opt orelse return err_null_ptr;
    if (file.in_use == 0) {
        return err_invalid_state;
    }
    got_len.* = 0;
    if (file.offset >= file.size_bytes or max_len == 0) {
        return ok;
    }
    const left = file.size_bytes - file.offset;
    var remaining = max_len;
    if (max_len > left) {
        remaining = @intCast(left);
    }
    var produced: u32 = 0;
    while (remaining > 0) {
        var take: u32 = 0;
        const err = read_span(file, buf + produced, remaining, &take);
        if (err != ok) {
            return err;
        }
        produced += take;
        file.offset += take;
        remaining -= take;
    }
    got_len.* = produced;
    return ok;
}

/// Allocate one cluster and point it at EOC in one step: the primitive
/// every chain-growth caller uses, so a new cluster can never be left
/// dangling with no end-of-chain marker.
pub fn alloc_eoc_cluster(m: *const Mount, out_c: *u32) u16 {
    const err = fs_fat_core.alloc_cluster(m, out_c);
    if (err != ok) {
        return err;
    }
    return fs_fat_entry.fat_set(m, out_c.*, fs_fat_core.eoc_write(m));
}

/// Walk to cluster index `idx` from `start`, growing the chain as needed:
/// like `skip_clusters`, but extends the chain with fresh EOC
/// clusters when EOC is met before `idx` is reached. On failure the FAT may
/// already carry part of the extension.
pub fn walk_grow(m: *const Mount, start: u32, idx: u32, out_cluster: *u32) u16 {
    var cur = start;
    var i: u32 = 0;
    while (i < idx) : (i += 1) {
        var next: u32 = 0;
        var err = fs_fat_entry.fat_get(m, cur, &next);
        if (err != ok) {
            return err;
        }
        if (fs_prim.is_eoc(m, next)) {
            var newc: u32 = 0;
            err = alloc_eoc_cluster(m, &newc);
            if (err != ok) {
                return err;
            }
            err = fs_fat_entry.fat_set(m, cur, newc);
            if (err != ok) {
                return err;
            }
            next = newc;
        }
        cur = next;
    }
    out_cluster.* = cur;
    return ok;
}

/// One read-modify-write of a sector slice: read the sector, copy `put`
/// bytes in at `off_in_sector`, write it back. The neighbours on the sector
/// survive untouched.
pub fn write_into_sector(m: *const Mount, lba: u64, off_in_sector: u32, src: [*]const u8, put: u32) u16 {
    const sec = fs_fat_bytes.sec_io();
    const err = fs_prim.read_sector(m, lba, sec);
    if (err != ok) {
        return err;
    }
    fs_prim.byte_copy(sec + off_in_sector, src, put);
    return fs_prim.write_sector(m, lba, sec);
}

/// Forward waypoint carried across one write's grow-walks: without it every
/// sector of a long write re-walked the chain from the head, which is
/// O(K^2) FAT lookups over a K-cluster file -- the same quadratic as the
/// allocation scan and worth the same fix. One write's offset only ever
/// moves forward, so the waypoint is always at or behind the cluster being
/// written.
pub const WriteWay = struct {
    cluster: u32, // cluster the last walk reached
    index: u32, // chain index of `cluster`
};

/// Position the write cursor at chain index `idx`, growing as needed:
/// allocates the file's first cluster when it has none, then walks forward
/// from the waypoint -- not from the chain head -- extending the chain if
/// the walk runs off the end. The waypoint is advanced to wherever the walk
/// landed.
pub fn write_position(file: *File, way: *WriteWay, idx: u32, out_cluster: *u32) u16 {
    const m = file.mount orelse return err_invalid_state;
    if (file.first_cluster < first_data) {
        var first: u32 = 0;
        const aerr = alloc_eoc_cluster(m, &first);
        if (aerr != ok) {
            return aerr;
        }
        file.first_cluster = first;
        file.cur_cluster = first;
        way.cluster = first;
        way.index = idx;
    }
    // A write's offset only moves forward within one call, so `way.index`
    // is at or behind `idx` by construction; an underflow here would be a
    // caller bug, not a short file.
    if (idx < way.index) {
        return err_invalid_state;
    }
    var cur: u32 = 0;
    const werr = walk_grow(m, way.cluster, idx - way.index, &cur);
    if (werr != ok) {
        return werr;
    }
    way.cluster = cur;
    way.index = idx;
    out_cluster.* = cur;
    return ok;
}

/// Inner write loop: stream `len` bytes from `buf` into the file's chain.
/// Allocates the first cluster on demand, then walks/grows the chain as
/// needed and forwards each sector slice through `write_into_sector`.
/// A write may allocate or grow the chain, so the read waypoint cache is
/// dropped up front.
pub fn write_stream(file: *File, buf: [*]const u8, len: u32) u16 {
    const m = file.mount orelse return err_invalid_state;
    const cluster_bytes = fs_prim.cluster_bytes(m);
    const bps = fs_prim.bps(m);
    if (cluster_bytes == 0 or bps == 0) return err_invalid_state;
    var consumed: u32 = 0;
    file.walk_cache_cluster = 0;
    var way = WriteWay{ .cluster = file.first_cluster, .index = 0 };
    while (consumed < len) {
        const cluster_idx64 = file.offset / cluster_bytes;
        if (cluster_idx64 > std.math.maxInt(u32)) return err_invalid_size;
        const cluster_idx_now: u32 = @intCast(cluster_idx64);
        var cur: u32 = 0;
        var err = write_position(file, &way, cluster_idx_now, &cur);
        if (err != ok) {
            return err;
        }
        file.cur_cluster = cur;
        const off_in_cluster: u32 = @intCast(file.offset % cluster_bytes);
        const sector_in_cluster = off_in_cluster / bps;
        const off_in_sector = off_in_cluster % bps;
        const lba = fs_fat_entry.cluster_to_lba(m, file.cur_cluster) + @as(u64, sector_in_cluster);
        var put = bps - off_in_sector;
        if (put > len - consumed) {
            put = len - consumed;
        }
        err = write_into_sector(m, lba, off_in_sector, buf + consumed, put);
        if (err != ok) {
            return err;
        }
        consumed += put;
        file.offset += put;
        if (file.offset > file.size_bytes) {
            file.size_bytes = file.offset;
        }
    }
    return ok;
}

/// Write bytes -- the guarded body of `ra8_fs_write`. Forwards to
/// `write_stream`, then patches the on-disk dir entry with the
/// updated first-cluster and file size. exFAT handles stream through the
/// exFAT writer and flush their entry set instead; exFAT never reaches the
/// 4 GiB test below, because its branch has already returned.
pub fn write_locked(file_opt: ?*File, buf_opt: ?[*]const u8, len: u32) u16 {
    const file = file_opt orelse return err_null_ptr;
    const buf = buf_opt orelse return err_null_ptr;
    if (file.in_use == 0 or file.mode == mode_read) {
        return err_invalid_state;
    }
    if (len == 0) {
        return ok;
    }
    const m = file.mount orelse return err_invalid_state;
    if (m.type == type_exfat) {
        const xe = fs_exfat_stream.exfat_write_stream(file, buf, len);
        if (xe != ok) {
            return xe;
        }
        file.dirty = true;
        return fs_exfat_stream.exfat_flush_set(file);
    }
    // The FAT boundary of the 4 GiB cap: `DIR_FileSize` is 32-bit, so a
    // write that would push the file past 4 GiB - 1 cannot be recorded and
    // is refused whole -- truncating the count silently would corrupt the
    // entry on the next flush.
    if (file.offset > max_file_bytes or @as(u64, len) > max_file_bytes - file.offset) {
        return err_invalid_size;
    }
    var err = write_stream(file, buf, len);
    if (err != ok) {
        return err;
    }
    const dirsec = fs_fat_bytes.sec_walk();
    err = fs_prim.read_sector(m, file.dir_entry_lba, dirsec);
    if (err != ok) {
        return err;
    }
    const at: [*]u8 = dirsec + file.dir_entry_idx;
    fs_file.entry_set_cluster_size(at, file.first_cluster, @intCast(file.size_bytes));
    // The contents just changed, so the modification time has to move with
    // them. Doing it here as well as at close means a writer that is cut
    // off mid-stream still leaves an mtime describing what is actually on
    // the card, rather than whatever a PC wrote when it created the file.
    fs_time.fat_entry_stamp_write(at);
    // Same reason the archive attribute rides along: the file was modified,
    // which is exactly what the bit records.
    fs_file.fat_entry_apply_attr(at, attr_archive, 0);
    file.dirty = true;
    return fs_prim.write_sector(m, file.dir_entry_lba, dirsec);
}

/// Create a whole file -- the guarded body of `ra8_fs_write_file`. Drives
/// the *unlocked* open / write / close bodies: taking the library lock
/// again here would deadlock a non-recursive mutex. The public
/// `ra8_fs_write_file` is the wrapper that holds the lock across all three,
/// so the whole creation is one atomic operation rather than three. There
/// is no second, exFAT-only path: exFAT streams through the same three
/// calls now that `ra8_fs_open` accepts a writing mode on it -- two
/// implementations of one verb are two places for it to mean different
/// things.
/// Build a sibling 8.3 temporary filename in the same parent directory as `path`
/// (e.g. `dir/file.bin` -> `dir/~FWFS00.TMP`) for atomic replacement (RA8FW-2513).
fn build_temp_path(path: [*:0]const u8, attempt: u8, out: *[260]u8) ?[*:0]const u8 {
    const slice = std.mem.sliceTo(path, 0);
    var dir_len: usize = 0;
    for (slice, 0..) |ch, i| {
        if (ch == '/' or ch == '\\') dir_len = i + 1;
    }
    const suffix_len: usize = 11; // "~FWFS00.TMP"
    if (dir_len + suffix_len + 1 > out.len) return null;
    if (dir_len > 0) @memcpy(out[0..dir_len], slice[0..dir_len]);
    var suffix = "~FWFS00.TMP".*;
    suffix[5] = @intCast('0' + (attempt / 10));
    suffix[6] = @intCast('0' + (attempt % 10));
    @memcpy(out[dir_len .. dir_len + suffix_len], &suffix);
    out[dir_len + suffix_len] = 0;
    return @ptrCast(out[0 .. dir_len + suffix_len :0].ptr);
}

pub fn write_file_locked(handle: ?*Mount, path: ?[*:0]const u8, data: ?[*]const u8, len: u32) u16 {
    const m = handle orelse return err_null_ptr;
    const p = path orelse return err_null_ptr;
    const d = data orelse return err_null_ptr;
    if (m.in_use == 0) {
        return err_invalid_state;
    }

    // Check if the target already exists BEFORE opening in write mode so we do
    // not truncate and destroy existing data on ENOSPC or I/O failure (RA8FW-2513).
    var st: c.FsStat = .{};
    const serr = fs_stat.stat_locked(m, p, &st);
    if (serr == ok) {
        if (st.is_directory) {
            return err_invalid_arg;
        }
        if ((st.attr & attr_read_only) != 0) {
            return err_access_denied;
        }
        var tmp_buf: [260]u8 = undefined;
        var tmp_path: ?[*:0]const u8 = null;
        var attempt: u8 = 0;
        while (attempt < 16) : (attempt += 1) {
            const cand = build_temp_path(p, attempt, &tmp_buf) orelse break;
            var tmp_st: c.FsStat = .{};
            if (fs_stat.stat_locked(m, cand, &tmp_st) == err_not_found) {
                tmp_path = cand;
                break;
            }
        }
        if (tmp_path) |tp| {
            var tf: ?*File = null;
            const oe = fs_file.open_locked(m, tp, mode_write, &tf);
            if (oe != ok) {
                return oe;
            }
            const werr = write_locked(tf, d, len);
            const cerr = fs_file.close_locked(tf);
            if (werr != ok or cerr != ok) {
                _ = fs_fat_dir.unlink_locked(m, tp);
                return if (werr != ok) werr else cerr;
            }
            const uerr = fs_fat_dir.unlink_locked(m, p);
            if (uerr != ok) {
                _ = fs_fat_dir.unlink_locked(m, tp);
                return uerr;
            }
            const rerr = fs_fat_dir.rename_locked(m, tp, p);
            if (rerr != ok) {
                _ = fs_fat_dir.unlink_locked(m, tp);
                return rerr;
            }
            return ok;
        }
    } else if (serr != err_not_found) {
        return serr;
    }

    var f: ?*File = null;
    const e = fs_file.open_locked(m, p, mode_write, &f);
    if (e != ok) {
        return e;
    }
    const werr = write_locked(f, d, len);
    const cerr = fs_file.close_locked(f);
    if (werr != ok) {
        _ = fs_fat_dir.unlink_locked(m, p);
        return werr;
    }
    return cerr;
}

/// Move the cursor -- the guarded body of `ra8_fs_seek`. Clamps the
/// requested offset to the current file size; the driver does not implement
/// sparse files. No on-disk state is modified.
pub fn seek_locked(file_opt: ?*File, offset_bytes: u64) u16 {
    const file = file_opt orelse return err_null_ptr;
    if (file.in_use == 0) {
        return err_invalid_state;
    }
    var target = offset_bytes;
    if (target > file.size_bytes) {
        target = file.size_bytes;
    }
    file.offset = target;
    return ok;
}

/// Report the cursor -- the guarded body of `ra8_fs_tell`.
pub fn tell_locked(file_opt: ?*const File, out_offset_opt: ?*u64) u16 {
    const file = file_opt orelse return err_null_ptr;
    const out_offset = out_offset_opt orelse return err_null_ptr;
    if (file.in_use == 0) {
        return err_invalid_state;
    }
    out_offset.* = file.offset;
    return ok;
}

/// Report the size -- the guarded body of `ra8_fs_size`.
pub fn size_locked(file_opt: ?*const File, out_bytes_opt: ?*u64) u16 {
    const file = file_opt orelse return err_null_ptr;
    const out_bytes = out_bytes_opt orelse return err_null_ptr;
    if (file.in_use == 0) {
        return err_invalid_state;
    }
    out_bytes.* = file.size_bytes;
    return ok;
}

// Public entry points -- the lock brackets

pub fn ra8_fs_read(file: ?*File, buf: ?[*]u8, max_len: u32, got_len: ?*u32) u16 {
    fs_lock.lock_acquire();
    const err = read_locked(file, buf, max_len, got_len);
    fs_lock.lock_release();
    return err;
}

pub fn ra8_fs_write(file: ?*File, buf: ?[*]const u8, len: u32) u16 {
    fs_lock.lock_acquire();
    const err = write_locked(file, buf, len);
    fs_lock.lock_release();
    return err;
}

pub fn ra8_fs_write_file(handle: ?*Mount, path: ?[*:0]const u8, data: ?[*]const u8, len: u32) u16 {
    fs_lock.lock_acquire();
    const err = write_file_locked(handle, path, data, len);
    fs_lock.lock_release();
    return err;
}

pub fn ra8_fs_seek(file: ?*File, offset_bytes: u64) u16 {
    fs_lock.lock_acquire();
    const err = seek_locked(file, offset_bytes);
    fs_lock.lock_release();
    return err;
}

pub fn ra8_fs_tell(file: ?*const File, out_offset: ?*u64) u16 {
    fs_lock.lock_acquire();
    const err = tell_locked(file, out_offset);
    fs_lock.lock_release();
    return err;
}

pub fn ra8_fs_size(file: ?*const File, out_bytes: ?*u64) u16 {
    fs_lock.lock_acquire();
    const err = size_locked(file, out_bytes);
    fs_lock.lock_release();
    return err;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // Contract tests for the FAT file I/O port (`ra8_fs_fat_fileio.zig`):
    // the read path positions to the cluster covering the offset (resuming the
    // chain walk from the cached waypoint on a sequential read, re-walking from
    // the head after a backward seek), serves zeros past an exFAT file's
    // ValidDataLength, and reports short reads at EOF; the write path allocates
    // the first cluster on demand, grows the chain with its own forward
    // waypoint, patches the on-disk dir entry (cluster, size, mtime, archive
    // bit), and refuses a write that would cross the 4 GiB FAT ceiling or a
    // read-only handle before touching the volume.

    const fs = @import("root.zig");
    const fake = @import("fs_walker_fake.zig");
    const st = fs.fat_state;
    const fio = fs.fat_fileio;

    const fat32: c.FsType = c.ra8_fs_type_fat32;
    const exfat: c.FsType = c.ra8_fs_type_exfat;

    const ut_ok: u16 = c.ra8_ok;
    const ut_err_null_ptr: u16 = c.ra8_err_null_ptr;
    const ut_err_invalid_state: u16 = c.ra8_err_invalid_state;
    const ut_err_invalid_size: u16 = c.ra8_err_invalid_size;
    const err_no_mem: u16 = c.ra8_err_no_mem;

    const eoc32: u32 = c.cluster_eoc_write_fat32;
    const bps: u32 = 512;

    /// A file handle with the common fields set: open for writing, mounted,
    /// offset and size at zero, read waypoint cleared.
    fn file() *c.FsFile {
        const f = &st.file_slots[0];
        f.* = .{};
        f.in_use = 1;
        f.mode = c.ra8_fs_mode_write;
        f.mount = &fake.mount_store;
        return f;
    }

    fn readonly() *c.FsFile {
        const f = file();
        f.mode = c.ra8_fs_mode_read;
        return f;
    }

    /// Seed the I/O scratch sector with a rising byte pattern; an unhandled
    /// data-cluster LBA reads it back unchanged, which is what the read path
    /// asserts against.
    fn seedIO() void {
        for (fake.io_sector, 0..) |*b, i| b.* = @truncate(i * 7 + 3);
    }

    fn pattern(comptime n: usize) [n]u8 {
        return patternFrom(0, n);
    }

    fn patternFrom(comptime start: usize, comptime n: usize) [n]u8 {
        var buf: [n]u8 = undefined;
        for (&buf, 0..) |*b, i| b.* = @truncate((start + i) * 7 + 3);
        return buf;
    }

    fn fatMount() void {
        fake.reset(fat32);
        fake.mount_store.count_of_clusters = 28;
        // The fake's FAT32 geometry: first_data_lba 7, so cluster N lands on
        // LBA 7 + (N - 2); nothing serves those LBAs, so reads return the
        // scratch sector's standing contents and writes land on io_sector.
        seedIO();
    }

    test "skip_clusters walks n clusters and stops on EOC" {
        fatMount();
        fake.fat[2] = 3;
        fake.fat[3] = 4;
        fake.fat[4] = eoc32;
        var out: u32 = 0;
        try std.testing.expectEqual(ut_ok, fio.skip_clusters(fake.mount(), 2, 2, &out));
        try std.testing.expectEqual(@as(u32, 4), out);
        out = 0;
        try std.testing.expectEqual(ut_err_invalid_state, fio.skip_clusters(fake.mount(), 2, 5, &out));
        try std.testing.expectEqual(@as(u32, 4), out);
    }

    test "read_one_chunk serves the sector slice at the offset" {
        fatMount();
        const f = file();
        f.first_cluster = 2;
        f.no_fat_chain = 0;
        var take: u32 = 0;
        var buf: [16]u8 = @splat(0xAA);
        try std.testing.expectEqual(ut_ok, fio.read_one_chunk(f, &buf, 16, &take));
        try std.testing.expectEqual(@as(u32, 16), take);
        try std.testing.expectEqualSlices(u8, &pattern(16), &buf);
        try std.testing.expectEqual(@as(u32, 2), f.cur_cluster);
        // The waypoint cache is set: cluster index 0 -> cluster 2.
        try std.testing.expectEqual(@as(u32, 0), f.walk_cache_idx);
        try std.testing.expectEqual(@as(u32, 2), f.walk_cache_cluster);
    }

    test "read resumes from the waypoint cache on a sequential read" {
        fatMount();
        fake.fat[2] = 3;
        fake.fat[3] = eoc32;
        const f = file();
        f.first_cluster = 2;
        f.offset = bps; // cluster index 1
        f.walk_cache_cluster = 2;
        f.walk_cache_idx = 0;
        var take: u32 = 0;
        var buf: [4]u8 = @splat(0);
        try std.testing.expectEqual(ut_ok, fio.read_one_chunk(f, &buf, 4, &take));
        // One hop from the cache, not a re-walk from the head.
        try std.testing.expectEqual(@as(u32, 3), f.cur_cluster);
        try std.testing.expectEqual(@as(u32, 1), f.walk_cache_idx);
        try std.testing.expectEqual(@as(u32, 3), f.walk_cache_cluster);
    }

    test "a backward seek re-walks from the chain head" {
        fatMount();
        fake.fat[2] = 3;
        fake.fat[3] = eoc32;
        const f = file();
        f.first_cluster = 2;
        f.offset = 4; // cluster index 0, behind the cache
        f.walk_cache_cluster = 3;
        f.walk_cache_idx = 1;
        var take: u32 = 0;
        var buf: [4]u8 = @splat(0);
        try std.testing.expectEqual(ut_ok, fio.read_one_chunk(f, &buf, 4, &take));
        try std.testing.expectEqual(@as(u32, 2), f.cur_cluster);
    }

    test "exFAT reads serve zeros past ValidDataLength" {
        fake.reset(exfat);
        seedIO();
        const f = file();
        f.no_fat_chain = 1;
        f.first_cluster = 6; // LBA 5: served by no fixture
        f.size_bytes = 20;
        f.valid_bytes = 10;
        var take: u32 = 0;
        var buf: [5]u8 = @splat(0xFF);
        // In the hole: offset 10 >= valid 10, zeros only.
        f.offset = 10;
        try std.testing.expectEqual(ut_ok, fio.read_span(f, &buf, 4, &take));
        try std.testing.expectEqual(@as(u32, 4), take);
        try std.testing.expectEqualSlices(u8, &@as([4]u8, @splat(0)), buf[0..4]);
        // Crossing out of the prefix: the span is clipped to valid - offset.
        f.offset = 5;
        try std.testing.expectEqual(ut_ok, fio.read_span(f, &buf, 10, &take));
        try std.testing.expectEqual(@as(u32, 5), take);
        try std.testing.expectEqualSlices(u8, &patternFrom(5, 5), &buf);
    }

    test "a FAT handle has no hole: its size is its valid length" {
        fatMount();
        const f = file();
        f.first_cluster = 2;
        f.size_bytes = 8;
        var take: u32 = 0;
        var buf: [8]u8 = @splat(0);
        try std.testing.expectEqual(ut_ok, fio.read_span(f, &buf, 8, &take));
        try std.testing.expectEqual(@as(u32, 8), take);
        try std.testing.expectEqualSlices(u8, &pattern(8), &buf);
    }

    test "ra8_fs_read guards and short reads" {
        fatMount();
        const f = file();
        f.first_cluster = 2;
        f.size_bytes = 8;
        var got: u32 = 7;
        var buf: [16]u8 = @splat(0);
        try std.testing.expectEqual(ut_err_null_ptr, fio.ra8_fs_read(null, &buf, 8, &got));
        try std.testing.expectEqual(ut_err_null_ptr, fio.ra8_fs_read(f, null, 8, &got));
        f.in_use = 0;
        try std.testing.expectEqual(ut_err_invalid_state, fio.ra8_fs_read(f, &buf, 8, &got));
        f.in_use = 1;
        // Past EOF: nothing, no error.
        f.offset = 8;
        try std.testing.expectEqual(ut_ok, fio.ra8_fs_read(f, &buf, 8, &got));
        try std.testing.expectEqual(@as(u32, 0), got);
        // Short read at EOF: max_len clipped to what is left.
        f.offset = 4;
        try std.testing.expectEqual(ut_ok, fio.ra8_fs_read(f, &buf, 100, &got));
        try std.testing.expectEqual(@as(u32, 4), got);
        try std.testing.expectEqual(@as(u64, 8), f.offset);
        try std.testing.expectEqualSlices(u8, &patternFrom(4, 4), buf[0..4]);
    }

    test "alloc_eoc_cluster marks the new cluster EOC" {
        fatMount();
        var out: u32 = 0;
        try std.testing.expectEqual(ut_ok, fio.alloc_eoc_cluster(fake.mount(), &out));
        try std.testing.expectEqual(@as(u32, 2), out);
        try std.testing.expectEqual(eoc32, fake.fat[2]);
    }

    test "walk_grow extends a chain that ends early" {
        fatMount();
        fake.fat[2] = eoc32;
        var out: u32 = 0;
        try std.testing.expectEqual(ut_ok, fio.walk_grow(fake.mount(), 2, 2, &out));
        try std.testing.expectEqual(@as(u32, 4), out);
        try std.testing.expectEqual(@as(u32, 3), fake.fat[2]);
        try std.testing.expectEqual(@as(u32, 4), fake.fat[3]);
        try std.testing.expectEqual(eoc32, fake.fat[4]);
    }

    test "write_into_sector is a read-modify-write" {
        fatMount();
        fake.io_sector[9] = 0x5A;
        fake.io_sector[13] = 0x5A;
        var src = [3]u8{ 'X', 'Y', 'Z' };
        try std.testing.expectEqual(ut_ok, fio.write_into_sector(fake.mount(), 7, 10, &src, 3));
        try std.testing.expectEqual(@as(u8, 0x5A), fake.io_sector[9]);
        try std.testing.expectEqualSlices(u8, &src, fake.io_sector[10..13]);
        try std.testing.expectEqual(@as(u8, 0x5A), fake.io_sector[13]);
        try std.testing.expectEqual(@as(u64, 7), fake.sector_written.?);
    }

    test "write_position allocates the first cluster on demand" {
        fatMount();
        const f = file();
        var way = fio.WriteWay{ .cluster = 0, .index = 0 };
        var out: u32 = 0;
        try std.testing.expectEqual(ut_ok, fio.write_position(f, &way, 0, &out));
        try std.testing.expectEqual(@as(u32, 2), out);
        try std.testing.expectEqual(@as(u32, 2), f.first_cluster);
        try std.testing.expectEqual(@as(u32, 2), f.cur_cluster);
        try std.testing.expectEqual(eoc32, fake.fat[2]);
        // Advance to index 1, then verify a cursor behind the waypoint is refused.
        try std.testing.expectEqual(ut_ok, fio.write_position(f, &way, 1, &out));
        try std.testing.expectEqual(ut_err_invalid_state, fio.write_position(f, &way, 0, &out));
    }

    test "write_stream grows the chain and advances the size" {
        fatMount();
        const f = file();
        var data: [1000]u8 = undefined;
        for (&data, 0..) |*b, i| b.* = @truncate(i * 5 + 1);
        try std.testing.expectEqual(ut_ok, fio.write_stream(f, &data, 1000));
        try std.testing.expectEqual(@as(u64, 1000), f.size_bytes);
        try std.testing.expectEqual(@as(u64, 1000), f.offset);
        try std.testing.expectEqual(@as(u32, 3), fake.fat[2]);
        try std.testing.expectEqual(eoc32, fake.fat[3]);
        // The second sector's slice is the last thing written to io_sector.
        try std.testing.expectEqualSlices(u8, data[512..1000], fake.io_sector[0..488]);
        // The read waypoint cache was dropped: a write may grow the chain.
        try std.testing.expectEqual(@as(u32, 0), f.walk_cache_cluster);
    }

    test "ra8_fs_write patches the dir entry and stamps the change" {
        fatMount();
        const f = file();
        f.first_cluster = 0;
        f.dir_entry_lba = fake.dir_lba;
        f.dir_entry_idx = 0;
        var data: [600]u8 = @splat(0x42);
        try std.testing.expectEqual(ut_ok, fio.ra8_fs_write(f, &data, 600));
        try std.testing.expect(f.dirty);
        // dir_entry_lba 4 is served from the dir fixture: the patched entry
        // names the first cluster and the new size, and carries the archive bit.
        try std.testing.expectEqual(@as(u32, 2), @as(u32, fake.sector[26]) | (@as(u32, fake.sector[27]) << 8));
        try std.testing.expectEqual(@as(u32, 600), std.mem.readInt(u32, fake.sector[28..32], .little));
        try std.testing.expectEqual(@as(u8, 0x20), fake.sector[11] & 0x20);
    }

    test "ra8_fs_write refuses read-only, null and oversized writes" {
        fatMount();
        const f = readonly();
        var data: [4]u8 = @splat(0);
        try std.testing.expectEqual(ut_err_invalid_state, fio.ra8_fs_write(f, &data, 4));
        try std.testing.expectEqual(ut_err_null_ptr, fio.ra8_fs_write(f, null, 4));
        try std.testing.expect(fake.sector_written == null);
        f.mode = c.ra8_fs_mode_write;
        try std.testing.expectEqual(ut_ok, fio.ra8_fs_write(f, &data, 0));
        // A write that would push past 4 GiB - 1 cannot be recorded: refused
        // whole, nothing on disk.
        f.offset = 1;
        f.size_bytes = 1;
        try std.testing.expectEqual(ut_err_invalid_size, fio.ra8_fs_write(f, &data, 0xFFFF_FFFF));
        try std.testing.expect(fake.sector_written == null);
    }

    test "write_file guards a null or unmounted handle" {
        fatMount();
        var data: [4]u8 = @splat(0);
        try std.testing.expectEqual(ut_err_null_ptr, fio.ra8_fs_write_file(null, "/", &data, 4));
        try std.testing.expectEqual(ut_err_null_ptr, fio.ra8_fs_write_file(&fake.mount_store, null, &data, 4));
        try std.testing.expectEqual(ut_err_null_ptr, fio.ra8_fs_write_file(&fake.mount_store, "/", null, 4));
        fake.mount_store.in_use = 0;
        try std.testing.expectEqual(ut_err_invalid_state, fio.ra8_fs_write_file(&fake.mount_store, "/", &data, 4));
    }

    test "seek clamps to the size; tell and size report the cursor" {
        fatMount();
        const f = file();
        f.size_bytes = 100;
        try std.testing.expectEqual(ut_ok, fio.ra8_fs_seek(f, 150));
        try std.testing.expectEqual(@as(u64, 100), f.offset);
        try std.testing.expectEqual(ut_ok, fio.ra8_fs_seek(f, 42));
        var out: u64 = 0;
        try std.testing.expectEqual(ut_ok, fio.ra8_fs_tell(f, &out));
        try std.testing.expectEqual(@as(u64, 42), out);
        try std.testing.expectEqual(ut_ok, fio.ra8_fs_size(f, &out));
        try std.testing.expectEqual(@as(u64, 100), out);
        // Guards: nulls and a closed handle.
        try std.testing.expectEqual(ut_err_null_ptr, fio.ra8_fs_seek(null, 1));
        try std.testing.expectEqual(ut_err_null_ptr, fio.ra8_fs_tell(f, null));
        try std.testing.expectEqual(ut_err_null_ptr, fio.ra8_fs_size(f, null));
        f.in_use = 0;
        try std.testing.expectEqual(ut_err_invalid_state, fio.ra8_fs_seek(f, 1));
        try std.testing.expectEqual(ut_err_invalid_state, fio.ra8_fs_tell(f, &out));
        try std.testing.expectEqual(ut_err_invalid_state, fio.ra8_fs_size(f, &out));
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }

    test "fat_fileio & trunc hardening: null mount, zero geometry, runaway skip, and truncate bounds" {
        fatMount();
        const f = file();
        f.mount = null;
        var buf: [8]u8 = @splat(0);
        var got: u32 = 0;
        try std.testing.expectEqual(ut_err_invalid_state, fio.read_span(f, &buf, 4, &got));
        try std.testing.expectEqual(ut_err_invalid_state, fio.write_locked(f, &buf, 4));
        try std.testing.expectEqual(ut_err_invalid_state, fs.trunc.truncate_locked(f, 0));

        // Zero bps/cluster_bytes guarded against div-by-zero in read, write, and trunc.
        f.mount = &fake.mount_store;
        fake.mount_store.bytes_per_sector = 0;
        try std.testing.expectEqual(ut_err_invalid_state, fio.read_one_chunk(f, &buf, 4, &got));
        try std.testing.expectEqual(ut_err_invalid_state, fio.write_stream(f, &buf, 4));
        try std.testing.expectEqual(c.ra8_err_protocol_error, fs.trunc.trunc_zero_span(&fake.mount_store, 2, 0, 16));
        try std.testing.expectEqual(c.ra8_err_protocol_error, fs.trunc.fat_trunc(f, 16));

        // skip_clusters bounds n against count_of_clusters.
        fake.mount_store.bytes_per_sector = bps;
        var skipped: u32 = 0;
        try std.testing.expectEqual(ut_err_invalid_state, fio.skip_clusters(&fake.mount_store, 2, fake.mount_store.count_of_clusters + 1, &skipped));

        // exfat_shrink_chain_tail rejects new_nclus == 0 without underflowing new_nclus - 1.
        try std.testing.expectEqual(c.ra8_err_protocol_error, fs.trunc.exfat_shrink_chain_tail(f, 0, 512));

        // fat_trunc_grow rejects corrupt >4GiB existing size_bytes before @intCast.
        f.size_bytes = @as(u64, std.math.maxInt(u32)) + 10;
        try std.testing.expectEqual(ut_err_invalid_size, fs.trunc.fat_trunc_grow(f, 100, 512));
    }
};
