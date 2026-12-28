//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Directory erase-chain helpers for FAT: the port of the static slice of
//! sibling modules that collects the long-name slots preceding one
//! 8.3 entry and marks every listed slot deleted. The remaining C wrapper
//! `dir_erase_chain` links these exports.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_dir_walk = @import("ra8_fs_dir_walk.zig");
const fs_fat_bytes = @import("ra8_fs_fat_bytes.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");

const ok: u16 = c.ra8_ok;
const err_not_found: u16 = c.ra8_err_not_found;
const entry_bytes: u32 = c.ra8_fs_dir_entry_bytes;
const erase_max: u32 = @intCast(c.lfn_erase_max);
const off_attr: usize = @intCast(c.dir_off_attr);
const off_name: usize = @intCast(c.dir_off_name);
const off_csum: usize = @intCast(c.lfn_off_checksum);
const attr_lfn: u8 = @intCast(c.ra8_fs_attr_lfn);
const marker_free_used: u8 = @intCast(c.dir_marker_free_used);

/// Append one slot position to the erase run, shifting the oldest out when
/// the run sits at `lfn_erase_max` (NASA Power of 10 Rule 2: bounded shift).
pub fn run_push(run: [*]c.DirPos, len_io: *u32, lba: u64, off: u32) void {
    var len: u32 = len_io.*;
    if (len == erase_max) {
        var i: u32 = 1;
        while (i < erase_max) : (i += 1) {
            run[i - 1] = run[i];
        }
        len -= 1;
    }
    run[len].lba = lba;
    run[len].off = off;
    len_io.* = len + 1;
}

/// Collect the long-name slots that belong to one 8.3 entry: walk the
/// directory to the entry at (`tlba`, `toff`), keeping the run of attr-0x0F
/// slots that immediately precede it and carry `csum`. A live entry, a
/// deleted slot, or a long-name slot with a different checksum resets the
/// run, so a stale chain in front of the file is not swept up with it.
pub fn dir_collect_chain(m: *const c.FsMount, loc: *const c.DirLoc, tlba: u64, toff: u32, csum: u8, run: [*]c.DirPos, out_len: *u32) u16 {
    var w: c.DirWalk = .{};
    fs_dir_walk.dir_walk_init_loc(m, loc, &w);
    var len: u32 = 0;
    var eod: u8 = 0;
    const buf = fs_fat_bytes.sec_walk();
    while (eod == 0) {
        var err = fs_prim.read_sector(m, w.cur_lba, buf);
        if (err != ok) return err;
        var e: u32 = 0;
        while (e < fs_prim.dir_eps(m)) : (e += 1) {
            const off: u32 = e * entry_bytes;
            if (w.cur_lba == tlba and off == toff) {
                out_len.* = len;
                return ok;
            }
            const ent = buf + off;
            if (ent[off_attr] == attr_lfn and ent[off_name] != marker_free_used and ent[off_csum] == csum) {
                run_push(run, &len, w.cur_lba, off);
            } else {
                len = 0;
            }
        }
        err = fs_dir_walk.dir_walk_next_sector(m, &w, &eod);
        if (err != ok) return err;
    }
    return err_not_found;
}

/// Mark every listed slot deleted, one sector read-modify-write at a time.
/// The addresses arrive in increasing order, so one buffer is enough: it is
/// written back only when the next address moves to a different sector.
pub fn dir_erase_positions(m: *const c.FsMount, pos: [*]const c.DirPos, count: u32) u16 {
    if (count == 0) return ok;
    const buf = fs_fat_bytes.sec_walk();
    var cur: u64 = pos[0].lba;
    var err = fs_prim.read_sector(m, cur, buf);
    if (err != ok) return err;
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        if (pos[i].lba != cur) {
            err = fs_prim.write_sector(m, cur, buf);
            if (err != ok) return err;
            cur = pos[i].lba;
            err = fs_prim.read_sector(m, cur, buf);
            if (err != ok) return err;
        }
        buf[pos[i].off + off_name] = marker_free_used;
    }
    return fs_prim.write_sector(m, cur, buf);
}

/// Erase one 8.3 directory entry plus the long-name chain filed ahead of it:
/// collect the chain whose slots carry this entry's name checksum, append
/// the entry's own slot, and mark every position deleted. Freeing the
/// entry's cluster chain stays the caller's job.
pub fn dir_erase_chain(m: *const c.FsMount, loc: *const c.DirLoc, lba: u64, off: u32, name83: [*]const u8) u16 {
    const lfn = @import("ra8_fs_lfn.zig");
    var all: [erase_max + 1]c.DirPos = @splat(.{});
    var len: u32 = 0;
    const cerr = dir_collect_chain(m, loc, lba, off, lfn.sfn_checksum(name83), &all, &len);
    if (cerr != c.ra8_ok) return cerr;
    all[len].lba = lba;
    all[len].off = off;
    return dir_erase_positions(m, &all, len + 1);
}
