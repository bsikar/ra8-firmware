//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exFAT write-side primitives: the allocation bitmap (locate, probe, scan,
//! mark) and the File + Stream + Name entry-set factory.
//!
//! The pairing is the write side's mirror
//! of the read module: before any exFAT write can place a byte it needs two
//! things, somewhere to put it and something to name it. The bitmap half finds
//! free clusters against the volume's allocation bitmap; the set half builds
//! the typed entry triple, checksums it and writes it into directory space.
//! The streaming engine that drives both stays in sibling modules,
//! called via direct Zig module imports.
//!
//! The checksum is exFAT's rotate-right-then-add 16-bit fold. It serves both
//! the directory SetChecksum and the name hash, and the name hash folds the
//! UP-CASED name one little-endian byte at a time: an ASCII-only up-case rule
//! would store a hash no compliant reader recomputes for any name outside
//! ASCII, so a host could list a file and then not find it.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_alloc = @import("ra8_fs_alloc.zig");
const fs_exfat_read = @import("ra8_fs_exfat_read.zig");
const fs_exfat_stream = @import("ra8_fs_exfat_stream.zig");
const fs_fat_bytes = @import("ra8_fs_fat_bytes.zig");
const fs_fat_entry = @import("ra8_fs_fat_entry.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");
const fs_time = @import("ra8_fs_time.zig");
const upcase = @import("ra8_fs_upcase.zig");

const Mount = c.FsMount;
pub const ok: u16 = c.ra8_ok;

const entry_bytes: usize = @intCast(c.exfat_entry_bytes);
const name_per_entry: u32 = @intCast(c.exfat_name_per_entry);
const name_off: usize = @intCast(c.exfat_name_off);
const scan_limit: u32 = @intCast(c.exfat_scan_limit);
const csum_hi_bit: u16 = @intCast(c.exfat_csum_hi_bit);
const off_file_secnt: usize = @intCast(c.exfat_off_file_secnt);
const off_file_csum: usize = @intCast(c.exfat_off_file_csum);
const off_file_attr: usize = @intCast(c.exfat_off_file_attr);
const off_strm_hash: usize = @intCast(c.exfat_off_strm_hash);
const strm_off_flags: usize = @intCast(c.exfat_strm_off_flags);
const strm_off_nlen: usize = @intCast(c.exfat_strm_off_nlen);
const strm_off_clus: usize = @intCast(c.exfat_strm_off_clus);
const strm_off_dlen: usize = @intCast(c.exfat_strm_off_dlen);
const entry_eod: u8 = @intCast(c.exfat_entry_eod);
const entry_bitmap: u8 = @intCast(c.exfat_entry_bitmap);
const entry_file: u8 = @intCast(c.exfat_entry_file);
const entry_stream: u8 = @intCast(c.exfat_entry_stream);
const entry_name: u8 = @intCast(c.exfat_entry_name);
const secflag_poss: u8 = @intCast(c.exfat_secflag_poss);
const attr_archive: u16 = @intCast(c.exfat_attr_archive);
const bit_mask: u32 = @intCast(c.exfat_bit_mask);
const bit_shift: u5 = @intCast(c.exfat_bit_shift);
const inuse_bit: u8 = @intCast(c.exfat_inuse_bit);
const max_set_bytes: usize = @intCast(c.exfat_max_set_bytes);
const dir_grow_max: u32 = @intCast(c.exfat_dir_grow_max);
const first_data: u32 = @intCast(c.cluster_first_data);
const utf_byte_mask: u16 = @intCast(c.utf_byte_mask);
const utf_byte_shift: u5 = @intCast(c.utf_byte_shift);

const err_not_found: u16 = c.ra8_err_not_found;
const err_no_mem: u16 = c.ra8_err_no_mem;

/// One step of exFAT's rotate-right-then-add 16-bit checksum.
fn csumAdd(cs: u16, b: u8) u16 {
    const hi: u16 = if ((cs & 1) != 0) csum_hi_bit else 0;
    return hi +% (cs >> 1) +% @as(u16, b);
}

/// The name hash lives in its own unit now (RA8FW-1115); aliased back so
/// the write side keeps its API.
pub const exfat_name_hash = @import("ra8_fs_exfat_hash.zig").exfat_name_hash;

/// SetChecksum over `bytes` of an entry set, skipping the two checksum bytes
/// themselves.
pub fn exfat_set_checksum(set: [*]const u8, bytes: u32) u16 {
    var cs: u16 = 0;
    var i: u32 = 0;
    while (i < bytes) : (i += 1) {
        if (i == off_file_csum or i == off_file_csum + 1) {
            continue;
        }
        cs = csumAdd(cs, set[i]);
    }
    return cs;
}

