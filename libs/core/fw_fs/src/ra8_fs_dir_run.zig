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

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // Contract tests for the free-slot run finder (`ra8_fs_dir_run.zig`):
    // runs over deleted and end-of-directory markers, the restart after a live
    // entry, first-fit starts, the slot wall at the end of the laid directory,
    // backend read errors, and the no-memory answer when no run exists.

    const fs = @import("root.zig");
    const fake = @import("fs_walker_fake.zig");
    const run = fs.dir_run;

    const ut_ok: u16 = c.ra8_ok;
    const ut_err_no_mem: u16 = c.ra8_err_no_mem;
    const marker_used: u8 = @intCast(c.dir_marker_free_used);
    const marker_eod: u8 = @intCast(c.dir_marker_free_perm);

    fn setup(fat_type: c.FsType) *const c.FsMount {
        fake.reset(fat_type);
        fake.dir_lba = fake.walk_lba;
        fake.walk_fixed = 1;
        fake.eps = 16;
        for (&fake.dir) |*e| e.* = @splat(0x85);
        return fake.mount();
    }

    fn setLive(i: usize) void {
        fake.dir[i][0] = 'A';
    }
    fn setDeleted(i: usize) void {
        fake.dir[i][0] = marker_used;
    }
    fn setEod(i: usize) void {
        fake.dir[i][0] = marker_eod;
    }

    test "finds a run of deleted slots at exact length" {
        const m = setup(c.ra8_fs_type_fat16);
        setLive(0);
        setLive(1);
        setDeleted(2);
        setDeleted(3);
        setLive(4);
        var loc: c.DirLoc = .{};
        loc.is_root = 1;
        var slot: c.DirSlot = .{};
        try std.testing.expectEqual(ut_ok, run.dir_find_free_run(m, &loc, 2, &slot));
        try std.testing.expectEqual(@as(u32, 2), slot.ent);
        try std.testing.expectEqual(@as(u64, fake.dir_lba), slot.w.cur_lba);
    }

    test "need 1 answers the first fit" {
        const m = setup(c.ra8_fs_type_fat16);
        setLive(0);
        setLive(1);
        setDeleted(2);
        setDeleted(3);
        var loc: c.DirLoc = .{};
        loc.is_root = 1;
        var slot: c.DirSlot = .{};
        try std.testing.expectEqual(ut_ok, run.dir_find_free_run(m, &loc, 1, &slot));
        try std.testing.expectEqual(@as(u32, 2), slot.ent);
    }

    test "restarts the run after a live entry, 0x00 counts as free" {
        const m = setup(c.ra8_fs_type_fat16);
        setDeleted(0);
        setLive(1);
        setEod(2);
        setDeleted(3);
        var loc: c.DirLoc = .{};
        loc.is_root = 1;
        var slot: c.DirSlot = .{};
        try std.testing.expectEqual(ut_ok, run.dir_find_free_run(m, &loc, 2, &slot));
        try std.testing.expectEqual(@as(u32, 2), slot.ent);
    }

    test "short run followed by a longer one answers the longer start" {
        const m = setup(c.ra8_fs_type_fat16);
        setLive(0);
        setDeleted(1);
        setLive(2);
        setDeleted(3);
        setDeleted(4);
        var loc: c.DirLoc = .{};
        loc.is_root = 1;
        var slot: c.DirSlot = .{};
        try std.testing.expectEqual(ut_ok, run.dir_find_free_run(m, &loc, 2, &slot));
        try std.testing.expectEqual(@as(u32, 3), slot.ent);
    }

    test "run that meets the wall of live slots is too short" {
        const m = setup(c.ra8_fs_type_fat16);
        var i: usize = 0;
        while (i < 6) : (i += 1) setLive(i);
        setDeleted(6);
        setDeleted(7);
        var loc: c.DirLoc = .{};
        loc.is_root = 1;
        var slot: c.DirSlot = .{};
        try std.testing.expectEqual(ut_ok, run.dir_find_free_run(m, &loc, 2, &slot));
        try std.testing.expectEqual(@as(u32, 6), slot.ent);
        try std.testing.expectEqual(ut_err_no_mem, run.dir_find_free_run(m, &loc, 3, &slot));
    }

    test "full directory answers no_mem" {
        const m = setup(c.ra8_fs_type_fat16);
        var i: usize = 0;
        while (i < fake.slots) : (i += 1) setLive(i);
        var loc: c.DirLoc = .{};
        loc.is_root = 1;
        var slot: c.DirSlot = .{};
        try std.testing.expectEqual(ut_err_no_mem, run.dir_find_free_run(m, &loc, 1, &slot));
    }

    test "backend read error propagates" {
        const m = setup(c.ra8_fs_type_fat16);
        fake.sector_read_err = c.ra8_err_invalid_state;
        var loc: c.DirLoc = .{};
        loc.is_root = 1;
        var slot: c.DirSlot = .{};
        try std.testing.expectEqual(@as(u16, c.ra8_err_invalid_state), run.dir_find_free_run(m, &loc, 1, &slot));
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};
