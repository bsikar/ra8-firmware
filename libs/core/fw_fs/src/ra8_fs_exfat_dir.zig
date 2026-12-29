//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exFAT directories: path resolution, `mkdir`, `rmdir`, ported from
//! sibling modules (RA8FW-1126).
//!
//! Three pieces, in the order a nested path uses them:
//!
//! 1. Descent: `enter` looks one component up in the directory it is standing
//! in and requires the Directory attribute; `exfat_resolve_parent`
//! drives it component by component, in the shape of the FAT side's
//! `resolve_parent`, and hands back the parent plus a pointer to the
//! leaf. Iterative, never recursive (NASA P10 Rule 1).
//! 2. Creation: the same File + Stream + Name entry set with bit 4 of
//! `FileAttributes` set, the contents living in the run the Stream entry
//! names, and no "." / ".." entries at all -- the parent is implicit, so
//! there is no dot-entry packing and no back-link to maintain. An all-zero
//! cluster is already a valid empty directory, because entry type 0x00 is
//! end-of-directory.
//! 3. Removal: `exfat_rmdir` proves the directory holds nothing before it
//! frees anything, so a refusal costs the volume nothing.
//!
//! The run mkdir allocates is contiguous and carries NoFatChain, which is why
//! `ExfatCursor` has a run bound: the exFAT specification declares the FAT
//! entries of a NoFatChain run invalid, and the ones left behind here read as
//! 0 -- not end-of-chain -- so a FAT-following walk would step into cluster 0.
//!
//! Cross-module calls go via `fs_api.zig`: the set lookup, entry-set drop
//! and cluster freeing are the mutate ABI's exports, the cursor machinery the
//! read ABI's, the bitmap and slot work the write ABI's, and the sector
//! primitives the prim ABI's.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_alloc = @import("ra8_fs_alloc.zig");
const fs_exfat_hash = @import("ra8_fs_exfat_hash.zig");
const fs_exfat_mutate = @import("ra8_fs_exfat_mutate.zig");
const fs_exfat_read = @import("ra8_fs_exfat_read.zig");
const fs_exfat_write = @import("ra8_fs_exfat_write.zig");
const fs_fat_bytes = @import("ra8_fs_fat_bytes.zig");
const fs_fat_entry = @import("ra8_fs_fat_entry.zig");
const fs_fat_state = @import("ra8_fs_fat_state.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");
const fs_time = @import("ra8_fs_time.zig");
const exfat_write = @import("ra8_fs_exfat_write.zig");

const Mount = c.FsMount;
pub const ok: u16 = c.ra8_ok;
const err_null_ptr: u16 = c.ra8_err_null_ptr;
const err_invalid_arg: u16 = c.ra8_err_invalid_arg;
const err_not_found: u16 = c.ra8_err_not_found;
const err_no_mem: u16 = c.ra8_err_no_mem;
const err_protocol: u16 = c.ra8_err_protocol_error;
const err_exists: u16 = c.ra8_err_exists;
const err_not_empty: u16 = c.ra8_err_not_empty;

const entry_bytes: usize = @intCast(c.exfat_entry_bytes);
const name_cap: u32 = @intCast(c.exfat_name_cap);
const name_u8_cap: u32 = @intCast(c.exfat_name_u8_cap);
const name_per_entry: u32 = @intCast(c.exfat_name_per_entry);
const set_max: u32 = @intCast(c.exfat_set_max_entries);
const max_set_bytes: u32 = @intCast(c.exfat_max_set_bytes);
const scan_limit: u32 = @intCast(c.exfat_scan_limit);
const path_depth: u32 = @intCast(c.exfat_path_depth);
const sector_max: usize = @intCast(c.ra8_fs_sector_max);

const entry_file: u8 = @intCast(c.exfat_entry_file);
const entry_stream: u8 = @intCast(c.exfat_entry_stream);
const entry_name: u8 = @intCast(c.exfat_entry_name);
const entry_eod: u8 = @intCast(c.exfat_entry_eod);
const inuse_bit: u8 = @intCast(c.exfat_inuse_bit);
const attr_directory: u8 = @intCast(c.exfat_attr_directory);
const secflag_alloc: u8 = @intCast(c.exfat_secflag_alloc);

const off_file_secnt: usize = @intCast(c.exfat_off_file_secnt);
const off_file_attr: usize = @intCast(c.exfat_off_file_attr);
const off_file_csum: usize = @intCast(c.exfat_off_file_csum);
const strm_off_flags: usize = @intCast(c.exfat_strm_off_flags);
const strm_off_nlen: usize = @intCast(c.exfat_strm_off_nlen);
const off_strm_hash: usize = @intCast(c.exfat_off_strm_hash);
const off_strm_valid: usize = @intCast(c.exfat_off_strm_valid);
const strm_off_clus: usize = @intCast(c.exfat_strm_off_clus);
const strm_off_dlen: usize = @intCast(c.exfat_strm_off_dlen);
const name_off: usize = @intCast(c.exfat_name_off);
const first_data: u32 = @intCast(c.cluster_first_data);

fn rd32(p: []const u8, off: usize) u32 {
    return std.mem.readInt(u32, p[off..][0..4], .little);
}

fn wr16(p: []u8, off: usize, v: u16) void {
    std.mem.writeInt(u16, p[off..][0..2], v, .little);
}

fn wr32(p: []u8, off: usize, v: u32) void {
    std.mem.writeInt(u32, p[off..][0..4], v, .little);
}