/// Locate the allocation bitmap: the one exFAT scan that is not
/// parameterised by a directory, because the bitmap entry lives in the ROOT
/// directory by definition.
pub fn exfat_find_bitmap(m: ?*const Mount, out_clus: ?*u32, out_len: ?*u32) u16 {
    const mount_ptr = m orelse return c.ra8_err_null_ptr;
    const clus_out = out_clus orelse return c.ra8_err_null_ptr;
    const len_out = out_len orelse return c.ra8_err_null_ptr;
    var root: c.ExfatDir = .{};
    fs_exfat_read.exfat_dir_root(mount_ptr, &root);
    var cur: c.ExfatCursor = .{};
    fs_exfat_read.exfat_cursor_init(&root, &cur);
    var e: [entry_bytes]u8 = @splat(0);
    while (cur.scanned < scan_limit) {
        const r: u16 = fs_exfat_read.exfat_next_entry(mount_ptr, &cur, &e);
        if (r != ok) {
            return r;
        }
        if (e[0] == entry_eod) {
            return err_not_found;
        }
        if (e[0] == entry_bitmap) {
            const bclus = fs_prim.rd32(e[strm_off_clus..].ptr);
            if (bclus < first_data or (bclus - first_data) >= mount_ptr.count_of_clusters) return c.ra8_err_protocol_error;
            clus_out.* = bclus;
            len_out.* = fs_prim.rd32(e[strm_off_dlen..].ptr);
            return ok;
        }
    }
    return err_not_found; // 65536 entries required
}

/// Scan a window of the allocation bitmap for a contiguous free run of
/// `need` clusters, loading each bitmap sector once.
fn bitmapWindow(m: *const Mount, bmp_lba: u64, from: u32, need: u32, out_clus: *u32) u16 {
    if (need == 0) return c.ra8_err_invalid_arg;
    var run: u32 = 0;
    var start: u32 = 0;
    var loaded: u64 = std.math.maxInt(u64);
    const bps = fs_prim.bps(m);
    if (bps == 0) return c.ra8_err_invalid_state;
    const sec: [*]u8 = fs_fat_bytes.sec_io();
    var idx: u32 = from;
    while (idx < m.count_of_clusters) : (idx += 1) {
        const lba = bmp_lba + (@as(u64, idx >> bit_shift) / bps);
        if (lba != loaded) {
            const e = fs_prim.read_sector(m, lba, sec);
            if (e != ok) {
                return e;
            }
            loaded = lba;
        }
        const byte = (idx >> bit_shift) % bps;
        const bit: u5 = @intCast(idx & bit_mask);
        if (((@as(u32, sec[byte]) >> bit) & 1) != 0) {
            run = 0;
            continue;
        }
        if (run == 0) {
            start = idx;
        }
        run += 1;
        if (run >= need) {
            out_clus.* = start + first_data;
            return ok;
        }
    }
    return err_no_mem;
}

/// Hinted pass, then a full rescan from cluster index 0.
pub fn exfat_bitmap_scan(m: ?*const Mount, bmp_lba: u64, need: u32, out_clus: ?*u32) u16 {
    const mount_ptr = m orelse return c.ra8_err_null_ptr;
    const clus_out = out_clus orelse return c.ra8_err_null_ptr;
    if (need == 0) return c.ra8_err_invalid_arg;
    const hint = fs_alloc.alloc_hint_get(mount_ptr);
    var from: u32 = 0;
    if (hint > first_data) {
        from = hint - first_data;
    }
    if (from >= mount_ptr.count_of_clusters) {
        from = 0;
    }
    const e = bitmapWindow(mount_ptr, bmp_lba, from, need, clus_out);
    if (e != err_no_mem) {
        return e;
    }
    if (from == 0) {
        return e;
    }
    return bitmapWindow(mount_ptr, bmp_lba, 0, need, clus_out);
}

/// Keep one bitmap sector resident: write the previous one back, read the new
/// one. `loaded` starts at its max value, which never names a real LBA.
pub fn exfat_bmp_switch(m: ?*const Mount, lba: u64, loaded: *u64, sec: [*]u8) u16 {
    const mount_ptr = m orelse return c.ra8_err_null_ptr;
    if (lba == loaded.*) {
        return ok;
    }
    if (loaded.* != std.math.maxInt(u64)) {
        const we = fs_prim.write_sector(mount_ptr, loaded.*, sec);
        if (we != ok) {
            return we;
        }
    }
    const e = fs_prim.read_sector(mount_ptr, lba, sec);
    if (e != ok) {
        return e;
    }
    loaded.* = lba;
    return ok;
}

/// Mark `count` clusters allocated in the bitmap, one read-modify-write per
/// sector touched, with a single write-back at the end.
pub fn exfat_bitmap_mark(m: ?*const Mount, bmp_lba: u64, clus: u32, count: u32) u16 {
    if (count == 0) return ok;
    const mount_ptr = m orelse return c.ra8_err_null_ptr;
    const bps = fs_prim.bps(mount_ptr);
    if (bps == 0 or clus < first_data) return c.ra8_err_protocol_error;
    const start_idx = clus - first_data;
    if (start_idx >= mount_ptr.count_of_clusters or count > mount_ptr.count_of_clusters - start_idx) return c.ra8_err_protocol_error;
    var loaded: u64 = std.math.maxInt(u64);
    const sec: [*]u8 = fs_fat_bytes.sec_io();
    var k: u32 = 0;
    while (k < count) : (k += 1) {
        const idx = start_idx + k;
        const lba = bmp_lba + (@as(u64, idx >> bit_shift) / bps);
        const byte = (idx >> bit_shift) % bps;
        const bit: u5 = @intCast(idx & bit_mask);
        const e = exfat_bmp_switch(mount_ptr, lba, &loaded, sec);
        if (e != ok) return e;
        sec[byte] |= (@as(u8, 1) << @as(u3, @truncate(bit)));
    }
    return fs_prim.write_sector(mount_ptr, loaded, sec);
}

