//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Free-slot run finder for FAT directory space: the port of the slice of
//! sibling modules that locates `need` consecutive writable 32-byte
//! directory slots. 0xE5 (deleted) and 0x00 (end-of-directory) both count as
//! free; a run that starts at 0x00 stays terminated because the slot after
//! the run keeps its own 0x00.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_dir_walk = @import("ra8_fs_dir_walk.zig");
const fs_fat_bytes = @import("ra8_fs_fat_bytes.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");

const ok: u16 = c.ra8_ok;
const err_no_mem: u16 = c.ra8_err_no_mem;
const entry_bytes: u32 = c.ra8_fs_dir_entry_bytes;
const off_name: usize = @intCast(c.dir_off_name);
const marker_free_perm: u8 = @intCast(c.dir_marker_free_perm);
const marker_free_used: u8 = @intCast(c.dir_marker_free_used);

/// A slot is writable when its first byte is a free marker: 0xE5 (deleted)
/// or 0x00 (end-of-directory, past which every allocated slot is unused).
pub fn slot_is_free(ent: [*]const u8) bool {
    return ent[off_name] == marker_free_perm or ent[off_name] == marker_free_used;
}

/// Find the first run of at least `need` consecutive free slots in the
/// directory `loc` names, writing its start (sector cursor plus entry index)
/// to `out`. Walks sector by sector; answers no_mem when the directory holds
/// no such run.
pub fn dir_find_free_run(m: *const c.FsMount, loc: *const c.DirLoc, need: u32, out: *c.DirSlot) u16 {
    var w: c.DirWalk = .{};
    fs_dir_walk.dir_walk_init_loc(m, loc, &w);
    var start: c.DirSlot = .{};
    var run: u32 = 0;
    var eod: u8 = 0;
    const buf = fs_fat_bytes.sec_walk();
    while (eod == 0) {
        var err = fs_prim.read_sector(m, w.cur_lba, buf);
        if (err != ok) return err;
        var e: u32 = 0;
        while (e < fs_prim.dir_eps(m)) : (e += 1) {
            if (!slot_is_free(buf + e * entry_bytes)) {
                run = 0;
                continue;
            }
            if (run == 0) {
                start.w = w;
                start.ent = e;
            }
            run += 1;
            if (run >= need) {
                out.* = start;
                return ok;
            }
        }
        err = fs_dir_walk.dir_walk_next_sector(m, &w, &eod);
        if (err != ok) return err;
    }
    return err_no_mem;
}
