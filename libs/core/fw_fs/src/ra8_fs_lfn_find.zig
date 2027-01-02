//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! VFAT long-name directory scan: the per-sector match and the walk that
//! locates a file's 8.3 entry by its long name.
//!
//! A long name is stored as a chain of attr-0x0F entries immediately before
//! the 8.3 short entry, in reverse order: the entry tagged 0x40 (last logical
//! group) is physically first, then group N-1 ... group 1, then the 8.3
//! entry. Each LFN entry carries 13 UTF-16LE chars (offsets 1/3/5/7/9,
//! 14/16/18/20/22/24, 28/30) and a checksum of the 8.3 name (offset 13) that
//! ties the chain to its entry. The layout table and the chain helpers live
//! in `ra8_fs_lfn.zig`; the verbs that decide WHEN to write a chain live
//! in `ra8_fs_dir_write.zig`.
//!
//! Names are compared as UTF-16, which is the domain they are stored in and
//! the domain the up-case table folds. Comparing reassembled text meant
//! comparing against a name the reader had already mangled, so a file whose
//! name held an accent could not be opened by its real name.
//!
//! The directory walkers (init_loc / next_sector) stay in the C library;
//! this unit reaches them, and every C type it touches, via `fs_api.zig`.
//! The sector read itself is already Zig (`ra8_fs_fat_prim.zig`).

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_dir_walk = @import("ra8_fs_dir_walk.zig");
const fs_fat_bytes = @import("ra8_fs_fat_bytes.zig");
const fs_fat_core = @import("ra8_fs_fat_core.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");
const lf = @import("ra8_fs_lfn.zig");
const utf = @import("ra8_fs_utf.zig");

pub const LfnState = lf.LfnState;

pub const ok: u16 = c.ra8_ok;
pub const err_not_found: u16 = c.ra8_err_not_found;

const Mount = c.FsMount;
const dirent_len: usize = @intCast(c.ra8_fs_dir_entry_bytes);
const name_off: usize = @intCast(c.dir_off_name);
const attr_off: usize = @intCast(c.dir_off_attr);
const marker_eod: u8 = @intCast(c.dir_marker_free_perm);
const marker_deleted: u8 = @intCast(c.dir_marker_free_used);
const attr_lfn: u8 = @intCast(c.ra8_fs_attr_lfn);

/// Outcome of scanning one directory sector for a long-name match: lets the
/// walk report "keep walking", "found", or "end of directory reached" without
/// unwinding the caller's loop state.
pub const Scan = enum(u8) {
    /// No match in this sector; advance to the next.
    more,
    /// Long name matched; out parameters populated.
    found,
    /// End-of-directory marker hit; stop the walk.
    eod,
};

/// Scan one directory sector for a long-name match, updating the chain.
///
/// Folds any LFN sub-entries into `s` and, on the trailing 8.3 entry, compares
/// its reassembled long name against `needle`. The per-sector body of the
/// walk in `dir_find_long`, extracted so the scan and the walk each stay
/// small. `s` must have been reset before the first sector.
pub fn scanSector(
    m: *const Mount,
    needle: [*]const u16,
    nneedle: u32,
    buf: [*]const u8,
    cur_lba: u64,
    s: *LfnState,
    out_lba: *u64,
    out_entry_off: *u32,
    out_entry: [*]u8,
) Scan {
    const eps: u32 = fs_prim.dir_eps(m);
    var e: u32 = 0;
    while (e < eps) : (e += 1) {
        const ent = buf + @as(usize, e) * dirent_len;
        if (ent[name_off] == marker_eod) {
            return .eod;
        }
        if (ent[name_off] == marker_deleted) {
            lf.lfn_reset(s); // a deleted slot breaks the chain
            continue;
        }
        if (ent[attr_off] == attr_lfn) {
            lf.lfn_add(s, ent);
            continue;
        }
        var lnunits: u32 = 0;
        if (lf.lfn_units_for(s, ent, &lnunits)) |lunits| {
            if (utf.utf16_ieq(needle, nneedle, lunits, lnunits) != 0) {
                out_lba.* = cur_lba;
                out_entry_off.* = e *| @as(u32, @intCast(dirent_len));
                @memcpy(out_entry[0..dirent_len], ent[0..dirent_len]);
                return .found;
            }
        }
        lf.lfn_reset(s); // 8.3 entry consumed -> next chain starts fresh
    }
    return .more;
}