/// One sector read, one bit: is cluster `clus` free?
pub fn exfat_bitmap_test(m: ?*const Mount, bmp_lba: u64, clus: u32, out_free: ?*u8) u16 {
    const mount_ptr = m orelse return c.ra8_err_null_ptr;
    const free_out = out_free orelse return c.ra8_err_null_ptr;
    const bps = fs_prim.bps(mount_ptr);
    if (bps == 0 or clus < first_data or (clus - first_data) >= mount_ptr.count_of_clusters) return c.ra8_err_protocol_error;
    const idx = clus - first_data;
    const lba = bmp_lba + (@as(u64, idx >> bit_shift) / bps);
    const byte = (idx >> bit_shift) % bps;
    const bit: u5 = @intCast(idx & bit_mask);

    const sec: [*]u8 = fs_fat_bytes.sec_io();
    const e = fs_prim.read_sector(mount_ptr, lba, sec);
    if (e != ok) {
        return e;
    }
    const busy = ((@as(u32, sec[byte]) >> bit) & 1) != 0;
    free_out.* = if (busy) 0 else 1;
    return ok;
}

/// Read one 32-byte directory entry by index within a cluster.
fn readEntry(m: *const Mount, cluster: u32, idx: u32, out: *[entry_bytes]u8) u16 {
    const bps = fs_prim.bps(m);
    if (bps < entry_bytes) return c.ra8_err_invalid_state;
    const byte_off = @as(u64, idx) * entry_bytes;
    const lba = fs_fat_entry.cluster_to_lba(m, cluster) + (byte_off / bps);
    const sec: [*]u8 = fs_fat_bytes.sec_io();
    const e = fs_prim.read_sector(m, lba, sec);
    if (e != ok) {
        return e;
    }
    const off: usize = @intCast(byte_off % bps);
    if (off + entry_bytes > bps) return c.ra8_err_protocol_error;
    @memcpy(out, sec[off .. off + entry_bytes]);
    return ok;
}

/// True when a directory entry slot is free: the end-of-directory marker, or
/// bit 7 clear. exFAT marks an in-use entry with bit 7 set.
fn slotFree(type_byte: u8) bool {
    if (type_byte == entry_eod) {
        return true;
    }
    return (type_byte & inuse_bit) == 0;
}

/// Scan one directory cluster for `need` consecutive free entries. A set is
/// never split across two clusters.
fn spaceInCluster(m: *const Mount, cluster: u32, need: u32, out_idx: *u32) u16 {
    const per_cluster = fs_prim.cluster_bytes(m) / @as(u32, @intCast(entry_bytes));
    if (per_cluster == 0) return c.ra8_err_invalid_state;
    var run: u32 = 0;
    var i: u32 = 0;
    while (i < per_cluster) : (i += 1) {
        var e: [entry_bytes]u8 = @splat(0);
        const r = readEntry(m, cluster, i, &e);
        if (r != ok) {
            return r;
        }
        if (!slotFree(e[0])) {
            run = 0;
            continue;
        }
        if (run == 0) {
            out_idx.* = i;
        }
        run += 1;
        if (run >= need) {
            return ok;
        }
    }
    return err_no_mem;
}

/// Scan a directory's existing clusters for `need` consecutive free slots.
/// Reports no_mem when the CURRENT run has no room; growing the directory is
/// the caller's job. Bounded by the entry scan limit.
fn scanDirSpace(m: *const Mount, dir: *const c.ExfatDir, need: u32, out_clus: *u32, out_idx: *u32) u16 {
    var cluster = dir.cluster;
    var guard: u32 = 0;
    while (guard < scan_limit) : (guard += 1) {
        const r = spaceInCluster(m, cluster, need, out_idx);
        if (r == ok) {
            out_clus.* = cluster;
            return ok;
        }
        if (r != err_no_mem) {
            return r;
        }
        var next: u32 = 0;
        const fe = fs_exfat_read.exfat_step_cluster(m, cluster, dir.contig_end, &next);
        if (fe == err_not_found) {
            return err_no_mem; // the current run is exhausted -- the caller grows
        }
        if (fe != ok) {
            return fe;
        }
        cluster = next;
    }
    return err_no_mem; // 65536 directory clusters required
}