/// Descend into the named directory component within `cur`: the exFAT
/// counterpart of `enter_subdir`.
///
/// Two bounds, in two domains, and both are needed. The BYTE bound sizes the
/// buffer, because `comp` is UTF-8 here and a 64-unit name is up to three
/// times that many bytes. The UNIT bound is the one the FORMAT imposes, so it
/// is checked after conversion -- 65 ASCII characters and 65 accented ones
/// are equally one over, and only the unit count says so.
fn enter(m: *const Mount, cur: *const c.ExfatDir, comp: []const u8, out: *c.ExfatDir) u16 {
    if (comp.len >= name_u8_cap) {
        return err_invalid_arg;
    }
    var namebuf: [name_u8_cap]u8 = @splat(0);
    @memcpy(namebuf[0..comp.len], comp);
    // Validate the component converts within the exFAT unit cap and is
    // well-formed UTF-8 before searching -- the byte bound above cannot see a
    // name short in bytes yet over the 64-UNIT cap.
    var units: [name_cap]u16 = @splat(0);
    var nunits: u32 = 0;
    const ce = fs_exfat_read.exfat_name_to_units(m, @ptrCast(&namebuf), &units, &nunits);
    if (ce == err_no_mem) {
        return err_invalid_arg; // over the name cap: an argument error
    }
    if (ce != ok) {
        return ce;
    }
    // `exfat_find_set` rather than `exfat_find`, because a directory
    // that fills up has to REWRITE its own File-entry set to grow, and only
    // find_set reports where that set lives. `pos[0]` is the File entry;
    // carrying it in the descendant is what lets the grow path patch the
    // right metadata without a second walk of the parent.
    var pos: [set_max]c.ExfatSetPos = @splat(c.ExfatSetPos{});
    var count: u32 = 0;
    var file_e: [entry_bytes]u8 = @splat(0);
    var strm: [entry_bytes]u8 = @splat(0);
    const e = fs_exfat_mutate.exfat_find_set(m, cur, @ptrCast(&namebuf), &pos, set_max, &count, &file_e, &strm);
    if (e != ok) {
        return e;
    }
    if (file_e[off_file_attr] & attr_directory == 0) {
        return err_invalid_arg; // a file cannot be an intermediate component
    }
    const dclus = rd32(&strm, strm_off_clus);
    if (dclus < first_data or (dclus - first_data) >= m.count_of_clusters) return err_protocol;
    fs_exfat_read.exfat_dir_from_set(m, &strm, out);
    out.*.self_cluster = pos[0].cluster;
    out.*.self_index = pos[0].index;
    return ok;
}

/// See `ra8_fs_fat_exfat_dir_internal` for the documented contract.
pub fn exfat_resolve_parent(m: *const c.FsMount, path: [*:0]const u8, out_parent: *c.ExfatDir, out_leaf: *?[*:0]const u8) u16 {
    var p = path;
    while (p[0] == '/') p += 1;
    var cur: c.ExfatDir = .{};
    fs_exfat_read.exfat_dir_root(m, &cur);
    var depth: u32 = 0;
    while (depth < path_depth) : (depth += 1) {
        var end = p;
        var nlen: u32 = 0;
        while (end[0] != 0) {
            if (end[0] == '/') break;
            end += 1;
            nlen += 1;
        }
        if (end[0] == 0) {
            out_parent.* = cur;
            out_leaf.* = p;
            return ok;
        }
        var next: c.ExfatDir = .{};
        const e = enter(m, &cur, p[0..nlen], &next);
        if (e != ok) {
            return e;
        }
        cur = next;
        p = end;
        while (p[0] == '/') p += 1;
    }
    return err_invalid_arg; // deeper than exfat_path_depth
}

/// See `ra8_fs_fat_exfat_dir_internal` for the documented contract.
pub fn exfat_resolve_dir(m: *const c.FsMount, path: [*:0]const u8, out: *c.ExfatDir) u16 {
    var p = path;
    while (p[0] == '/') p += 1;
    if (p[0] == 0) {
        fs_exfat_read.exfat_dir_root(m, out);
        return ok;
    }
    var parent: c.ExfatDir = .{};
    var leaf: ?[*:0]const u8 = null;
    const e = exfat_resolve_parent(m, path, &parent, &leaf);
    if (e != ok) {
        return e;
    }
    const leaf_ptr = leaf orelse return err_invalid_arg;
    const len = fs_exfat_read.strlen(leaf_ptr);
    if (len == 0) {
        out.* = parent; // trailing slash: the parent IS the directory
        return ok;
    }
    return enter(m, &parent, leaf_ptr[0..len], out);
}

/// See `ra8_fs_fat_exfat_dir_internal` for the documented contract.
pub fn exfat_lookup(m: *const c.FsMount, path: [*:0]const u8, out_strm: ?[*]u8, out_attr: ?*u8) u16 {
    var parent: c.ExfatDir = .{};
    var leaf: ?[*:0]const u8 = null;
    const e = exfat_resolve_parent(m, path, &parent, &leaf);
    if (e != ok) {
        return e;
    }
    const leaf_ptr = leaf orelse return err_invalid_arg;
    if (fs_exfat_read.strlen(leaf_ptr) == 0) {
        return err_invalid_arg; // the volume root is not an entry set
    }
    const strm = out_strm orelse return err_null_ptr;
    const attr = out_attr orelse return err_null_ptr;
    return fs_exfat_read.exfat_find(m, &parent, leaf_ptr, strm, attr);
}

/// Zero every sector of one cluster.
pub fn exfat_zero_cluster(m: *const c.FsMount, clus: u32) u16 {
    const base = fs_fat_entry.cluster_to_lba(m, clus);
    var s: u32 = 0;
    const spc = m.*.sectors_per_cluster;
    while (s < spc) : (s += 1) {
        const e = fs_prim.write_sector(m, base + s, &fs_fat_state.zero_sector);
        if (e != ok) {
            return e;
        }
    }
    return ok;
}

/// Rewrite every end-of-directory marker of one cluster as a deleted File
/// entry, so a walk stops one entry earlier and the cluster reads as a
/// genuinely empty directory.
pub fn exfat_seal_cluster(m: *const c.FsMount, clus: u32) u16 {
    const unused: u8 = entry_file & ~inuse_bit;
    const base = fs_fat_entry.cluster_to_lba(m, clus);
    const bps = fs_prim.bps(m);
    var s: u32 = 0;
    const spc = m.*.sectors_per_cluster;
    while (s < spc) : (s += 1) {
        const sec = fs_fat_bytes.sec_io();
        var e = fs_prim.read_sector(m, base + s, sec);
        if (e != ok) {
            return e;
        }
        var dirty = false;
        var off: usize = 0;
        while (bps >= entry_bytes and off <= bps - entry_bytes) : (off += entry_bytes) {
            if (sec[off] == entry_eod) {
                sec[off] = unused;
                dirty = true;
            }
        }
        if (dirty) {
            e = fs_prim.write_sector(m, base + s, sec);
            if (e != ok) {
                return e;
            }
        }
    }
    return ok;
}

