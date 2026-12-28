//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Directory write-path helpers for FAT: the port of the static slice of
//! sibling modules that derives a unique 8.3 alias for a long
//! name and advances a reserved-slot cursor across a directory.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_dir_run = @import("ra8_fs_dir_run.zig");
const fs_dir_walk = @import("ra8_fs_dir_walk.zig");
const fs_fat_bytes = @import("ra8_fs_fat_bytes.zig");
const fs_fat_entry = @import("ra8_fs_fat_entry.zig");
const fs_fat_fileio = @import("ra8_fs_fat_fileio.zig");
const fs_free_chain = @import("ra8_fs_free_chain.zig");
const fs_lfn = @import("ra8_fs_lfn.zig");
const fs_lfn_find = @import("ra8_fs_lfn_find.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");

const ok: u16 = c.ra8_ok;
const err_not_found: u16 = c.ra8_err_not_found;
const err_no_mem: u16 = c.ra8_err_no_mem;
const entry_bytes: u32 = c.ra8_fs_dir_entry_bytes;
const alias_tail_max: u32 = @intCast(c.lfn_alias_tail_max);

/// Probe alias bases in tail order until one finds no directory entry,
/// bounded by `lfn_alias_tail_max` (NASA Power of 10 Rule 2). Exhausting
/// the bound needs a million aliases on one basis name; the bound's honest
/// failure answer is `no_mem`, not a hang.
pub fn alias_unique(m: *const c.FsMount, loc: *const c.DirLoc, leaf: [*]const u16, n: u32, out11: [*]u8) u16 {
    var lba: u64 = 0;
    var off: u32 = 0;
    var entry: [entry_bytes]u8 = @splat(0);
    var tail: u32 = 1;
    while (tail <= alias_tail_max) : (tail += 1) {
        fs_lfn.lfn_alias_basis(leaf, n, tail, out11);
        const err = fs_lfn_find.dir_find(m, loc, out11, &lba, &off, &entry);
        if (err == err_not_found) {
            return ok;
        }
        if (err != ok) {
            return err;
        }
    }
    return err_no_mem;
}

/// Advance a reserved-slot cursor to the next slot, rolling over through
/// `dir_walk_next_sector` at the sector's end: the finished sector is
/// written back before the walk moves on, and the new sector is read in.
/// The walk running off the directory answers `no_mem`.
pub fn slot_advance(m: *const c.FsMount, cur: *c.DirSlot, buf: [*]u8, lba_io: *u64) u16 {
    cur.*.ent += 1;
    if (cur.*.ent < fs_prim.dir_eps(m)) {
        return ok;
    }
    var err = fs_prim.write_sector(m, lba_io.*, buf);
    if (err != ok) {
        return err;
    }
    var eod: u8 = 0;
    err = fs_dir_walk.dir_walk_next_sector(m, &cur.*.w, &eod);
    if (err != ok) {
        return err;
    }
    if (eod != 0) {
        return err_no_mem;
    }
    cur.*.ent = 0;
    lba_io.* = cur.*.w.cur_lba;
    return fs_prim.read_sector(m, lba_io.*, buf);
}

const fs_fat_state = @import("ra8_fs_fat_state.zig");

/// Append one zeroed cluster to a directory's chain: walk to the chain's
/// last cluster with the shared directory iterator (its cycle guard comes
/// along), allocate a fresh cluster, zero every sector of it so it reads as
/// end-of-directory, and only then link it in. A FAT12/16 volume root has no
/// chain to extend and is refused. On failure the fresh cluster is freed,
/// so nothing is left allocated but unreferenced.
pub fn dir_grow(m: *const c.FsMount, loc: *const c.DirLoc) u16 {
    if (loc.*.is_root != 0 and m.*.type != c.ra8_fs_type_fat32) {
        return err_no_mem;
    }
    var w: c.DirWalk = .{};
    fs_dir_walk.dir_walk_init_loc(m, loc, &w);
    var last: u32 = w.cluster;
    var eod: u8 = 0;
    while (eod == 0) {
        last = w.cluster;
        const werr = fs_dir_walk.dir_walk_next_sector(m, &w, &eod);
        if (werr != ok) {
            return werr;
        }
    }
    var fresh: u32 = 0;
    var err = fs_fat_fileio.alloc_eoc_cluster(m, &fresh);
    if (err != ok) {
        return err;
    }
    const base = fs_fat_entry.cluster_to_lba(m, fresh);
    var s: u32 = 0;
    while (s < m.*.sectors_per_cluster) : (s += 1) {
        err = fs_prim.write_sector(m, base + s, &fs_fat_state.zero_sector);
        if (err != ok) {
            _ = fs_free_chain.free_chain(m, fresh);
            return err;
        }
    }
    err = fs_fat_entry.fat_set(m, last, fresh);
    if (err != ok) {
        _ = fs_free_chain.free_chain(m, fresh);
        return err;
    }
    return ok;
}