/// Find `need` consecutive free entry slots for a directory set, growing the
/// directory up to the one-grow bound when the current run has no room. A
/// mutable copy of `dir` is walked because growing advances `contig_end` (and
/// drops it to 0 when the run converts to a FAT chain), so the rescan reaches
/// the cluster the grow just appended.
pub fn exfat_find_dir_space(m: ?*const Mount, dir: ?*const c.ExfatDir, need: u32, out_clus: ?*u32, out_idx: ?*u32) u16 {
    const mount_ptr = m orelse return c.ra8_err_null_ptr;
    const dir_ptr = dir orelse return c.ra8_err_null_ptr;
    const clus_out = out_clus orelse return c.ra8_err_null_ptr;
    const idx_out = out_idx orelse return c.ra8_err_null_ptr;
    if (need == 0) return c.ra8_err_invalid_arg;
    var work = dir_ptr.*;
    var grow: u32 = 0;
    while (grow <= dir_grow_max) : (grow += 1) {
        const e = scanDirSpace(mount_ptr, &work, need, clus_out, idx_out);
        if (e != err_no_mem) {
            return e; // found a run, or a hard read error
        }
        if (grow == dir_grow_max) {
            break; // one grow already yields more than any set needs; stop
        }
        const ge = fs_exfat_stream.exfat_grow_dir(mount_ptr, &work);
        if (ge != ok) {
            return ge; // the volume, not the directory, is out of room
        }
    }
    return err_no_mem;
}

/// Build a zero-length File + Stream + Name entry set: FirstCluster 0,
/// DataLength 0, ValidDataLength 0, GeneralSecondaryFlags = AllocationPossible
/// with NoFatChain CLEAR. That is what exFAT spec sec 7.4.4 requires of an
/// empty file, and the first flush after a byte lands rewrites the three
/// fields and sets NoFatChain if the run is still contiguous. Returns the
/// total byte length of the built set.
fn buildSet(set: *[max_set_bytes]u8, name: [*]const u16, nlen: u32) u32 {
    const name_entries = (nlen + name_per_entry - 1) / name_per_entry;
    const sec_count = 1 + name_entries;
    const total = (1 + sec_count) * @as(u32, @intCast(entry_bytes));
    @memset(set[0..total], 0);
    set[0] = entry_file;
    set[off_file_secnt] = @truncate(sec_count);
    fs_prim.wr16(set[off_file_attr..].ptr, attr_archive);
    // exFAT's stamps are zero-is-illegal like FAT's -- month and day are
    // 1-based -- plus the 10 ms increments and the UtcOffset bytes. Stamped
    // before the SetChecksum below, which covers these bytes.
    fs_time.exfat_file_stamp_create(set);
    const strm = set[entry_bytes..];
    strm[0] = entry_stream;
    strm[strm_off_flags] = secflag_poss;
    strm[strm_off_nlen] = @truncate(nlen);
    fs_prim.wr16(strm[off_strm_hash..].ptr, exfat_name_hash(name, nlen));
    var n: u32 = 0;
    while (n < name_entries) : (n += 1) {
        const ne = set[(2 + n) * entry_bytes ..];
        ne[0] = entry_name;
        var ch: u32 = 0;
        while (ch < name_per_entry) : (ch += 1) {
            const pos = (n * name_per_entry) + ch;
            if (pos < nlen) {
                // A whole UTF-16 unit, not the low byte of one: one unit per
                // INPUT BYTE turned every multi-byte character into that many
                // garbage characters and made NameLength count bytes where
                // the format counts units.
                fs_prim.wr16(ne[name_off + ch * 2 ..].ptr, name[pos]);
            }
        }
    }
    fs_prim.wr16(set[off_file_csum..].ptr, exfat_set_checksum(set, total));
    return total;
}

/// Write `bytes` of an entry set into a directory, entry by entry, one
/// read-modify-write per 32-byte slot.
pub fn exfat_write_dir_set(m: ?*const Mount, cluster: u32, idx: u32, set: [*]const u8, bytes: u32) u16 {
    const mount_ptr = m orelse return c.ra8_err_null_ptr;
    const bps = fs_prim.bps(mount_ptr);
    if (bps < entry_bytes) return c.ra8_err_invalid_state;
    const count = bytes / @as(u32, @intCast(entry_bytes));
    var k: u32 = 0;
    while (k < count) : (k += 1) {
        const byte_off = (@as(u64, idx) + @as(u64, k)) * entry_bytes;
        const lba = fs_fat_entry.cluster_to_lba(mount_ptr, cluster) + (byte_off / bps);
        const sec: [*]u8 = fs_fat_bytes.sec_io();
        var e = fs_prim.read_sector(mount_ptr, lba, sec);
        if (e != ok) {
            return e;
        }
        const off: usize = @intCast(byte_off % bps);
        if (off + entry_bytes > bps) return c.ra8_err_protocol_error;
        const src: [*]const u8 = set + @as(usize, k) * entry_bytes;
        @memcpy(sec[off .. off + entry_bytes], src[0..entry_bytes]);
        e = fs_prim.write_sector(mount_ptr, lba, sec);
        if (e != ok) {
            return e;
        }
    }
    return ok;
}