/// Build the File + Stream + Name entry set a DIRECTORY needs.
///
/// The file-side builder in the write ABI makes a zero-length, cluster-less
/// set, because a streaming write starts with nothing and grows. A directory
/// is the opposite: it is born owning exactly one cluster and never grows
/// here, so its set carries the Directory attribute, the cluster, NoFatChain,
/// and a DataLength equal to the ALLOCATION -- an exFAT directory's length is
/// its allocation, not a byte count, and the specification requires a
/// directory's ValidDataLength to equal DataLength. Both are written.
fn buildDirSet(m: *const Mount, set: []u8, name: []const u16, nlen: u32, first: u32) u32 {
    const name_entries = (nlen + name_per_entry - 1) / name_per_entry;
    const sec_count = 1 + name_entries;
    const total: u32 = @intCast((1 + sec_count) * entry_bytes);
    @memset(set[0..total], 0);
    set[0] = entry_file;
    set[off_file_secnt] = @intCast(sec_count);
    wr16(set, off_file_attr, @as(u16, attr_directory));
    // Before the SetChecksum below, which covers these bytes.
    fs_time.exfat_file_stamp_create(set.ptr);
    const cbytes = fs_prim.cluster_bytes(m);
    const strm = set[entry_bytes..];
    strm[0] = entry_stream;
    strm[strm_off_flags] = secflag_alloc;
    strm[strm_off_nlen] = @intCast(nlen);
    wr16(set, entry_bytes + off_strm_hash, fs_exfat_hash.exfat_name_hash(name.ptr, nlen));
    wr32(set, entry_bytes + off_strm_valid, cbytes);
    wr32(set, entry_bytes + strm_off_clus, first);
    wr32(set, entry_bytes + strm_off_dlen, cbytes);
    var n: u32 = 0;
    while (n < name_entries) : (n += 1) {
        const ne_base = (2 + n) * entry_bytes;
        set[ne_base] = entry_name;
        var ch: u32 = 0;
        while (ch < name_per_entry) : (ch += 1) {
            const pos = n * name_per_entry + ch;
            if (pos < nlen) {
                // A whole UTF-16 unit, not the low byte of one -- the same
                // correction the file-side builder needed.
                wr16(set, ne_base + name_off + @as(usize, ch) * 2, name[pos]);
            }
        }
    }
    wr16(set, off_file_csum, exfat_write.exfat_set_checksum(set.ptr, total));
    return total;
}

/// Allocate and initialise one cluster as an empty exFAT directory.
///
/// Scans the allocation bitmap for a single free cluster, zeroes it, and only
/// then marks the bit. That order is deliberate: a failure while zeroing
/// leaves a cluster that is still free, so the volume loses nothing, whereas
/// marking first would leak it.
fn dirAlloc(m: *const Mount, out_clus: *u32, out_bmp: *u64) u16 {
    var bclus: u32 = 0;
    var blen: u32 = 0;
    var e = fs_exfat_write.exfat_find_bitmap(m, &bclus, &blen);
    if (e != ok) {
        return e;
    }
    out_bmp.* = fs_fat_entry.cluster_to_lba(m, bclus);
    e = fs_exfat_write.exfat_bitmap_scan(m, out_bmp.*, 1, out_clus);
    if (e != ok) {
        return e;
    }
    e = exfat_zero_cluster(m, out_clus.*);
    if (e != ok) {
        return e;
    }
    e = fs_exfat_write.exfat_bitmap_mark(m, out_bmp.*, out_clus.*, 1);
    if (e != ok) {
        return e;
    }
    // Only now, with the bit actually set, is it true that the next free
    // cluster starts past this one.
    fs_alloc.alloc_hint_set(m, out_clus.* +| 1);
    return ok;
}

/// Decide whether `leaf` may be created in `parent`: length first, then the
/// name lookup. Split out of `exfat_mkdir` so that function stays inside
/// the function-size gate.
fn mkdirCheck(m: *const Mount, parent: *const c.ExfatDir, leaf: [*:0]const u8, nlen: u32) u16 {
    if (nlen == 0) {
        return err_invalid_arg; // "/" or a trailing slash: the root itself
    }
    if (nlen > name_cap) {
        return err_invalid_arg;
    }
    var strm: [entry_bytes]u8 = @splat(0);
    var attr: u8 = 0;
    // mkdir REFUSES an existing name rather than replacing it, unlike
    // ra8_fs_write_file(), which is a create-or-replace verb. A directory and
    // a file are both an entry set under that name, so both refuse here.
    //
    // The third verdict is the one that is easy to drop: a BACKEND FAILURE is
    // not "the name is absent". Testing only for ra8_ok would turn an
    // unreadable directory into a green light to create, and the volume would
    // then hold two entry sets for one name -- the duplicate, reintroduced
    // through the error path instead of the happy one.
    const fe = fs_exfat_read.exfat_find(m, parent, leaf, &strm, &attr);
    if (fe == ok) {
        return err_exists;
    }
    if (fe != err_not_found) {
        return fe;
    }
    return ok;
}

/// Create a directory: resolve the parent, prove the leaf is free, reserve
/// the parent's slot run, allocate and zero the directory's cluster, then
/// link the entry set.
pub fn exfat_mkdir(m: *const c.FsMount, path: [*:0]const u8) u16 {
    var parent: c.ExfatDir = .{};
    var leaf: ?[*:0]const u8 = null;
    var e = exfat_resolve_parent(m, path, &parent, &leaf);
    if (e != ok) {
        return e;
    }
    // The leaf becomes code units here, once, and every on-disk length below
    // counts those: the slot run, `NameLength`, and the name hash. Counting
    // the caller's BYTES instead is what made a directory whose name held one
    // multi-byte character unopenable by that name.
    const leaf_ptr = leaf orelse return err_invalid_arg;
    var units: [name_cap]u16 = @splat(0);
    var nlen: u32 = 0;
    const ne = fs_exfat_read.exfat_name_to_units(m, leaf_ptr, &units, &nlen);
    if (ne == err_no_mem) {
        return err_invalid_arg; // over the name cap: an argument, not a full disk
    }
    if (ne != ok) {
        return ne;
    }
    e = mkdirCheck(m, &parent, leaf_ptr, nlen);
    if (e != ok) {
        return e;
    }
    // Reserve the parent's slot run BEFORE allocating, so a full parent
    // directory costs no bitmap churn and needs no rollback.
    const need = 2 + (nlen + name_per_entry - 1) / name_per_entry;
    var dclus: u32 = 0;
    var didx: u32 = 0;
    e = fs_exfat_write.exfat_find_dir_space(m, &parent, need, &dclus, &didx);
    if (e != ok) {
        return e;
    }
    var newclus: u32 = 0;
    var bmp_lba: u64 = 0;
    e = dirAlloc(m, &newclus, &bmp_lba);
    if (e != ok) {
        return e;
    }
    var set: [max_set_bytes]u8 = @splat(0);
    const bytes = buildDirSet(m, &set, units[0..nlen], nlen, newclus);
    e = fs_exfat_write.exfat_write_dir_set(m, dclus, didx, &set, bytes);
    if (e != ok) {
        _ = fs_exfat_mutate.exfat_bitmap_clear(m, bmp_lba, newclus, 1); // never leak the cluster
        return e;
    }
    return ok;
}