/// Find a file's 8.3 entry by its long name: walk the directory named by
/// `loc`, reassembling each LFN chain and matching it against `want`.
///
/// `want` is a NUL-terminated path leaf; a leading slash is ignored (flat
/// root). On match, `out_lba` / `out_entry_off` / `out_entry` identify the
/// on-disk 8.3 entry. A name longer than any chain this format stores simply
/// never matches. Not thread-safe; the caller serialises directory access.
pub fn dir_find_long(
    m: *const Mount,
    loc: *const c.DirLoc,
    want: ?[]const u8,
    out_lba: *u64,
    out_entry_off: *u32,
    out_entry: [*]u8,
) u16 {
    var want_leaf = want orelse return c.ra8_err_null_ptr;
    if (want_leaf.len > 0 and want_leaf[0] == '/') want_leaf = want_leaf[1..]; // flat root: ignore a leading slash
    var needle: [lf.write_max]u16 = @splat(0);
    var nneedle: u32 = 0;
    const nerr = utf.utf8_to_utf16(@ptrCast(want_leaf), &needle, lf.write_max, &nneedle);
    if (nerr == c.ra8_err_no_mem) {
        // Longer than any long name this format stores, so nothing here is it.
        return err_not_found;
    }
    if (nerr != ok) {
        return nerr;
    }
    var w: c.DirWalk = .{};
    fs_dir_walk.dir_walk_init_loc(m, loc, &w);
    var s: LfnState = .{};
    lf.lfn_reset(&s);
    var eod: u8 = 0;
    const buf: [*]u8 = fs_fat_bytes.sec_walk();
    while (eod == 0) {
        var err = fs_prim.read_sector(m, w.cur_lba, buf);
        if (err != ok) {
            return err;
        }
        const scan = scanSector(m, &needle, nneedle, buf, w.cur_lba, &s, out_lba, out_entry_off, out_entry);
        if (scan == .found) {
            return ok;
        }
        if (scan == .eod) {
            return err_not_found;
        }
        err = fs_dir_walk.dir_walk_next_sector(m, &w, &eod);
        if (err != ok) {
            return err;
        }
    }
    return err_not_found;
}

/// Look up a directory entry by either of its two on-disk names: the caller
/// writes one leaf, and this finds the entry whether it is filed 8.3 under
/// its own short name or as a `~N` alias whose long-name chain spells the
/// leaf. 8.3-representable names try the cheap direct scan first; anything
/// else (or a miss, which also catches a file filed under a generated alias)
/// reassembles long names and compares those, so `Long Name.txt` opens by
/// the name the caller wrote even when its disk entry says `LONGNA~1.TXT`.
/// Not thread-safe; the caller serialises directory access.
pub fn dir_lookup_any(
    m: *const Mount,
    loc: *const c.DirLoc,
    leaf: []const u8,
    out_lba: *u64,
    out_entry_off: *u32,
    out_entry: [*]u8,
) u16 {
    var name83: [c.max_8_3_name]u8 = @splat(' ');
    var err: u16 = err_not_found;
    if (lf.path_to_83(leaf, &name83) != 0) {
        err = dir_find(m, loc, &name83, out_lba, out_entry_off, out_entry);
    }
    if (err == err_not_found) {
        // A name that is not 8.3-representable, or one whose 8.3 lookup
        // missed because the file is filed under a generated `~N` alias,
        // can still match the reassembled long name.
        err = dir_find_long(m, loc, leaf, out_lba, out_entry_off, out_entry);
    }
    return err;
}

// the 8.3 find

const ebytes: u32 = @intCast(dirent_len);
const name_len: u32 = @intCast(c.dir_name_field_len);

