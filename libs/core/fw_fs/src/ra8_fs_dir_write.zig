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

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // Contract tests for the directory write-path helpers
    // (`ra8_fs_dir_write.zig`): alias probing stops at the first basis
    // with no directory entry, propagates backend errors, and honours the
    // Rule 2 tail bound; the slot cursor advances inside a sector without
    // touching the disk and rolls over with one write-back, one walk step,
    // and one read, answering no_mem when the walk runs off the directory.

    const fs = @import("root.zig");
    const fake = @import("fs_walker_fake.zig");
    const write = fs.dir_write;

    const ut_ok: u16 = c.ra8_ok;
    const ut_err_no_mem: u16 = c.ra8_err_no_mem;
    const err_protocol: u16 = c.ra8_err_protocol_error;
    const ut_entry_bytes: u32 = c.ra8_fs_dir_entry_bytes;

    fn setup() *const c.FsMount {
        fake.reset(c.ra8_fs_type_fat16);
        fake.dir_lba = fake.walk_lba;
        fake.walk_fixed = 2;
        return fake.mount();
    }

    test "alias probing stops at the first basis with no entry" {
        const m = setup();
        var loc: c.DirLoc = .{};
        loc.is_root = 1;
        var out11: [ut_entry_bytes]u8 = @splat(0);
        // the alias probe runs the real find over the served sector, which
        // holds no "ALIAS TXT" entry, so the first basis answers unique
        const leaf = [_]u16{ 'a', 'l', 'i', 'a', 's', '.', 't', 'x', 't' };
        try std.testing.expectEqual(ut_ok, write.alias_unique(m, &loc, &leaf, leaf.len, &out11));
    }

    test "alias probing propagates a backend error" {
        const m = setup();
        var loc: c.DirLoc = .{};
        loc.is_root = 1;
        var out11: [ut_entry_bytes]u8 = @splat(0);
        fake.sector_read_err = err_protocol; // the alias probe's read fails
        const leaf = [_]u16{ 'a', 'l', 'i', 'a', 's', '.', 't', 'x', 't' };
        try std.testing.expectEqual(err_protocol, write.alias_unique(m, &loc, &leaf, leaf.len, &out11));
    }

    test "the slot cursor advances inside the sector without touching the disk" {
        const m = setup();
        var cur: c.DirSlot = .{};
        var buf: [512]u8 = @splat(0);
        var lba: u64 = fake.dir_lba;
        fake.sector_written = null;
        cur.ent = 5;
        try std.testing.expectEqual(ut_ok, write.slot_advance(m, &cur, &buf, &lba));
        try std.testing.expectEqual(@as(u32, 6), cur.ent);
        try std.testing.expect(fake.sector_written == null);
    }

    test "the slot cursor rolls over with one write, one walk step, one read" {
        const m = setup();
        var cur: c.DirSlot = .{};
        var buf: [512]u8 = @splat(0);
        var lba: u64 = fake.dir_lba;
        fake.sector_written = null;
        cur.ent = 15;
        cur.w.is_root_fixed = true;
        cur.w.fixed_remaining = 2;
        cur.w.cur_lba = fake.dir_lba;
        try std.testing.expectEqual(ut_ok, write.slot_advance(m, &cur, &buf, &lba));
        try std.testing.expectEqual(@as(u32, 0), cur.ent);
        try std.testing.expectEqual(fake.dir_lba, fake.sector_written.?);
        try std.testing.expectEqual(fake.dir_lba + 1, lba);
    }

    test "a rollover off the directory's end answers no_mem" {
        const m = setup();
        var cur: c.DirSlot = .{};
        var buf: [512]u8 = @splat(0);
        var lba: u64 = fake.dir_lba;
        cur.ent = 15;
        cur.w.is_root_fixed = true;
        cur.w.fixed_remaining = 0;
        cur.w.cur_lba = fake.dir_lba;
        try std.testing.expectEqual(ut_err_no_mem, write.slot_advance(m, &cur, &buf, &lba));
    }

    test "a FAT12/16 fixed root refuses to grow" {
        const m = setup();
        var loc: c.DirLoc = .{};
        loc.is_root = 1;
        try std.testing.expectEqual(ut_err_no_mem, write.dir_grow(m, &loc));
    }

    test "grow appends one zeroed cluster at the chain's end" {
        const m = setup();
        var loc: c.DirLoc = .{};
        loc.cluster = 11; // first_data_lba 1: cluster 11 -> lba 10 = walk_lba
        fake.fat[11] = 0xFFFF_FFF8; // the subdir chain (cluster 11) ends here (the fake FAT indexes by cluster)
        // Bind the mount so the next-free hint is the mount's own first data
        // cluster: the fresh cluster is whatever the alloc scan finds, and the
        // test asserts the link against that, not a constant some earlier
        // test's leaked hint used to hand over.
        defer _ = fs.alloc.alloc_state_release(m);
        fs.alloc.alloc_state_bind(m);
        try std.testing.expectEqual(ut_ok, write.dir_grow(m, &loc));
        // The zero write and the FAT link write both ran; sector_written holds the last one (the FAT write).
        try std.testing.expect(fake.sector_written != null);
        try std.testing.expectEqual(@as(u32, 2), fake.fat[11]); // the chain's end now points at the fresh cluster
        try std.testing.expect(fake.fat[2] >= 0xFFF8); // the fresh cluster ends the chain (FAT16 end-of-chain)
    }

    test "a failed FAT link leaves the returned error intact" {
        const m = setup();
        var loc: c.DirLoc = .{};
        loc.cluster = 11;
        fake.fat[11] = 0xFFFF_FFF8; // the subdir chain (cluster 11) ends here (the fake FAT indexes by cluster)
        fake.fat_set_err = ut_err_no_mem;
        try std.testing.expectEqual(ut_err_no_mem, write.dir_grow(m, &loc));
    }

    test "LFN legality refuses the control range, DEL, and the FAT illegal set" {
        const legal = fs.lfn.unit_is_lfn_legal;
        try std.testing.expect(!legal(0x00));
        try std.testing.expect(!legal(0x1F));
        try std.testing.expect(!legal(0x7F));
        for ([_]u16{ '"', '*', '/', ':', '<', '>', '?', '\\', '|' }) |ch| {
            try std.testing.expect(!legal(ch));
        }
    }

    test "LFN legality allows the characters VFAT deliberately allows" {
        const legal = fs.lfn.unit_is_lfn_legal;
        for ([_]u16{ ' ', '+', ',', ';', '=', '[', ']' }) |ch| {
            try std.testing.expect(legal(ch));
        }
    }

    test "LFN legality allows ordinary and non-ASCII units" {
        const legal = fs.lfn.unit_is_lfn_legal;
        try std.testing.expect(legal('a'));
        try std.testing.expect(legal('A'));
        try std.testing.expect(legal('0'));
        try std.testing.expect(legal(0xE9));
    }

    test "83 legality refuses the short-name exclusions and the ASCII cut" {
        const legal = fs.lfn.unit_is_83_legal;
        for ([_]u16{ '.', '+', ',', ';', '=', '[', ']', ' ', 0xE9 }) |ch| {
            try std.testing.expect(!legal(ch));
        }
    }

    test "83 legality allows ordinary name characters and pins the DEL fall-through" {
        const legal = fs.lfn.unit_is_83_legal;
        for ([_]u16{ 'a', 'A', '0', '9', '_', '-' }) |ch| {
            try std.testing.expect(legal(ch));
        }
        // DEL is excluded upstream by the LFN check (the documented precondition);
        // the port preserves the C fall-through so the two never disagree.
        try std.testing.expect(legal(0x7F));
    }

    test "to_upper folds lower-case ASCII and leaves the rest" {
        const up = fs.lfn.to_upper;
        try std.testing.expectEqual(@as(u8, 'A'), up('a'));
        try std.testing.expectEqual(@as(u8, 'Z'), up('z'));
        try std.testing.expectEqual(@as(u8, 'A'), up('A'));
        try std.testing.expectEqual(@as(u8, '0'), up('0'));
        try std.testing.expectEqual(@as(u8, 0xE9), up(0xE9));
    }

    test "name_is_83 refuses bad base and extension lengths" {
        const is83 = fs.lfn.name_is_83;
        const dot_txt = [_]u16{ '.', 't', 'x', 't' };
        try std.testing.expect(!is83(&dot_txt, 4)); // empty base
        const long_base = [_]u16{ 'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', '.', 'T', 'X', 'T' };
        try std.testing.expect(!is83(&long_base, 13)); // base 9
        const no_ext = [_]u16{ 'A', 'B', 'C', '.' };
        try std.testing.expect(!is83(&no_ext, 4)); // trailing dot
        const long_ext = [_]u16{ 'A', 'B', 'C', '.', 'A', 'B', 'C', 'D' };
        try std.testing.expect(!is83(&long_ext, 8)); // ext 4
    }

    test "name_is_83 accepts well-formed names and refuses illegal units" {
        const is83 = fs.lfn.name_is_83;
        const abc = [_]u16{ 'A', 'B', 'C', '.', 'T', 'X', 'T' };
        try std.testing.expect(is83(&abc, 7));
        const img = [_]u16{ 'I', 'M', 'G', '_', '0', '1' };
        try std.testing.expect(is83(&img, 6)); // no dot
        const plus = [_]u16{ 'A', 'B', '+', 'C', '.', 'T', 'X', 'T' };
        try std.testing.expect(!is83(&plus, 8)); // '+' needs a long name
    }

    test "case_kind maps all-lower and all-upper halves to NTRes flags" {
        const kind = fs.lfn.name_case_kind;
        var ntres: u8 = 0xFF;
        const upper = [_]u16{ 'A', 'B', 'C', '.', 'T', 'X', 'T' };
        try std.testing.expectEqual(c.name_kind_short, kind(&upper, 7, &ntres));
        try std.testing.expectEqual(@as(u8, 0), ntres);
        var ntres2: u8 = 0xFF;
        const lower = [_]u16{ 'a', 'b', 'c', '.', 't', 'x', 't' };
        try std.testing.expectEqual(c.name_kind_short, kind(&lower, 7, &ntres2));
        try std.testing.expectEqual(@as(u8, @intCast(c.ntres_base_lower | c.ntres_ext_lower)), ntres2);
    }

    test "case_kind refuses a mixed-case half" {
        const kind = fs.lfn.name_case_kind;
        var ntres: u8 = 0xFF;
        const mixed = [_]u16{ 'A', 'b', 'C', '.', 'T', 'X', 'T' };
        try std.testing.expectEqual(c.name_kind_long, kind(&mixed, 7, &ntres));
        try std.testing.expectEqual(@as(u8, 0), ntres);
    }

    test "case_kind treats digits and punctuation as caseless" {
        const kind = fs.lfn.name_case_kind;
        var ntres: u8 = 0xFF;
        const img = [_]u16{ 'I', 'M', 'G', '_', '0', '1' };
        try std.testing.expectEqual(c.name_kind_short, kind(&img, 6, &ntres));
        try std.testing.expectEqual(@as(u8, 0), ntres);
    }

    test "pack_base upper-cases the base and advances the cursor" {
        var buf: [11]u8 = undefined;
        @memset(&buf, ' ');
        var p: [*:0]const u8 = "abc.def";
        const pp: *[*:0]const u8 = &p;
        try std.testing.expectEqual(@as(u8, 1), fs.lfn.pack_base(pp, &buf));
        p = pp.*;
        try std.testing.expectEqual(@as(u8, 'A'), buf[0]);
        try std.testing.expectEqual(@as(u8, 'B'), buf[1]);
        try std.testing.expectEqual(@as(u8, 'C'), buf[2]);
        try std.testing.expectEqual(@as(u8, '.'), p[0]);
    }

    test "pack_base refuses overflow and an empty base" {
        var buf: [11]u8 = undefined;
        @memset(&buf, ' ');
        var long_name: [*:0]const u8 = "ABCDEFGHIJ.TXT";
        const long_pp: *[*:0]const u8 = &long_name;
        try std.testing.expectEqual(@as(u8, 0), fs.lfn.pack_base(long_pp, &buf));
        var empty: [*:0]const u8 = ".txt";
        const empty_pp: *[*:0]const u8 = &empty;
        try std.testing.expectEqual(@as(u8, 0), fs.lfn.pack_base(empty_pp, &buf));
    }

    test "pack_base refuses a byte above the ASCII cut" {
        var buf: [11]u8 = undefined;
        @memset(&buf, ' ');
        var utf8: [*:0]const u8 = "ab\xC3\xA9.txt";
        const pp: *[*:0]const u8 = &utf8;
        try std.testing.expectEqual(@as(u8, 0), fs.lfn.pack_base(pp, &buf));
        try std.testing.expectEqual(@as(u8, 'A'), buf[0]);
        try std.testing.expectEqual(@as(u8, 'B'), buf[1]);
    }

    test "pack_ext packs the extension and succeeds with no dot" {
        var buf: [11]u8 = undefined;
        @memset(&buf, ' ');
        const base_only: [*:0]const u8 = "\x00";
        try std.testing.expectEqual(@as(u8, 1), fs.lfn.pack_ext(base_only, &buf));
        try std.testing.expectEqual(@as(u8, 1), fs.lfn.pack_ext("txT", &buf)); // not at a dot
        try std.testing.expectEqual(@as(u8, 1), fs.lfn.pack_ext(".txT", &buf));
        try std.testing.expectEqual(@as(u8, 'T'), buf[8]);
        try std.testing.expectEqual(@as(u8, 'X'), buf[9]);
        try std.testing.expectEqual(@as(u8, 'T'), buf[10]);
    }

    test "pack_ext refuses an extension over three characters" {
        var buf: [11]u8 = undefined;
        @memset(&buf, ' ');
        try std.testing.expectEqual(@as(u8, 0), fs.lfn.pack_ext(".abcd", &buf));
    }

    test "path_to_83 packs, upper-cases, and space-pads" {
        var buf: [11]u8 = undefined;
        @memset(&buf, 0);
        try std.testing.expectEqual(@as(u8, 1), fs.lfn.path_to_83("file.txt", &buf));
        try std.testing.expectEqual(@as(u8, 'F'), buf[0]);
        try std.testing.expectEqual(@as(u8, 'I'), buf[1]);
        try std.testing.expectEqual(@as(u8, 'L'), buf[2]);
        try std.testing.expectEqual(@as(u8, 'E'), buf[3]);
        try std.testing.expectEqual(@as(u8, ' '), buf[4]);
        try std.testing.expectEqual(@as(u8, 'T'), buf[8]);
        try std.testing.expectEqual(@as(u8, 'X'), buf[9]);
        try std.testing.expectEqual(@as(u8, 'T'), buf[10]);
    }

    test "path_to_83 skips leading slashes and handles no extension" {
        var buf: [11]u8 = undefined;
        @memset(&buf, 0);
        try std.testing.expectEqual(@as(u8, 1), fs.lfn.path_to_83("//a.b", &buf));
        try std.testing.expectEqual(@as(u8, 'A'), buf[0]);
        try std.testing.expectEqual(@as(u8, 'B'), buf[8]);
        var buf2: [11]u8 = undefined;
        @memset(&buf2, 0);
        try std.testing.expectEqual(@as(u8, 1), fs.lfn.path_to_83("abc", &buf2));
        try std.testing.expectEqual(@as(u8, ' '), buf2[8]);
    }

    test "path_to_83 refuses bad bases" {
        var buf: [11]u8 = undefined;
        @memset(&buf, ' ');
        try std.testing.expectEqual(@as(u8, 0), fs.lfn.path_to_83("ABCDEFGHI.TXT", &buf));
        try std.testing.expectEqual(@as(u8, 0), fs.lfn.path_to_83(".txt", &buf));
    }

    test "path_to_83 refuses an over-long extension" {
        var buf: [11]u8 = undefined;
        @memset(&buf, ' ');
        try std.testing.expectEqual(@as(u8, 0), fs.lfn.path_to_83("ab.abcd", &buf));
    }

    test "path_to_83 refuses null arguments" {
        var buf: [11]u8 = undefined;
        @memset(&buf, ' ');
        try std.testing.expectEqual(@as(u8, 0), fs.lfn.path_to_83(null, &buf));
        try std.testing.expectEqual(@as(u8, 0), fs.lfn.path_to_83("a.b", null));
    }

    test "classify: short name gets lower-case NTRes bits" {
        var units: [c.lfn_write_max]u16 = undefined;
        var n83: [11]u8 = undefined;
        var ntres: u8 = 0xFF;
        var nunits: u32 = 0;
        try std.testing.expectEqual(c.name_kind_short, fs.lfn.name_classify("abc.txt", &units, &nunits, &n83, &ntres));
        try std.testing.expectEqual(@as(u32, 7), nunits);
        try std.testing.expectEqual(@as(u8, ' '), n83[3]);
        try std.testing.expectEqual(@as(u8, 'A'), n83[0]);
        try std.testing.expectEqual(@as(u8, 'T'), n83[8]);
        try std.testing.expectEqual(c.ntres_base_lower | c.ntres_ext_lower, ntres);
    }

    test "classify: all-upper name keeps NTRes at zero" {
        var units: [c.lfn_write_max]u16 = undefined;
        var n83: [11]u8 = undefined;
        var ntres: u8 = 0xFF;
        var nunits: u32 = 0;
        try std.testing.expectEqual(c.name_kind_short, fs.lfn.name_classify("ABC.TXT", &units, &nunits, &n83, &ntres));
        try std.testing.expectEqual(@as(u32, 7), nunits);
        try std.testing.expectEqual(@as(u8, 0), ntres);
    }

    test "classify: mixed-case name needs a long chain" {
        var units: [c.lfn_write_max]u16 = undefined;
        var n83: [11]u8 = undefined;
        var ntres: u8 = 0xFF;
        var nunits: u32 = 0;
        try std.testing.expectEqual(c.name_kind_long, fs.lfn.name_classify("MiXeD.txt", &units, &nunits, &n83, &ntres));
        try std.testing.expectEqual(@as(u8, 0), ntres);
    }

    test "classify: an LFN-illegal unit kills the name" {
        var units: [c.lfn_write_max]u16 = undefined;
        var n83: [11]u8 = undefined;
        var ntres: u8 = 0xFF;
        var nunits: u32 = 0;
        try std.testing.expectEqual(c.name_kind_invalid, fs.lfn.name_classify("a\x01b", &units, &nunits, &n83, &ntres));
        try std.testing.expectEqual(@as(u32, 3), nunits);
    }

    test "classify: null arguments are invalid" {
        var units: [c.lfn_write_max]u16 = undefined;
        var n83: [11]u8 = undefined;
        var ntres: u8 = 0xFF;
        var nunits: u32 = 0;
        try std.testing.expectEqual(c.name_kind_invalid, fs.lfn.name_classify(null, &units, &nunits, &n83, &ntres));
    }

    test "alias basis: DESIGN~1.TXT from a spaced name with an illegal char" {
        const leaf = [_]u16{ 'D', 'e', 's', 'i', 'g', 'n', ' ', '(', 'f', 'i', 'n', 'a', 'l', ')', '.', 't', 'x', 't' };
        var out: [11]u8 = undefined;
        @memset(&out, 0);
        fs.lfn.lfn_alias_basis(&leaf, leaf.len, 1, &out);
        try std.testing.expectEqual(@as(u8, 'D'), out[0]);
        try std.testing.expectEqual(@as(u8, '~'), out[6]);
        try std.testing.expectEqual(@as(u8, '1'), out[7]);
        try std.testing.expectEqual(@as(u8, 'T'), out[8]);
        try std.testing.expectEqual(@as(u8, 'X'), out[9]);
        try std.testing.expectEqual(@as(u8, 'T'), out[10]);
    }

    test "alias basis: a base of nothing but dots and spaces becomes _~1" {
        const leaf = [_]u16{ ' ', '.', ' ', '.', 't', 'x', 't' };
        var out: [11]u8 = undefined;
        @memset(&out, 0);
        fs.lfn.lfn_alias_basis(&leaf, leaf.len, 1, &out);
        try std.testing.expectEqual(@as(u8, '_'), out[0]);
        try std.testing.expectEqual(@as(u8, '~'), out[1]);
        try std.testing.expectEqual(@as(u8, '1'), out[2]);
        try std.testing.expectEqual(@as(u8, 'T'), out[8]);
    }

    test "alias basis: a six-digit tail leaves one base character" {
        const leaf = [_]u16{ 'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', '.', 't', 'x', 't' };
        var out: [11]u8 = undefined;
        @memset(&out, 0);
        fs.lfn.lfn_alias_basis(&leaf, leaf.len, 999999, &out);
        try std.testing.expectEqual(@as(u8, 'A'), out[0]);
        try std.testing.expectEqual(@as(u8, '~'), out[1]);
        try std.testing.expectEqual(@as(u8, '9'), out[2]);
        try std.testing.expectEqual(@as(u8, '9'), out[7]);
        try std.testing.expectEqual(@as(u8, 'T'), out[8]);
    }

    test "alias basis: a two-digit tail with a short base" {
        const leaf = [_]u16{ 'n', 'a', 'm', 'e', '.', 't', 'x', 't' };
        var out: [11]u8 = undefined;
        @memset(&out, 0);
        fs.lfn.lfn_alias_basis(&leaf, leaf.len, 10, &out);
        try std.testing.expectEqual(@as(u8, 'N'), out[0]);
        try std.testing.expectEqual(@as(u8, '~'), out[4]);
        try std.testing.expectEqual(@as(u8, '1'), out[5]);
        try std.testing.expectEqual(@as(u8, '0'), out[6]);
        try std.testing.expectEqual(@as(u8, 'T'), out[8]);
    }

    test "alias basis: no extension leaves the ext field spaced" {
        const leaf = [_]u16{ 'n', 'a', 'm', 'e' };
        var out: [11]u8 = undefined;
        @memset(&out, 0);
        fs.lfn.lfn_alias_basis(&leaf, leaf.len, 3, &out);
        try std.testing.expectEqual(@as(u8, 'N'), out[0]);
        try std.testing.expectEqual(@as(u8, '~'), out[4]);
        try std.testing.expectEqual(@as(u8, '3'), out[5]);
        try std.testing.expectEqual(@as(u8, ' '), out[8]);
    }

    test "83_to_str renders base and ext with lower-case bits" {
        var in11: [11]u8 = undefined;
        @memset(&in11, ' ');
        @memcpy(in11[0..3], "ABC");
        @memcpy(in11[8..11], "TXT");
        var out13: [13]u8 = undefined;
        @memset(&out13, 0);
        fs.lfn.sfn83_to_str(&in11, c.ntres_base_lower | c.ntres_ext_lower, &out13);
        try std.testing.expectEqual(@as(u8, 'a'), out13[0]);
        try std.testing.expectEqual(@as(u8, 'c'), out13[2]);
        try std.testing.expectEqual(@as(u8, '.'), out13[3]);
        try std.testing.expectEqual(@as(u8, 't'), out13[4]);
        try std.testing.expectEqual(@as(u8, 't'), out13[6]);
        try std.testing.expectEqual(@as(u8, 0), out13[7]);
    }

    test "83_to_str keeps upper-case when NTRes is zero" {
        var in11: [11]u8 = undefined;
        @memset(&in11, ' ');
        @memcpy(in11[0..3], "ABC");
        var out13: [13]u8 = undefined;
        @memset(&out13, 0);
        fs.lfn.sfn83_to_str(&in11, 0, &out13);
        try std.testing.expectEqual(@as(u8, 'A'), out13[0]);
        try std.testing.expectEqual(@as(u8, 0), out13[3]);
    }

    test "83_to_str no extension when the ext field is all spaces" {
        var in11: [11]u8 = undefined;
        @memset(&in11, ' ');
        @memcpy(in11[0..3], "ABC");
        var out13: [13]u8 = undefined;
        @memset(&out13, 0);
        fs.lfn.sfn83_to_str(&in11, 0, &out13);
        try std.testing.expectEqual(@as(u8, 0), out13[3]);
    }

    test "83_to_str only base or only ext half lower-cases" {
        var in11: [11]u8 = undefined;
        @memset(&in11, ' ');
        @memcpy(in11[0..3], "ABC");
        @memcpy(in11[8..11], "TXT");
        var out13: [13]u8 = undefined;
        @memset(&out13, 0);
        fs.lfn.sfn83_to_str(&in11, c.ntres_base_lower, &out13);
        try std.testing.expectEqual(@as(u8, 'a'), out13[0]);
        try std.testing.expectEqual(@as(u8, '.'), out13[3]);
        try std.testing.expectEqual(@as(u8, 'T'), out13[4]);
    }

    test "83_to_str restores the kanji escape on byte zero" {
        var in11: [11]u8 = undefined;
        @memset(&in11, ' ');
        in11[0] = c.dir_marker_kanji_e5;
        in11[1] = 'A';
        in11[8] = 'T';
        var out13: [13]u8 = undefined;
        @memset(&out13, 0);
        fs.lfn.sfn83_to_str(&in11, 0, &out13);
        try std.testing.expectEqual(@as(u8, c.dir_marker_free_used), out13[0]);
        try std.testing.expectEqual(@as(u8, 'A'), out13[1]);
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};