/// Decide whether an exFAT directory holds any live entry.
///
/// Walks the directory and stops at the first definite answer. Only two
/// things count as "not an occupant": the end-of-directory marker (0x00),
/// which ends the walk, and an entry whose in-use bit is clear, which is a
/// deleted remnant. Everything else -- a File entry, a Stream entry, a Name
/// entry, or any typed entry another implementation left -- is an occupant,
/// exactly as the FAT side's `dir_is_empty` treats a live 8.3 entry.
///
/// exFAT has no "." / ".." entries, so unlike FAT there is nothing to
/// discount before the count starts: an empty exFAT directory really is an
/// empty cluster. The walk is bounded twice over: by the directory's own run
/// (or FAT chain) and by `exfat_scan_limit` (NASA Power of 10 Rule 2).
fn dirIsEmpty(m: *const Mount, dir: *const c.ExfatDir, out_empty: *u8) u16 {
    var cur: c.ExfatCursor = .{};
    fs_exfat_read.exfat_cursor_init(dir, &cur);
    while (cur.scanned < scan_limit) {
        var e: [entry_bytes]u8 = @splat(0);
        const r = fs_exfat_read.exfat_next_entry(m, &cur, &e);
        if (r == err_not_found) {
            out_empty.* = 1; // the run ended without an occupant and without a 0x00
            return ok;
        }
        if (r != ok) {
            return r;
        }
        if (e[0] == entry_eod) {
            out_empty.* = 1;
            return ok;
        }
        if (e[0] & inuse_bit == 0) {
            // A deleted set's remnant is not an occupant, and neither are
            // its secondaries: the walk consumes the set whole (the same
            // SecondaryCount parse the name lookup does), or it would count
            // the Stream and Name slots of every deleted file as occupants
            // and refuse rmdir on directories that only hold dead files.
            if ((e[0] & ~inuse_bit) != (entry_file & ~inuse_bit)) {
                continue;
            }
            var skip: u32 = e[1];
            while (skip > 0) : (skip -= 1) {
                const s = fs_exfat_read.exfat_next_entry(m, &cur, &e);
                if (s == err_not_found) {
                    out_empty.* = 1;
                    return ok;
                }
                if (s != ok) {
                    return s;
                }
                if (e[0] == entry_eod) {
                    out_empty.* = 1;
                    return ok;
                }
            }
            continue;
        }
        out_empty.* = 0;
        return ok;
    }
    return err_protocol;
}

/// Resolve a path to a removable exFAT directory's entry set: resolve the
/// parent, refuse the volume root, locate the leaf's entry set with
/// per-entry positions, and require it to carry the Directory attribute and
/// to name a real heap cluster. Split out of `exfat_rmdir` so both stay
/// inside the function-size gate.
fn rmdirLocate(m: *const Mount, path: [*:0]const u8, pos: [*]c.ExfatSetPos, out_count: *u32, strm: *[entry_bytes]u8, out_dir: *c.ExfatDir) u16 {
    var parent: c.ExfatDir = .{};
    var leaf: ?[*:0]const u8 = null;
    var e = exfat_resolve_parent(m, path, &parent, &leaf);
    if (e != ok) {
        return e;
    }
    const leaf_ptr = leaf orelse return err_invalid_arg;
    if (fs_exfat_read.strlen(leaf_ptr) == 0) {
        return err_invalid_arg; // "/" or a trailing slash: the root itself
    }
    var file_e: [entry_bytes]u8 = @splat(0);
    e = fs_exfat_mutate.exfat_find_set(m, &parent, leaf_ptr, pos, set_max, out_count, &file_e, strm);
    if (e != ok) {
        return e;
    }
    if (file_e[off_file_attr] & attr_directory == 0) {
        return err_invalid_arg; // a file: ra8_fs_unlink() is the verb for it
    }
    const dclus = rd32(strm, strm_off_clus);
    if (dclus < first_data or (dclus - first_data) >= m.count_of_clusters) return err_protocol;
    fs_exfat_read.exfat_dir_from_set(m, strm, out_dir);
    return ok;
}