/// The port of `dir_find`: scan the directory `loc` names for the first
/// live 8.3 entry whose name field equals `name83` byte for byte, reporting
/// its sector, byte offset and full 32-byte image. Deleted (0xE5) and LFN
/// (attr 0x0F) slots are skipped, the end-of-directory marker (0x00) stops
/// the scan early, and the walk running off the directory answers not_found.
pub fn dir_find(m: *const c.FsMount, loc: *const c.DirLoc, name83: [*]const u8, out_lba: *u64, out_entry_off: *u32, out_entry: [*]u8) u16 {
    var w: c.DirWalk = .{};
    fs_dir_walk.dir_walk_init_loc(m, loc, &w);
    var eod: u8 = 0;
    const buf = fs_fat_bytes.sec_walk();
    while (eod == 0) {
        var err = fs_prim.read_sector(m, w.cur_lba, buf);
        if (err != ok) return err;
        const eps = fs_prim.dir_eps(m);
        var e: u32 = 0;
        while (e < eps) : (e += 1) {
            const ent = buf + @as(usize, e) * dirent_len;
            if (ent[name_off] == marker_eod) return err_not_found;
            if (ent[name_off] == marker_deleted) continue;
            if (ent[attr_off] == attr_lfn) continue;
            if (fs_fat_core.byte_equal(ent, name83, name_len)) {
                out_lba.* = w.cur_lba;
                out_entry_off.* = e *| ebytes;
                fs_prim.byte_copy(out_entry, ent, ebytes);
                return ok;
            }
        }
        err = fs_dir_walk.dir_walk_next_sector(m, &w, &eod);
        if (err != ok) return err;
    }
    return err_not_found;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // VFAT long-name directory scan (RA8FW-1086), against the walker fakes.

    const fs = @import("root.zig");
    const find = fs.lfn_find;
    const ut_lf = fs.lfn;
    const ut_utf = fs.utf;
    const fake = @import("fs_walker_fake.zig");

    const fat16: c.FsType = c.ra8_fs_type_fat16;
    const sfn: *const [11]u8 = "LONGNA~1TXT";

    /// Needle for `name`, as UTF-16 units.
    fn needleFor(comptime name: []const u8) struct { units: [247]u16, n: u32 } {
        var units: [247]u16 = @splat(0);
        for (name, 0..) |ch, i| units[i] = ch;
        return .{ .units = units, .n = @intCast(name.len) };
    }

    fn scan(buf: []const u8, cur_lba: u64, s: *find.LfnState, want: []const u16, nneedle: u32) find.Scan {
        var lba: u64 = 0;
        var off: u32 = 0;
        var entry: [32]u8 = @splat(0);
        return find.scanSector(&fake.mount_store, want.ptr, nneedle, buf.ptr, cur_lba, s, &lba, &off, &entry);
    }

    test "find_long matches a one-entry chain and reports the 8.3 entry" {
        fake.reset(fat16);
        fake.layLongName("long name.txt", sfn, 0);
        var loc: c.DirLoc = .{};
        loc.is_root = 1;
        var lba: u64 = 0;
        var off: u32 = 0;
        var entry: [32]u8 = @splat(0);
        const err = find.dir_find_long(&fake.mount_store, &loc, "long name.txt", &lba, &off, &entry);
        try std.testing.expectEqual(find.ok, err);
        try std.testing.expectEqual(fake.walk_lba, lba);
        try std.testing.expectEqual(@as(u32, 32), off);
        try std.testing.expectEqualSlices(u8, sfn, entry[0..11]);
        try std.testing.expectEqual(@as(u8, 0x20), entry[11]);
    }

    test "a leading slash is ignored" {
        fake.reset(fat16);
        fake.layLongName("long name.txt", sfn, 0);
        var loc: c.DirLoc = .{};
        loc.is_root = 1;
        var lba: u64 = 0;
        var off: u32 = 0;
        var entry: [32]u8 = @splat(0);
        const err = find.dir_find_long(&fake.mount_store, &loc, "/long name.txt", &lba, &off, &entry);
        try std.testing.expectEqual(find.ok, err);
        try std.testing.expectEqual(fake.walk_lba, lba);
    }

    test "an empty directory reports not found" {
        fake.reset(fat16);
        var loc: c.DirLoc = .{};
        loc.is_root = 1;
        var lba: u64 = 0;
        var off: u32 = 0;
        var entry: [32]u8 = @splat(0);
        const err = find.dir_find_long(&fake.mount_store, &loc, "long name.txt", &lba, &off, &entry);
        try std.testing.expectEqual(find.err_not_found, err);
    }

    test "a read error propagates" {
        fake.reset(fat16);
        fake.sector_read_err = 0x202;
        var loc: c.DirLoc = .{};
        loc.is_root = 1;
        var lba: u64 = 0;
        var off: u32 = 0;
        var entry: [32]u8 = @splat(0);
        const err = find.dir_find_long(&fake.mount_store, &loc, "long name.txt", &lba, &off, &entry);
        try std.testing.expectEqual(@as(u16, 0x202), err);
    }

    test "a name past the LFN cap never matches" {
        fake.reset(fat16);
        fake.layLongName("long name.txt", sfn, 0);
        var long: [249:0]u8 = @splat('a');
        long[248] = 0; // 248 chars, one past the 247-unit cap
        var loc: c.DirLoc = .{};
        loc.is_root = 1;
        var lba: u64 = 0;
        var off: u32 = 0;
        var entry: [32]u8 = @splat(0);
        const err = find.dir_find_long(&fake.mount_store, &loc, &long, &lba, &off, &entry);
        try std.testing.expectEqual(find.err_not_found, err);
    }

    test "scan: the free-permanent marker ends the sector" {
        fake.reset(fat16);
        var buf: [512]u8 = @splat(0); // entry 0's name byte is 0x00
        var s: find.LfnState = .{};
        const n = needleFor("long name.txt");
        try std.testing.expectEqual(find.Scan.eod, scan(&buf, 77, &s, &n.units, n.n));
    }

    test "scan: a deleted slot resets the chain" {
        fake.reset(fat16);
        fake.layLongName("long name.txt", sfn, 0); // LFN at 0, 8.3 at 32
        fake.sector[32] = 0xE5; // the 8.3 entry slot is marked deleted
        @memcpy(fake.sector[64..75], sfn); // another 8.3 entry further on
        fake.sector[75] = 0x20;
        var s: find.LfnState = .{};
        const n = needleFor("long name.txt");
        // Without the reset the surviving chain would match the entry at 64.
        try std.testing.expectEqual(find.Scan.eod, scan(fake.sector, 77, &s, &n.units, n.n));
    }

    test "scan: a matching chain reports the entry" {
        fake.reset(fat16);
        fake.layLongName("long name.txt", sfn, 0);
        var s: find.LfnState = .{};
        const n = needleFor("long name.txt");
        var lba: u64 = 0;
        var off: u32 = 0;
        var entry: [32]u8 = @splat(0);
        const got = find.scanSector(&fake.mount_store, &n.units, n.n, fake.sector, 77, &s, &lba, &off, &entry);
        try std.testing.expectEqual(find.Scan.found, got);
        try std.testing.expectEqual(@as(u64, 77), lba);
        try std.testing.expectEqual(@as(u32, 32), off);
        try std.testing.expectEqualSlices(u8, sfn, entry[0..11]);
    }

    test "scan: a different chain never matches the checksum of another entry" {
        fake.reset(fat16);
        fake.layLongName("other name.txt", "OTHERN~1TXT", 0);
        var s: find.LfnState = .{};
        const n = needleFor("long name.txt");
        try std.testing.expectEqual(find.Scan.eod, scan(fake.sector, 77, &s, &n.units, n.n));
    }

    test "scan: the laid name matches itself" {
        fake.reset(fat16);
        fake.layLongName("other name.txt", "OTHERN~1TXT", 0);
        var s: find.LfnState = .{};
        const n = needleFor("other name.txt");
        var lba: u64 = 0;
        var off: u32 = 0;
        var entry: [32]u8 = @splat(0);
        const got = find.scanSector(&fake.mount_store, &n.units, n.n, fake.sector, 77, &s, &lba, &off, &entry);
        try std.testing.expectEqual(find.Scan.found, got);
        // "other name.txt" is 14 units, two LFN sub-entries before the 8.3 entry.
        try std.testing.expectEqual(@as(u32, 64), off);
    }

    comptime {
        _ = ut_utf;
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};
