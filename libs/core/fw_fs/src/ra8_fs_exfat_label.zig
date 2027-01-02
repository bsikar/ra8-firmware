//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exFAT volume-label read/write: the exFAT half of `ra8_fs_{get,set}_label`.
//!
//! exFAT keeps the label in one root-directory entry, the Volume Label entry:
//! type 0x83 when a label is present, 0x03 (in-use bit clear) when it is not
//! (Microsoft exFAT spec rev 1.00, sec 7.7). It has no secondary entries and
//! no SetChecksum, so reading and rewriting it is a single-entry operation.
//! The FAT half and the lock-bracketed public entry points stay in
//! sibling modules; the directory walkers live in sibling modules and are
//! reached through the extern declarations below.
//!
//! Bounded loops: the root scan stops at `scan_limit` entries; the decode and
//! encode loops at `label_max` (11) code units. No allocation: one 32-byte
//! entry buffer on the stack.

pub const ok: u16 = 0;
pub const err_not_found: u16 = 0x106;

pub const entry_bytes: u32 = 32;
pub const entry_eod: u8 = 0x00;
pub const entry_label: u8 = 0x83;
pub const inuse_bit: u8 = 0x80;
pub const scan_limit: u32 = 65536;
pub const label_max: u32 = 11;
pub const lbl_cnt: u32 = 1;
pub const lbl_name: u32 = 2;

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_exfat_read = @import("ra8_fs_exfat_read.zig");
const fs_exfat_write = @import("ra8_fs_exfat_write.zig");

const Dir = c.ExfatDir;
const Cursor = c.ExfatCursor;
const SetPos = c.ExfatSetPos;
const Mount = c.FsMount;
const Located = struct {
    pos: SetPos = .{ .cluster = 0, .index = 0 },
    entry: [entry_bytes]u8 = @splat(0),
    present: bool = false,
};

/// Find the Volume Label entry (present or cleared) in the root directory, or
/// the end-of-directory slot a new one would go in. Reads only.
fn locateLabel(m: *const Mount, out: *Located) u16 {
    const label_type: u8 = entry_label & ~inuse_bit;
    var root: Dir = .{};
    fs_exfat_read.exfat_dir_root(m, &root);
    var cur: Cursor = .{};
    fs_exfat_read.exfat_cursor_init(&root, &cur);
    while (cur.scanned < scan_limit) {
        var e: [entry_bytes]u8 = @splat(0);
        const err = fs_exfat_read.exfat_next_entry(m, &cur, &e);
        if (err != ok) return err;
        const at: SetPos = .{ .cluster = cur.cluster, .index = cur.entry_in_cluster -% 1 };
        if (e[0] == entry_eod) {
            out.* = .{ .pos = at, .present = false };
            return ok;
        }
        if ((e[0] & ~inuse_bit) == label_type) {
            out.* = .{ .pos = at, .entry = e, .present = true };
            return ok;
        }
    }
    return err_not_found;
}

/// Decode a label entry's UTF-16LE name into NUL-terminated ASCII (low byte
/// of each code unit), truncated to the entry's cap and to `out_len`.
pub fn decodeLabel(entry: *const [entry_bytes]u8, out: [*]u8, out_len: u32) void {
    if (out_len == 0) return;
    const n: u32 = @min(@as(u32, entry[lbl_cnt]), label_max);
    var w: u32 = 0;
    var i: u32 = 0;
    while (i < n and w + 1 < out_len) : (i += 1) {
        out[w] = entry[lbl_name + i * 2];
        w += 1;
    }
    out[w] = 0;
}

/// Build an in-use label entry from a NUL-terminated ASCII label (null means
/// empty), capped at `label_max` characters.
pub fn encodeLabel(label: ?[]const u8) [entry_bytes]u8 {
    var entry: [entry_bytes]u8 = @splat(0);
    entry[0] = entry_label;
    var n: u32 = 0;
    if (label) |s| {
        while (n < label_max and n < s.len and s[n] != 0) : (n += 1) {
            entry[lbl_name + n * 2] = s[n];
        }
    }
    entry[lbl_cnt] = @intCast(n);
    return entry;
}

pub fn exfat_get_label(m: *const Mount, out: [*]u8, out_len: u32) u16 {
    var found: Located = .{};
    const err = locateLabel(m, &found);
    if (err != ok) return err;
    if (!found.present or found.entry[0] != entry_label) {
        if (out_len > 0) out[0] = 0; // no entry, or a cleared (0x03) one: unlabelled
        return ok;
    }
    decodeLabel(&found.entry, out, out_len);
    return ok;
}