// Reserve / commit: planning and writing a new entry's run of slots.

const err_invalid_arg: u16 = c.ra8_err_invalid_arg;
const chars_per_ent: u32 = @intCast(c.lfn_chars_per_ent);
/// Growth-retry cap: the longest run this code asks for is 21 slots, the
/// smallest cluster mounted is 16 slots, so two grows always suffice and the
/// third attempt is slack (ported with the reserve that uses it; the C enum
/// was local to sibling modules).
const grow_max: u32 = 3;

const lfn = @import("ra8_fs_lfn.zig");

/// Decide where a new entry's run goes: classify the leaf name (an 8.3 name
/// packs directly, a long name gets a unique generated alias and a chain of
/// LFN slots), then find a free run, growing the directory and retrying up
/// to the growth cap before reporting the directory full.
pub fn dir_reserve(m: *const c.FsMount, loc: *const c.DirLoc, leaf: [*:0]const u8, out: *c.DirInsert) u16 {
    out.*.lfn_entries = 0;
    out.*.nunits = 0;
    const kind = lfn.name_classify(leaf, &out.*.units, &out.*.nunits, &out.*.name83, &out.*.ntres);
    if (kind == c.name_kind_invalid) return err_invalid_arg;
    var need: u32 = 1;
    if (kind == c.name_kind_long) {
        const aerr = alias_unique(m, loc, &out.*.units, out.*.nunits, &out.*.name83);
        if (aerr != ok) return aerr;
        out.*.ntres = 0; // the chain carries the case; the alias is upper-case
        // Groups of THIRTEEN CODE UNITS: the slot's capacity.
        out.*.lfn_entries = @intCast((out.*.nunits + chars_per_ent - 1) / chars_per_ent);
        need = @as(u32, out.*.lfn_entries) + 1;
    }
    var attempt: u32 = 0;
    while (attempt <= grow_max) : (attempt += 1) {
        const ferr = fs_dir_run.dir_find_free_run(m, loc, need, &out.*.start);
        if (ferr != err_no_mem) return ferr;
        if (attempt == grow_max) break; // growing again would only link a cluster nothing then uses
        const gerr = dir_grow(m, loc);
        if (gerr != ok) return gerr;
    }
    return err_no_mem;
}

/// Write the reserved run: each LFN slot filled from the name's code units,
/// then the 8.3 entry from the caller's template with the packed name and
/// NTRes overlaid, reporting where the 8.3 entry landed.
pub fn dir_commit(m: *const c.FsMount, plan: *const c.DirInsert, tmpl: [*]const u8, out_lba: *u64, out_off: *u32) u16 {
    const nlen: u32 = if (plan.*.lfn_entries != 0) plan.*.nunits else 0;
    const csum = lfn.sfn_checksum(&plan.*.name83);
    const total: u32 = @as(u32, plan.*.lfn_entries) + 1;
    var cur: c.DirSlot = plan.*.start;
    var lba: u64 = cur.w.cur_lba;
    const buf: [*]u8 = fs_fat_bytes.sec_walk();
    var err = fs_prim.read_sector(m, lba, buf);
    if (err != ok) return err;
    var i: u32 = 0;
    while (i < total) : (i += 1) {
        const slot: [*]u8 = buf + @as(usize, cur.ent) * @as(usize, entry_bytes);
        if (i < plan.*.lfn_entries) {
            lfn.lfn_fill_slot(slot, &plan.*.units, nlen, @as(u32, plan.*.lfn_entries) - i, i == 0, csum);
        } else {
            fs_prim.byte_copy(slot, tmpl, entry_bytes);
            fs_prim.byte_copy(slot + @as(u32, @intCast(c.dir_off_name)), &plan.*.name83, @intCast(c.dir_name_field_len));
            slot[@intCast(c.dir_off_ntres)] = plan.*.ntres;
            out_lba.* = lba;
            out_off.* = cur.ent * entry_bytes;
        }
        if (i + 1 < total) {
            err = slot_advance(m, &cur, buf, &lba);
            if (err != ok) return err;
        }
    }
    return fs_prim.write_sector(m, lba, buf);
}