/// One directory-slot scan, one set write: the whole link step.
pub fn exfat_link(m: ?*const Mount, dir: ?*const c.ExfatDir, name: [*]const u16, nlen: u32, out_head: ?*c.ExfatSetPos, out_count: ?*u32) u16 {
    const mount_ptr = m orelse return c.ra8_err_null_ptr;
    const dir_ptr = dir orelse return c.ra8_err_null_ptr;
    const head_out = out_head orelse return c.ra8_err_null_ptr;
    const count_out = out_count orelse return c.ra8_err_null_ptr;
    if (nlen == 0 or nlen > c.exfat_name_cap) return c.ra8_err_invalid_arg;
    const name_entries = (nlen + name_per_entry - 1) / name_per_entry;
    const need = 2 + name_entries;
    var dclus: u32 = 0;
    var didx: u32 = 0;
    var e = exfat_find_dir_space(mount_ptr, dir_ptr, need, &dclus, &didx);
    if (e != ok) {
        return e;
    }
    var set: [max_set_bytes]u8 = @splat(0);
    const bytes = buildSet(&set, name, nlen);
    e = exfat_write_dir_set(mount_ptr, dclus, didx, &set, bytes);
    if (e != ok) {
        return e;
    }
    head_out.cluster = dclus;
    head_out.index = didx;
    count_out.* = need;
    return ok;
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
    const ex = fs.exfat_read;
    const exw = fs.exfat_write;
    const ut_upcase = fs.upcase;
    const st = fs.fat_state;

    const bps: u32 = 512;
    const spc: u32 = 1;
    const cluster_bytes: u32 = bps * spc;
    const per_cluster: u32 = cluster_bytes / 32;
    const data_lba: u64 = 1000;
    const eoc: u32 = 0x0FFFFFF8;
    const disk_sectors: usize = 8;

    const ut_ok: u16 = c.ra8_ok;
    const err_not_supported: u16 = c.ra8_err_not_supported;
    const ut_err_not_found: u16 = c.ra8_err_not_found;
    const err_invalid_arg: u16 = c.ra8_err_invalid_arg;
    const ut_err_no_mem: u16 = c.ra8_err_no_mem;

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

    fn reset() void {
        for (&disk) |*s| s.* = @splat(0);
        for (&fat) |*f| f.* = 0;
        read_err = 0;
        write_err = 0;
        fat_read_err = 0;
        st.filesReset();
        bpb_result = 0xAAAA;
        lookup_err = 0;
        lookup_strm = @splat(0);
        lookup_attr = 0;
        grow_calls = 0;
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

    var resolve_err: u16 = 0;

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

    test "the shared string helpers survived the port" {
        reset();
        try std.testing.expectEqual(@as(u32, 9), ex.strlen("notes.txt"));
        try std.testing.expectEqual(@as(u32, 0), ex.strlen(""));
        try std.testing.expectEqual(@as(u8, 'C'), ex.ascii_upper('c'));
        try std.testing.expectEqual(@as(u8, '3'), ex.ascii_upper('3'));
    }

    // Link stubs for the other root units this binary analyzes (never exercised
    // here): the shared root pulls every abi module into every test root.
    var walk_sector: *[512]u8 = fs.fat_bytes.walk_sector[0..512];

    fn path_to_83(path: ?[*:0]const u8, out11: ?[*]u8) u8 {
        _ = path;
        _ = out11;
        return 0;
    }

    var write_err: u16 = 0;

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
    var grow_calls: u32 = 0;

    fn foldRef(cs: u16, b: u8) u16 {
        const hi: u16 = if ((cs & 1) != 0) 0x8000 else 0;
        return hi +% (cs >> 1) +% @as(u16, b);
    }

    // tests

    test "name hash folds the upcased name one byte at a time" {
        reset();
        const upper = needleFor("ABC");
        try std.testing.expectEqual(@as(u16, 0xC82B), exw.exfat_name_hash(&upper, 3));
        const lower = needleFor("abc");
        try std.testing.expectEqual(@as(u16, 0xC82B), exw.exfat_name_hash(&lower, 3));
    }

    test "set checksum skips its own two bytes" {
        reset();
        var set: [32]u8 = undefined;
        for (&set, 0..) |*b, i| b.* = @truncate(i * 7 + 1);
        const cs1 = exw.exfat_set_checksum(&set, 32);
        set[2] = 0xA5;
        set[3] = 0x5A;
        try std.testing.expectEqual(cs1, exw.exfat_set_checksum(&set, 32));
        var ref: u16 = 0;
        for (0..32) |i| {
            if (i == 2 or i == 3) continue;
            ref = foldRef(ref, set[i]);
        }
        try std.testing.expectEqual(ref, cs1);
    }

    test "find_bitmap locates the bitmap entry in the root" {
        reset();
        var m = mount();
        m.count_of_clusters = 64;
        disk[0][0] = 0x85;
        disk[0][32] = 0x81;
        wr32(&disk[0], 32 + 0x14, 5);
        wr32(&disk[0], 32 + 0x18, 1024);
        var clus: u32 = 0;
        var len: u32 = 0;
        try std.testing.expectEqual(ut_ok, exw.exfat_find_bitmap(&m, &clus, &len));
        try std.testing.expectEqual(@as(u32, 5), clus);
        try std.testing.expectEqual(@as(u32, 1024), len);
    }

    test "find_bitmap reports not_found at end-of-directory" {
        reset();
        var m = mount();
        m.count_of_clusters = 64;
        var clus: u32 = 0;
        var len: u32 = 0;
        try std.testing.expectEqual(ut_err_not_found, exw.exfat_find_bitmap(&m, &clus, &len));
    }

    test "find_bitmap propagates a backend read failure" {
        reset();
        var m = mount();
        m.count_of_clusters = 64;
        read_err = 0x1010;
        var clus: u32 = 0;
        var len: u32 = 0;
        try std.testing.expectEqual(@as(u16, 0x1010), exw.exfat_find_bitmap(&m, &clus, &len));
    }

    test "bmp switch keeps one sector resident and writes the old one back" {
        reset();
        var m = mount();
        m.count_of_clusters = 64;
        var loaded: u64 = std.math.maxInt(u64);
        disk[3][5] = 0x33;
        try std.testing.expectEqual(ut_ok, exw.exfat_bmp_switch(&m, data_lba + 3, &loaded, sec_buf));
        try std.testing.expectEqual(data_lba + 3, loaded);
        try std.testing.expectEqual(@as(u8, 0x33), sec_buf[5]);
        try std.testing.expectEqual(ut_ok, exw.exfat_bmp_switch(&m, data_lba + 3, &loaded, sec_buf));
        sec_buf[5] = 0x44;
        try std.testing.expectEqual(ut_ok, exw.exfat_bmp_switch(&m, data_lba + 4, &loaded, sec_buf));
        try std.testing.expectEqual(@as(u8, 0x44), disk[3][5]);
        try std.testing.expectEqual(disk[4][5], sec_buf[5]);
    }

    test "bitmap mark sets bits across bytes and flushes" {
        reset();
        var m = mount();
        m.count_of_clusters = 64;
        try std.testing.expectEqual(ut_ok, exw.exfat_bitmap_mark(&m, data_lba + 3, 2, 10));
        try std.testing.expectEqual(@as(u8, 0xFF), disk[3][0]);
        try std.testing.expectEqual(@as(u8, 0x03), disk[3][1]);
    }

    test "bitmap mark propagates a backend read failure" {
        reset();
        var m = mount();
        m.count_of_clusters = 64;
        read_err = 0x1011;
        try std.testing.expectEqual(@as(u16, 0x1011), exw.exfat_bitmap_mark(&m, data_lba + 3, 2, 4));
    }

    test "bitmap test reads one bit as free or busy" {
        reset();
        var m = mount();
        m.count_of_clusters = 64;
        disk[3][0] = 0x01;
        var free: u8 = 9;
        try std.testing.expectEqual(ut_ok, exw.exfat_bitmap_test(&m, data_lba + 3, 2, &free));
        try std.testing.expectEqual(@as(u8, 0), free);
        try std.testing.expectEqual(ut_ok, exw.exfat_bitmap_test(&m, data_lba + 3, 3, &free));
        try std.testing.expectEqual(@as(u8, 1), free);
    }

    test "bitmap scan starts at the hint and falls back to a full rescan" {
        reset();
        var m = mount();
        m.count_of_clusters = 64;
        disk[3][0] = 0xFF;
        var clus: u32 = 0;
        try std.testing.expectEqual(ut_ok, exw.exfat_bitmap_scan(&m, data_lba + 3, 2, &clus));
        try std.testing.expectEqual(@as(u32, 10), clus);
        disk[3][0] = 0;
        try std.testing.expectEqual(ut_ok, exw.exfat_bitmap_scan(&m, data_lba + 3, 2, &clus));
        try std.testing.expectEqual(@as(u32, 2), clus);
    }

    test "find_dir_space finds a run inside the current cluster" {
        reset();
        var m = mount();
        m.count_of_clusters = 64;
        disk[0][0] = 0x85;
        disk[0][32] = 0xC0;
        disk[0][64] = 0x86;
        var dir: c.ExfatDir = .{};
        dir.cluster = 2;
        dir.contig_end = 2;
        var clus: u32 = 0;
        var idx: u32 = 0;
        try std.testing.expectEqual(ut_ok, exw.exfat_find_dir_space(&m, &dir, 4, &clus, &idx));
        try std.testing.expectEqual(@as(u32, 2), clus);
        try std.testing.expectEqual(@as(u32, 3), idx);
    }

    /// The real grow path reads the allocation bitmap: lay its primary entry
    /// (type 0x81, first cluster 4 -> lba 1002, 8 bytes for 64 clusters) in the
    /// root run and mark the dir's own clusters used, so the append picks a free
    /// one instead of find_bitmap's walk stepping into a zeroed FAT chain.
    fn layBitmapEntry(used_bytes: u8) void {
        disk[0][15 * 32] = @intCast(c.exfat_entry_bitmap);
        std.mem.writeInt(u32, disk[0][15 * 32 + @as(usize, @intCast(c.exfat_strm_off_clus)) ..][0..4], 4, .little);
        std.mem.writeInt(u32, disk[0][15 * 32 + @as(usize, @intCast(c.exfat_strm_off_dlen)) ..][0..4], 8, .little);
        for (0..8) |i| disk[2][i] = used_bytes;
    }

    test "find_dir_space grows the directory when the current run is full" {
        reset();
        var m = mount();
        m.count_of_clusters = 64;
        for (0..16) |i| disk[0][i * 32] = 0x85;
        layBitmapEntry(0x01); // cluster 2 in use; the append picks 3
        var dir: c.ExfatDir = .{};
        dir.cluster = 2;
        dir.contig_end = 3; // exclusive: the dir owns clusters 2..2
        var clus: u32 = 0;
        var idx: u32 = 0;
        try std.testing.expectEqual(ut_ok, exw.exfat_find_dir_space(&m, &dir, 3, &clus, &idx));
        try std.testing.expectEqual(@as(u32, 3), clus);
        try std.testing.expectEqual(@as(u32, 0), idx);
        // the real grow_dir runs now, so the knob-injection grow counter is dead
    }

    test "find_dir_space stops after its one-grow budget" {
        reset();
        var m = mount();
        m.count_of_clusters = 64;
        for (0..16) |i| {
            disk[0][i * 32] = 0x85;
            disk[1][i * 32] = 0x85;
        }
        layBitmapEntry(0xFF); // every cluster used: the volume, not the dir, is out
        var dir: c.ExfatDir = .{};
        dir.cluster = 2;
        dir.contig_end = 4;
        var clus: u32 = 0;
        var idx: u32 = 0;
        try std.testing.expectEqual(ut_err_no_mem, exw.exfat_find_dir_space(&m, &dir, 3, &clus, &idx));
        // the real grow_dir runs now, so the knob-injection grow counter is dead
    }

    test "link builds the set and writes it into directory space" {
        reset();
        var m = mount();
        m.count_of_clusters = 64;
        disk[0][0] = 0x85;
        var dir: c.ExfatDir = .{};
        dir.cluster = 2;
        dir.contig_end = 2;
        var units: [c.exfat_name_cap]u16 = @splat(0);
        const name = "hi.txt";
        for (name, 0..) |ch, i| units[i] = ch;
        var head: c.ExfatSetPos = .{};
        var count: u32 = 0;
        try std.testing.expectEqual(ut_ok, exw.exfat_link(&m, &dir, &units, 6, &head, &count));
        try std.testing.expectEqual(@as(u32, 2), head.cluster);
        try std.testing.expectEqual(@as(u32, 1), head.index);
        try std.testing.expectEqual(@as(u32, 3), count);
        try std.testing.expectEqual(@as(u8, 0x85), disk[0][32]);
        try std.testing.expectEqual(@as(u8, 2), disk[0][33]);
        try std.testing.expectEqual(@as(u8, 0x20), disk[0][36]);
        // the create stamper wrote the FAT epoch at the File entry's ctime field
        try std.testing.expectEqual(@as(u32, @as(u32, 0x21) << 16), std.mem.readInt(u32, disk[0][40..44], .little));
        try std.testing.expectEqual(@as(u8, 0xC0), disk[0][64]);
        try std.testing.expectEqual(@as(u8, 0x01), disk[0][65]);
        try std.testing.expectEqual(@as(u8, 6), disk[0][67]);
        try std.testing.expectEqual(@as(u8, 0xC1), disk[0][96]);
        try std.testing.expectEqual(@as(u8, 'h'), disk[0][98]);
        try std.testing.expectEqual(@as(u8, 'i'), disk[0][100]);
        var ref: u16 = 0;
        for (0..96) |i| {
            if (i == 2 or i == 3) continue;
            ref = foldRef(ref, disk[0][32 + i]);
        }
        try std.testing.expectEqual(@as(u8, @truncate(ref)), disk[0][34]);
        try std.testing.expectEqual(@as(u8, @truncate(ref >> 8)), disk[0][35]);
    }

    test "link writes every name unit and pads the rest" {
        reset();
        var m = mount();
        m.count_of_clusters = 64;
        var dir: c.ExfatDir = .{};
        dir.cluster = 2;
        dir.contig_end = 2;
        var units: [c.exfat_name_cap]u16 = @splat(0);
        const name = "abcdefghijklmnopqrst";
        for (name, 0..) |ch, i| units[i] = ch;
        var head: c.ExfatSetPos = .{};
        var count: u32 = 0;
        try std.testing.expectEqual(ut_ok, exw.exfat_link(&m, &dir, &units, 20, &head, &count));
        try std.testing.expectEqual(@as(u32, 4), count);
        try std.testing.expectEqual(@as(u8, 3), disk[0][1]);
        try std.testing.expectEqual(@as(u8, 'o'), disk[0][64 + 2 + 14 * 2]);
        try std.testing.expectEqual(@as(u8, 'p'), disk[0][96 + 2]);
        try std.testing.expectEqual(@as(u8, 't'), disk[0][96 + 2 + 4 * 2]);
        try std.testing.expectEqual(@as(u8, 0), disk[0][96 + 2 + 6 * 2]);
        try std.testing.expectEqual(@as(u8, 0xC1), disk[0][96]);
    }

    test "write_dir_set continues across the sector boundary" {
        reset();
        var m = mount();
        m.count_of_clusters = 64;
        var set: [96]u8 = undefined;
        for (&set, 0..) |*b, i| b.* = @truncate(i + 1);
        try std.testing.expectEqual(ut_ok, exw.exfat_write_dir_set(&m, 2, 14, &set, 96));
        try std.testing.expectEqual(@as(u8, 1), disk[0][448]);
        try std.testing.expectEqual(@as(u8, 49), disk[0][496]);
        try std.testing.expectEqual(@as(u8, 65), disk[1][0]);
        try std.testing.expectEqual(@as(u8, 96), disk[1][31]);
    }

    test "link grows the directory when its run is full" {
        reset();
        var m = mount();
        m.count_of_clusters = 64;
        for (0..16) |i| disk[0][i * 32] = 0x85;
        layBitmapEntry(0x01); // cluster 2 in use; the append picks 3
        var dir: c.ExfatDir = .{};
        dir.cluster = 2;
        dir.contig_end = 3; // exclusive: the dir owns clusters 2..2
        var units: [c.exfat_name_cap]u16 = @splat(0);
        const name = "notes.txt";
        for (name, 0..) |ch, i| units[i] = ch;
        var head: c.ExfatSetPos = .{};
        var count: u32 = 0;
        try std.testing.expectEqual(ut_ok, exw.exfat_link(&m, &dir, &units, 9, &head, &count));
        try std.testing.expectEqual(@as(u32, 3), head.cluster);
        try std.testing.expectEqual(@as(u32, 0), head.index);
        try std.testing.expectEqual(@as(u32, 3), count);
        // the real grow_dir runs now, so the knob-injection grow counter is dead
        try std.testing.expectEqual(@as(u8, 0x85), disk[1][0]);
        try std.testing.expectEqual(@as(u8, 2), disk[1][1]);
        try std.testing.expectEqual(@as(u8, 9), disk[1][35]);
    }

    // ---- stand-ins for the five C helpers the open/close port (RA8FW-1092) added;
    // the open/create path is not exercised here, so they only satisfy the linker

    fn dir_reserve(m: *const c.FsMount, loc: *const c.DirLoc, leaf: [*:0]const u8, plan: *c.DirInsert) u16 {
        _ = m;
        _ = loc;
        _ = leaf;
        _ = plan;
        return 0;
    }

    fn dir_commit(m: *const c.FsMount, plan: *const c.DirInsert, tmpl: [*]const u8, out_lba: *u64, out_off: *u32) u16 {
        _ = m;
        _ = plan;
        _ = tmpl;
        out_lba.* = 0;
        out_off.* = 0;
        return 0;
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

    test "exfat_write & exfat_mutate null, zero-count, tiny-bps, and oversized-name guards" {
        reset();
        var m: c.FsMount = .{};
        m.in_use = 1;
        m.type = c.ra8_fs_type_exfat;
        m.bytes_per_sector = bps;
        m.sectors_per_cluster = spc;
        m.count_of_clusters = 8;
        const dir = c.ExfatDir{ .cluster = 2, .contig_end = 3, .self_cluster = 0, .self_index = 0 };
        var clus: u32 = 0;
        var len: u32 = 0;
        var idx: u32 = 0;
        var head = c.ExfatSetPos{ .cluster = 0, .index = 0 };
        const name_ok = [_]u16{'A'};

        // Null output/mount pointers return err_null_ptr rather than trapping.
        try std.testing.expectEqual(c.ra8_err_null_ptr, exw.exfat_find_bitmap(&m, null, &len));
        try std.testing.expectEqual(c.ra8_err_null_ptr, exw.exfat_find_bitmap(&m, &clus, null));
        try std.testing.expectEqual(c.ra8_err_null_ptr, exw.exfat_bitmap_scan(null, data_lba, 1, &clus));
        try std.testing.expectEqual(c.ra8_err_null_ptr, exw.exfat_bitmap_scan(&m, data_lba, 1, null));
        try std.testing.expectEqual(err_invalid_arg, exw.exfat_bitmap_scan(&m, data_lba, 0, &clus));
        try std.testing.expectEqual(c.ra8_err_null_ptr, exw.exfat_bitmap_test(&m, data_lba, 2, null));
        try std.testing.expectEqual(c.ra8_err_null_ptr, exw.exfat_find_dir_space(null, &dir, 3, &clus, &idx));
        try std.testing.expectEqual(c.ra8_err_null_ptr, exw.exfat_find_dir_space(&m, null, 3, &clus, &idx));
        try std.testing.expectEqual(err_invalid_arg, exw.exfat_find_dir_space(&m, &dir, 0, &clus, &idx));

        // Empty or >255 UTF-16 name rejected before stack buildSet overflow.
        try std.testing.expectEqual(err_invalid_arg, exw.exfat_link(&m, &dir, &name_ok, 0, &head, &len));
        try std.testing.expectEqual(err_invalid_arg, exw.exfat_link(&m, &dir, &name_ok, 256, &head, &len));
        try std.testing.expectEqual(c.ra8_err_null_ptr, exw.exfat_link(&m, &dir, &name_ok, 1, null, &len));

        // Zero BPS refused safely in exfat_write_dir_set.
        var dummy_set: [32]u8 = @splat(0);
        m.bytes_per_sector = 0;
        try std.testing.expectEqual(c.ra8_err_invalid_state, exw.exfat_write_dir_set(&m, 2, 0, &dummy_set, 32));

        // exfat_listdir rejects null callback instead of trapping.
        m.bytes_per_sector = bps;
        try std.testing.expectEqual(c.ra8_err_null_ptr, fs.exfat_mutate.exfat_listdir(&m, &dir, null, null));
    }
};