pub fn exfat_set_label(m: *const Mount, label: ?[]const u8) u16 {
    var found: Located = .{};
    const err = locateLabel(m, &found);
    if (err != ok) return err;
    const entry = encodeLabel(label);
    return fs_exfat_write.exfat_write_dir_set(m, found.pos.cluster, found.pos.index, &entry, entry_bytes);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // exFAT volume-label get/set (RA8FW-729). Runs against the real directory
    // walk and write paths over the shared in-memory fixture.

    const fs = @import("root.zig");
    const lbl = fs.exfat_label;

    const fake = @import("fs_walker_fake.zig");
    const dir = &fake.dir;
    const mount = fake.mount;

    fn reset() void {
        fake.reset(@fromBackingInt(@intCast(0)));
    }

    fn getLabel(buf: []u8) ![]const u8 {
        try std.testing.expectEqual(lbl.ok, lbl.exfat_get_label(mount(), buf.ptr, @intCast(buf.len)));
        return std.mem.sliceTo(buf, 0);
    }

    test "unlabelled volume reads as empty" {
        reset();
        var buf: [16]u8 = @splat('x');
        try std.testing.expectEqualStrings("", try getLabel(&buf));
    }

    test "set then get round-trips and writes at the end-of-directory slot" {
        reset();
        try std.testing.expectEqual(lbl.ok, lbl.exfat_set_label(mount(), "RA8BOOK"));
        try std.testing.expectEqual(lbl.entry_label, dir[2][0]);
        try std.testing.expectEqual(@as(u8, 'R'), dir[2][lbl.lbl_name]);
        var buf: [16]u8 = undefined;
        try std.testing.expectEqualStrings("RA8BOOK", try getLabel(&buf));
    }

    test "set rewrites an existing entry in place, cleared entries read empty" {
        reset();
        dir[2][0] = lbl.entry_label; // present label "OLD"
        dir[2][lbl.lbl_cnt] = 3;
        dir[2][lbl.lbl_name] = 'O';
        dir[2][lbl.lbl_name + 2] = 'L';
        dir[2][lbl.lbl_name + 4] = 'D';
        var buf: [16]u8 = undefined;
        try std.testing.expectEqualStrings("OLD", try getLabel(&buf));
        try std.testing.expectEqual(lbl.ok, lbl.exfat_set_label(mount(), "NEW"));
        try std.testing.expectEqual(lbl.entry_label, dir[2][0]); // rewritten in place
        try std.testing.expectEqualStrings("NEW", try getLabel(&buf));
        dir[2][0] = lbl.entry_label & ~lbl.inuse_bit; // cleared entry reads empty
        try std.testing.expectEqualStrings("", try getLabel(&buf));
    }

    test "label is capped at 11 characters and by the output buffer" {
        reset();
        try std.testing.expectEqual(lbl.ok, lbl.exfat_set_label(mount(), "ABCDEFGHIJKLMNOP"));
        try std.testing.expectEqual(@as(u8, 11), dir[2][lbl.lbl_cnt]);
        var big: [32]u8 = undefined;
        try std.testing.expectEqualStrings("ABCDEFGHIJK", try getLabel(&big));
        var small: [4]u8 = undefined;
        try std.testing.expectEqualStrings("ABC", try getLabel(&small));
    }

    test "null label writes an empty in-use entry" {
        reset();
        try std.testing.expectEqual(lbl.ok, lbl.exfat_set_label(mount(), null));
        try std.testing.expectEqual(lbl.entry_label, dir[2][0]);
        try std.testing.expectEqual(@as(u8, 0), dir[2][lbl.lbl_cnt]);
    }

    test "read errors propagate and nothing is written" {
        reset();
        fake.sector_read_err = 0x200;
        var buf: [8]u8 = undefined;
        try std.testing.expectEqual(@as(u16, 0x200), lbl.exfat_get_label(mount(), &buf, buf.len));
        try std.testing.expectEqual(@as(u16, 0x200), lbl.exfat_set_label(mount(), "X"));
        try std.testing.expectEqual(@as(?u32, null), fake.written_index);
    }

    test "a directory with no label and no end marker hits the scan limit" {
        reset();
        for (dir) |*e| e[0] = 0x85;
        fake.fat[5] = 5;
        var buf: [8]u8 = undefined;
        try std.testing.expectEqual(lbl.err_not_found, lbl.exfat_get_label(mount(), &buf, buf.len));
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};