/// Remove an exFAT directory: prove it is empty, then retire its entry set
/// and free its cluster, entries first and clusters second -- the same order
/// `exfat_unlink` uses. A fault between the two leaves clusters marked
/// used with nothing pointing at them, which a host `fsck` reports and
/// repairs; the reverse order would leave a live entry set pointing at free
/// space, which it cannot.
pub fn exfat_rmdir(m: *const c.FsMount, path: [*:0]const u8) u16 {
    var pos: [set_max]c.ExfatSetPos = @splat(c.ExfatSetPos{});
    var count: u32 = 0;
    var strm: [entry_bytes]u8 = @splat(0);
    var victim: c.ExfatDir = .{};
    var e = rmdirLocate(m, path, &pos, &count, &strm, &victim);
    if (e != ok) {
        return e;
    }
    var empty: u8 = 0;
    e = dirIsEmpty(m, &victim, &empty);
    if (e != ok) {
        return e;
    }
    if (empty == 0) {
        return err_not_empty;
    }
    e = fs_exfat_mutate.exfat_drop_set(m, &pos, count);
    if (e != ok) {
        return e;
    }
    return fs_exfat_mutate.exfat_free_clusters(m, &strm);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // Host tests for the exFAT directory ABI (path resolution, mkdir, rmdir).
    // The fakes stand in for every cross-module symbol the ABI reaches through
    // fs_api.zig: a scripted directory-image tree resolves paths, a flat byte disk
    // backs the sector primitives, and the counters record what mkdir and rmdir
    // did on the way.

    const fs = @import("root.zig");
    const dir_abi = fs.exfat_dir;

    const ut_ok: u16 = c.ra8_ok;
    const ut_err_invalid_arg: u16 = c.ra8_err_invalid_arg;
    const ut_err_not_found: u16 = c.ra8_err_not_found;
    const ut_err_no_mem: u16 = c.ra8_err_no_mem;
    const err_io: u16 = c.ra8_err_not_supported; // ra8_err_io no longer exists post-port; knob-injection tests need rework regardless
    const ut_err_exists: u16 = c.ra8_err_exists;
    const ut_err_not_empty: u16 = c.ra8_err_not_empty;
    const ut_err_protocol: u16 = c.ra8_err_protocol_error;

    const ut_entry_bytes: usize = @intCast(c.exfat_entry_bytes);
    const ut_name_cap: u32 = @intCast(c.exfat_name_cap);
    const ut_set_max: u32 = @intCast(c.exfat_set_max_entries);
    const ut_name_per_entry: u32 = @intCast(c.exfat_name_per_entry);
    const ut_max_set_bytes: u32 = @intCast(c.exfat_max_set_bytes);
    const ut_sector_max: usize = @intCast(c.ra8_fs_sector_max);

    const ut_entry_file: u8 = @intCast(c.exfat_entry_file);
    const ut_entry_stream: u8 = @intCast(c.exfat_entry_stream);
    const ut_entry_eod: u8 = @intCast(c.exfat_entry_eod);
    const ut_inuse_bit: u8 = @intCast(c.exfat_inuse_bit);
    const ut_attr_directory: u8 = @intCast(c.exfat_attr_directory);

    const ut_off_file_attr: usize = @intCast(c.exfat_off_file_attr);
    const ut_off_file_secnt: usize = @intCast(c.exfat_off_file_secnt);
    const ut_off_file_csum: usize = @intCast(c.exfat_off_file_csum);
    const ut_strm_off_flags: usize = @intCast(c.exfat_strm_off_flags);
    const ut_strm_off_nlen: usize = @intCast(c.exfat_strm_off_nlen);
    const ut_off_strm_hash: usize = @intCast(c.exfat_off_strm_hash);
    const ut_off_strm_valid: usize = @intCast(c.exfat_off_strm_valid);
    const ut_strm_off_clus: usize = @intCast(c.exfat_strm_off_clus);
    const ut_strm_off_dlen: usize = @intCast(c.exfat_strm_off_dlen);
    const ut_name_off: usize = @intCast(c.exfat_name_off);
    const ut_first_data: u32 = @intCast(c.cluster_first_data);

    const ut_entry_name: u8 = 0xC1;
    const entry_bitmap: u8 = @intCast(c.exfat_entry_bitmap);
    const ut_secflag_alloc: u8 = @intCast(c.exfat_secflag_alloc);
    const err_not_supported: u16 = c.ra8_err_not_supported;
    const bps: u32 = 512;
    const spc: u32 = 1; // one sector per cluster: cluster N maps to one LBA
    const root_cluster: u32 = 2;
    const data_start_lba: u64 = 64;

    // Scripted directory tree on a real disk backend

    const fat_lba: u64 = 4;
    const fat_secs: u64 = 1;

    var disk: [128][ut_sector_max]u8 = undefined;
    var m0: c.FsMount = undefined;

    fn clusLba(clus: u32) usize {
        return @intCast(data_start_lba + (clus - ut_first_data) * spc);
    }

    fn ut_wr32(p: []u8, at: usize, v: u32) void {
        p[at] = @truncate(v);
        p[at + 1] = @truncate(v >> 8);
        p[at + 2] = @truncate(v >> 16);
        p[at + 3] = @truncate(v >> 24);
    }

    /// Lay one real directory-entry set (File + Stream + one Name) for `name`
    /// at `slot` of `clus`. The rest of the disk reads as zero, which the walk
    /// sees as EOD, so every directory is a single-cluster image.
    fn laySet(clus: u32, slot: usize, name: []const u8, attr: u8, first: u32, live: bool) void {
        // Deletion is the File entry's in-use bit only: secondaries keep their
        // type codes (0xC0/0xC1 carry the secondary category, not an in-use bit).
        const base = slot * ut_entry_bytes;
        const buf = &disk[clusLba(clus)];
        buf[base] = if (live) ut_entry_file else (ut_entry_file & ~ut_inuse_bit);
        buf[base + 1] = 2; // SecondaryCount: stream + one Name entry
        buf[base + ut_off_file_attr] = attr;
        const s = base + ut_entry_bytes;
        buf[s] = ut_entry_stream;
        buf[s + ut_strm_off_flags] = @intCast(c.exfat_secflag_no_fat);
        buf[s + ut_strm_off_nlen] = @intCast(name.len);
        ut_wr32(buf[s..], ut_strm_off_clus, first);
        ut_wr32(buf[s..], ut_strm_off_dlen, 0);
        const n = base + 2 * ut_entry_bytes;
        buf[n] = ut_entry_name;
        for (name, 0..) |ch, i| buf[n + ut_name_off + i * 2] = ch;
        buf[n + ut_name_off + name.len * 2] = 0xFF;
        buf[n + ut_name_off + name.len * 2 + 1] = 0xFF;
    }

    var slot_n: [64]usize = @splat(0);

    fn addSlot(cluster: u32, name: []const u8, attr: u8, first: u32, live: bool) void {
        laySet(cluster, slot_n[cluster], name, attr, first, live);
        slot_n[cluster] += 3;
    }

    /// Lay the $Bitmap metadata set at the root's next slot: one single-slot
    /// primary entry whose FirstCluster/DataLength pair lives at the stream
    /// offsets, with the bitmap image itself at cluster `bmp_clus`. Its first
    /// two bits come up set: cluster 2 is the root, cluster 3 the bitmap.
    fn layBitmapRoot(bmp_clus: u32, len: u32) void {
        const slot = slot_n[root_cluster];
        slot_n[root_cluster] += 1;
        const base = slot * ut_entry_bytes;
        const buf = &disk[clusLba(root_cluster)];
        buf[base] = entry_bitmap | ut_inuse_bit;
        ut_wr32(buf[base..], ut_strm_off_clus, bmp_clus);
        ut_wr32(buf[base..], ut_strm_off_dlen, len);
        disk[clusLba(bmp_clus)][0] = 0x03;
    }

    /// A directory set carries a nonzero DataLength: free_clusters sizes the
    /// run from it, so rmdir tests lay directories with a real length.
    fn layDir(clus: u32, slot: usize, name: []const u8, first: u32, live: bool) void {
        laySet(clus, slot, name, ut_attr_directory, first, live);
        const buf = &disk[clusLba(clus)];
        ut_wr32(buf[slot * ut_entry_bytes + ut_entry_bytes ..], ut_strm_off_dlen, bps * spc);
    }

    fn testReadBackend(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]u8) u16 {
        _ = .{ ctx, count };
        if (lba >= fat_lba and lba < fat_lba + fat_secs) {
            // Zero FAT: no chains; walks end at each cluster's EOD.
            @memset(buf[0..sector_max], 0);
            return 0;
        }
        if (lba == fail_read_lba) return err_not_supported;
        if (lba >= disk.len) return ut_err_not_found;
        @memcpy(buf[0..sector_max], &disk[@intCast(lba)]);
        return 0;
    }

    fn testWriteBackend(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]const u8) u16 {
        _ = .{ ctx, count };
        if (lba == fail_write_lba) return err_not_supported;
        if (lba >= disk.len) return ut_err_not_found;
        @memcpy(&disk[@intCast(lba)], buf[0..sector_max]);
        return 0;
    }

    fn mkMount() c.FsMount {
        var m: c.FsMount = .{};
        m.count_of_clusters = 64;
        m.bytes_per_sector = bps;
        m.sectors_per_cluster = spc;
        m.root_cluster = root_cluster;
        m.first_data_lba = data_start_lba;
        m.first_fat_lba = fat_lba;
        m.fat_size_sectors = fat_secs;
        m.num_fats = 1;
        // The real IO path fail-closes on a null backend (not_supported), so
        // every mount carries the scripted one the stub-era seams replaced.
        m.backend.read_block = testReadBackend;
        m.backend.write_block = testWriteBackend;
        return m;
    }

    fn resetFs() void {
        disk = @splat(@splat(0));
        slot_n = @splat(0);
        m0 = mkMount();
        find_err = 0;
        find_set_err = 0;
        next_err = 0;
        space_err = 0;
        wdir_err = 0;
        wdir_count = 0;
        mark_count = 0;
        clear_count = 0;
        hint_count = 0;
        drop_count = 0;
        free_count = 0;
        scan_free = 9;
        space_clus = root_cluster;
        space_idx = 2;
        fail_read_lba = no_lba;
        fail_write_lba = no_lba;
    }

    fn stdImage(cluster: u32) void {
        _ = cluster; // a zeroed cluster already reads as EOD-only
    }

    // Recorded calls.
    var mark_count: u32 = 0;
    var mark_lba: u64 = 0;
    var mark_clus: u32 = 0;
    var clear_count: u32 = 0;
    var clear_lba: u64 = 0;
    var clear_clus: u32 = 0;
    var hint_count: u32 = 0;
    var hint_clus: u32 = 0;
    var wdir_count: u32 = 0;
    var wdir_cluster: [8]u32 = undefined;
    var wdir_index: [8]u32 = undefined;
    var wdir_clus_field: [8]u32 = undefined;
    var wdir_entry0: [8]u8 = undefined;
    var wdir_set: [8][ut_max_set_bytes]u8 = undefined;
    var wdir_bytes: [8]u32 = undefined;
    var wdir_err: u16 = 0;
    var drop_count: u32 = 0;
    var drop_n: u32 = 0;
    var free_count: u32 = 0;
    var free_clus: u32 = 0;
    var scan_free: u32 = 9;
    var space_clus: u32 = 0;
    var space_idx: u32 = 0;
    var find_err: u16 = 0;
    var find_set_err: u16 = 0;
    var next_err: u16 = 0;
    var space_err: u16 = 0;

    // Scripted-backend failure injection: the given LBA's next read or write
    // reports not_supported, everything else passes.
    const no_lba: u64 = std.math.maxInt(u64);
    var fail_read_lba: u64 = no_lba;
    var fail_write_lba: u64 = no_lba;

    fn ut_rd32(p: []const u8, off: usize) u32 {
        return std.mem.readInt(u32, p[off..][0..4], .little);
    }

    // Fakes

    // Tests

    test "resolve_parent walks components and hands back parent plus leaf" {
        resetFs();
        stdImage(5);
        stdImage(6);
        addSlot(root_cluster, "a", ut_attr_directory, 5, true);
        addSlot(5, "b", ut_attr_directory, 6, true);
        var parent: c.ExfatDir = undefined;
        var leaf: ?[*:0]const u8 = null;
        try std.testing.expectEqual(ut_ok, dir_abi.exfat_resolve_parent(&m0, "/a/b/leaf.txt", &parent, &leaf));
        try std.testing.expectEqual(@as(u32, 6), parent.cluster);
        try std.testing.expectEqualStrings("leaf.txt", std.mem.span(@as([*:0]const u8, @ptrCast(leaf))));
    }

    test "resolve_parent refuses a file as an intermediate component" {
        resetFs();
        addSlot(root_cluster, "f", 0x20, 5, true);
        var parent: c.ExfatDir = undefined;
        var leaf: ?[*:0]const u8 = null;
        try std.testing.expectEqual(ut_err_invalid_arg, dir_abi.exfat_resolve_parent(&m0, "/f/x", &parent, &leaf));
    }

    test "resolve_parent reports a missing component and a too-deep path" {
        resetFs();
        var parent: c.ExfatDir = undefined;
        var leaf: ?[*:0]const u8 = null;
        try std.testing.expectEqual(ut_err_not_found, dir_abi.exfat_resolve_parent(&m0, "/nope/x", &parent, &leaf));
        // Too deep: one component past the path-depth cap. The chain is laid
        // out in full so the walk fails on depth, not on a missing entry.
        laySet(root_cluster, 0, "a", ut_attr_directory, 5, true);
        var cl: u32 = 5;
        while (cl < 5 + 32) : (cl += 1) laySet(cl, 0, "a", ut_attr_directory, cl + 1, true);
        const deep = "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a" ++ "/a";
        try std.testing.expectEqual(ut_err_invalid_arg, dir_abi.exfat_resolve_parent(&m0, deep, &parent, &leaf));
    }

    test "resolve_dir answers the root, a nested dir, and a trailing slash" {
        resetFs();
        stdImage(5);
        addSlot(root_cluster, "a", ut_attr_directory, 5, true);
        var out: c.ExfatDir = undefined;
        try std.testing.expectEqual(ut_ok, dir_abi.exfat_resolve_dir(&m0, "/", &out));
        try std.testing.expectEqual(root_cluster, out.cluster);
        try std.testing.expectEqual(ut_ok, dir_abi.exfat_resolve_dir(&m0, "/a", &out));
        try std.testing.expectEqual(@as(u32, 5), out.cluster);
        try std.testing.expectEqual(ut_ok, dir_abi.exfat_resolve_dir(&m0, "/a/", &out));
        try std.testing.expectEqual(@as(u32, 5), out.cluster);
    }

    test "lookup resolves and finds, but the root is not an entry set" {
        resetFs();
        stdImage(5);
        addSlot(root_cluster, "a", ut_attr_directory, 5, true);
        addSlot(5, "one", 0x20, 7, true);
        var strm: [ut_entry_bytes]u8 = undefined;
        var attr: u8 = 0;
        try std.testing.expectEqual(ut_ok, dir_abi.exfat_lookup(&m0, "/a/one", &strm, &attr));
        try std.testing.expectEqual(@as(u32, 7), ut_rd32(&strm, ut_strm_off_clus));
        try std.testing.expectEqual(ut_err_invalid_arg, dir_abi.exfat_lookup(&m0, "/", &strm, &attr));
    }

    test "enter rejects a name over the unit cap through the no_mem path" {
        resetFs();
        const long_name: [65]u8 = @splat('x');
        var path_buf: [80]u8 = undefined;
        const path = blk: {
            const pl = std.fmt.bufPrint(&path_buf, "/{s}/y", .{long_name}) catch unreachable;
            path_buf[pl.len] = 0;
            break :blk path_buf[0..pl.len :0];
        };
        var parent: c.ExfatDir = undefined;
        var leaf: ?[*:0]const u8 = null;
        try std.testing.expectEqual(ut_err_invalid_arg, dir_abi.exfat_resolve_parent(&m0, path, &parent, &leaf));
    }

    test "zero_cluster zeroes every sector of the cluster" {
        resetFs();
        const lba = data_start_lba + @as(u64, 9 - ut_first_data) * spc;
        try std.testing.expectEqual(ut_ok, dir_abi.exfat_zero_cluster(&m0, 9));
        try std.testing.expectEqual(@as(u8, 0), disk[@intCast(lba)][0]);
        try std.testing.expectEqual(@as(u8, 0), disk[@intCast(lba + 1)][ut_sector_max - 1]);
    }

    test "seal_cluster rewrites EOD markers as deleted File entries" {
        resetFs();
        const lba = data_start_lba + @as(u64, 9 - ut_first_data) * spc;
        disk[@intCast(lba)][0] = ut_entry_eod;
        disk[@intCast(lba)][32] = ut_entry_eod;
        disk[@intCast(lba)][64] = ut_entry_file | ut_inuse_bit; // live entry: untouched
        try std.testing.expectEqual(ut_ok, dir_abi.exfat_seal_cluster(&m0, 9));
        try std.testing.expectEqual(ut_entry_file & ~ut_inuse_bit, disk[@intCast(lba)][0]);
        try std.testing.expectEqual(ut_entry_file & ~ut_inuse_bit, disk[@intCast(lba)][32]);
        try std.testing.expectEqual(ut_entry_file | ut_inuse_bit, disk[@intCast(lba)][64]);
    }

    test "mkdir links a directory set with the cluster, allocation length and checksum" {
        resetFs();
        layBitmapRoot(3, 8);
        try std.testing.expectEqual(ut_ok, dir_abi.exfat_mkdir(&m0, "/newdir"));
        // The parent's free run starts past the $Bitmap entry: slot 1, not 0.
        const root_lba = clusLba(root_cluster);
        try std.testing.expectEqual(ut_entry_file | ut_inuse_bit, disk[root_lba][1 * ut_entry_bytes]);
        const s = 2 * ut_entry_bytes;
        try std.testing.expectEqual(@as(u32, 4), ut_rd32(disk[root_lba][s..], ut_strm_off_clus));
        try std.testing.expectEqual(@as(u32, bps * spc), ut_rd32(disk[root_lba][s..], ut_off_strm_valid));
        try std.testing.expectEqual(@as(u32, bps * spc), ut_rd32(disk[root_lba][s..], ut_strm_off_dlen));
        // The allocator marked the new cluster: bits for clusters 2, 3 and 4.
        try std.testing.expectEqual(@as(u8, 0b0000_0111), disk[clusLba(3)][0]);
    }

    test "mkdir set bytes: attribute, secondary count, name units, checksum" {
        resetFs();
        layBitmapRoot(3, 8);
        try std.testing.expectEqual(ut_ok, dir_abi.exfat_mkdir(&m0, "/sub"));
        const set = disk[clusLba(root_cluster)][1 * ut_entry_bytes ..][0 .. 3 * ut_entry_bytes];
        try std.testing.expectEqual(ut_entry_file | ut_inuse_bit, set[0]);
        try std.testing.expectEqual(@as(u8, 2), set[ut_off_file_secnt]); // File + Stream + 1 Name
        try std.testing.expectEqual(@as(u16, ut_attr_directory), std.mem.readInt(u16, set[ut_off_file_attr..][0..2], .little));
        const strm = set[ut_entry_bytes..];
        try std.testing.expectEqual(ut_entry_stream, strm[0]);
        try std.testing.expectEqual(ut_secflag_alloc, strm[ut_strm_off_flags]); // alloc possible, no FAT chain
        try std.testing.expectEqual(@as(u8, 3), strm[ut_strm_off_nlen]);
        try std.testing.expectEqual(@as(u16, 0x382E), std.mem.readInt(u16, strm[ut_off_strm_hash..][0..2], .little));
        try std.testing.expectEqual(@as(u32, bps * spc), ut_rd32(strm, ut_off_strm_valid));
        try std.testing.expectEqual(@as(u32, bps * spc), ut_rd32(strm, ut_strm_off_dlen));
        const name_e = set[2 * ut_entry_bytes ..];
        try std.testing.expectEqual(ut_entry_name, name_e[0]);
        try std.testing.expectEqual(@as(u16, 's'), std.mem.readInt(u16, name_e[ut_name_off..][0..2], .little));
        try std.testing.expectEqual(@as(u16, 'u'), std.mem.readInt(u16, name_e[ut_name_off + 2 ..][0..2], .little));
        try std.testing.expectEqual(@as(u16, 'b'), std.mem.readInt(u16, name_e[ut_name_off + 4 ..][0..2], .little));
        // The on-disk SetChecksum matches the on-disk set: zero the field and
        // re-derive it with the real checksum builder.
        var probe: [3 * ut_entry_bytes]u8 = undefined;
        @memcpy(&probe, set);
        const expect_csum = std.mem.readInt(u16, set[ut_off_file_csum..][0..2], .little);
        probe[ut_off_file_csum] = 0;
        probe[ut_off_file_csum + 1] = 0;
        try std.testing.expectEqual(expect_csum, fs.exfat_write.exfat_set_checksum(&probe, probe.len));
    }

    test "mkdir refuses the root, an over-long name, and an existing name" {
        resetFs();
        addSlot(root_cluster, "dup", 0x20, 7, true);
        try std.testing.expectEqual(ut_err_invalid_arg, dir_abi.exfat_mkdir(&m0, "/"));
        const long_name: [65]u8 = @splat('y');
        var path_buf: [80]u8 = undefined;
        const path = blk: {
            const pl = std.fmt.bufPrint(&path_buf, "/{s}", .{long_name}) catch unreachable;
            path_buf[pl.len] = 0;
            break :blk path_buf[0..pl.len :0];
        };
        try std.testing.expectEqual(ut_err_invalid_arg, dir_abi.exfat_mkdir(&m0, path));
        try std.testing.expectEqual(ut_err_exists, dir_abi.exfat_mkdir(&m0, "/dup"));
    }

    test "mkdir rolls the allocated cluster back when the set write fails" {
        resetFs();
        layBitmapRoot(3, 8);
        fail_write_lba = clusLba(root_cluster); // the parent slot write is the one that fails
        try std.testing.expectEqual(err_not_supported, dir_abi.exfat_mkdir(&m0, "/late"));
        // The cluster came back: the bitmap holds only the root and $Bitmap bits.
        try std.testing.expectEqual(@as(u8, 0b0000_0011), disk[clusLba(3)][0]);
        // And the parent holds nothing new.
        try std.testing.expectEqual(@as(u8, 0), disk[clusLba(root_cluster)][1 * ut_entry_bytes]);
    }

    test "rmdir retires the set and frees the cluster of an empty directory" {
        resetFs();
        addSlot(root_cluster, "a", ut_attr_directory, 5, true);
        layDir(5, 0, "empty", 6, true);
        layBitmapRoot(3, 8);
        disk[clusLba(3)][0] |= 0x10; // cluster 6 starts allocated
        try std.testing.expectEqual(ut_ok, dir_abi.exfat_rmdir(&m0, "/a/empty"));
        // The victim's set is retired in place: the in-use bit goes off every entry.
        const victim_lba = clusLba(5);
        try std.testing.expectEqual(ut_entry_file & ~ut_inuse_bit, disk[victim_lba][0]);
        try std.testing.expectEqual(ut_entry_stream & ~ut_inuse_bit, disk[victim_lba][ut_entry_bytes]);
        try std.testing.expectEqual(ut_entry_name & ~ut_inuse_bit, disk[victim_lba][2 * ut_entry_bytes]);
        // The parent's own set still lives.
        try std.testing.expectEqual(ut_entry_file | ut_inuse_bit, disk[clusLba(root_cluster)][0]);
        // And cluster 6 is free again.
        try std.testing.expectEqual(@as(u8, 0b0000_0011), disk[clusLba(3)][0]);
    }

    test "rmdir refuses a directory that still holds a live entry" {
        resetFs();
        stdImage(5);
        stdImage(7);
        addSlot(root_cluster, "a", ut_attr_directory, 5, true);
        addSlot(5, "full", ut_attr_directory, 7, true);
        addSlot(7, "keep.txt", 0x20, 12, true);
        try std.testing.expectEqual(ut_err_not_empty, dir_abi.exfat_rmdir(&m0, "/a/full"));
        try std.testing.expectEqual(@as(u32, 0), drop_count);
        try std.testing.expectEqual(@as(u32, 0), free_count);
    }

    test "rmdir discounts deleted remnants and stops at the run's end" {
        resetFs();
        addSlot(root_cluster, "a", ut_attr_directory, 5, true);
        layDir(5, 0, "tidy", 8, true);
        addSlot(8, "gone.txt", 0x20, 12, false); // a deleted remnant in the victim
        layBitmapRoot(3, 8);
        disk[clusLba(3)][0] |= 0x40; // cluster 8 starts allocated
        try std.testing.expectEqual(ut_ok, dir_abi.exfat_rmdir(&m0, "/a/tidy"));
        try std.testing.expectEqual(ut_entry_file & ~ut_inuse_bit, disk[clusLba(5)][0]);
        try std.testing.expectEqual(@as(u8, 0b0000_0011), disk[clusLba(3)][0]);
    }

    test "rmdir refuses the root, a file, and propagates lookup failures" {
        resetFs();
        addSlot(root_cluster, "f.txt", 0x20, 12, true);
        layBitmapRoot(3, 8);
        disk[clusLba(3)][1] |= 0x04; // cluster 12 (bit index 10) starts allocated
        try std.testing.expectEqual(ut_err_invalid_arg, dir_abi.exfat_rmdir(&m0, "/"));
        try std.testing.expectEqual(ut_err_invalid_arg, dir_abi.exfat_rmdir(&m0, "/f.txt"));
        // A backend failure inside the lookup propagates: the root's sector won't read.
        fail_read_lba = clusLba(root_cluster);
        try std.testing.expectEqual(err_not_supported, dir_abi.exfat_rmdir(&m0, "/gone"));
        fail_read_lba = no_lba;
        // Nothing was freed or dropped: the file's bit still set, the set still live.
        try std.testing.expectEqual(@as(u8, 0x04), disk[clusLba(3)][1]);
        try std.testing.expectEqual(@as(u8, 0b0000_0011), disk[clusLba(3)][0]);
        try std.testing.expectEqual(ut_entry_file | ut_inuse_bit, disk[clusLba(root_cluster)][0]);
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};
