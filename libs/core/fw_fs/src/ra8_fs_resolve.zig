//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FAT path resolution: parent and directory lookup.
//!
//! (itself split out of the old
//! sibling modules). `resolve_parent` splits a caller path into a
//! parent directory location plus a leaf name; `resolve_dir` resolves a
//! path to an existing directory. Both descend component by component: each
//! component is looked up, required to carry the directory attribute, and
//! turned into the next location through its first cluster.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_file = @import("ra8_fs_file.zig");
const fs_lfn_find = @import("ra8_fs_lfn_find.zig");

const Mount = c.FsMount;
const DirLoc = c.DirLoc;
const ok: u16 = c.ra8_ok;
const err_invalid_arg: u16 = c.ra8_err_invalid_arg;
const err_protocol_error: u16 = c.ra8_err_protocol_error;

const entry_bytes: usize = @intCast(c.ra8_fs_dir_entry_bytes);
const off_attr: usize = @intCast(c.dir_off_attr);
const first_data: u32 = @intCast(c.cluster_first_data);
const attr_directory: u8 = @intCast(c.ra8_fs_attr_directory);
const lfn_cap: u32 = @intCast(c.lfn_utf8_cap);

/// Max nested directory components per path (was the file-local enum in the
/// pre-port sibling modules; the resolver owns the bound now).
const path_max_depth: u32 = 32;

/// Descend into the named directory component within `cur`.
///
/// Packs the `len`-byte component to a NUL-terminated name, looks it up in
/// `cur`, requires the matched entry to carry the directory attribute, and
/// returns its first cluster as a subdirectory location.
///
/// The component-length bound is a byte bound against `lfn_cap`: the unit
/// limit lives in `name_classify`, and bounding bytes by the unit cap
/// would refuse a perfectly storable name three characters into a Cyrillic
/// directory.
fn enterSubdir(m: *const Mount, cur: *const DirLoc, comp: [*:0]const u8, len: u32, out: *DirLoc) u16 {
    if (len >= lfn_cap) {
        return err_invalid_arg;
    }
    // Sized for a long name, not an 8.3 one: once `mkdir` can create
    // `/Reading List`, every path THROUGH it has to resolve as well, and a
    // 13-byte buffer would have refused the component before the lookup.
    var namebuf: [lfn_cap]u8 = @splat(0);
    @memcpy(namebuf[0..len], comp[0..len]);
    var lba: u64 = 0;
    var off: u32 = 0;
    var entry: [entry_bytes]u8 = @splat(0);
    const err = fs_lfn_find.dir_lookup_any(m, cur, @ptrCast(&namebuf), &lba, &off, &entry);
    if (err != ok) {
        return err;
    }
    if ((entry[off_attr] & attr_directory) == 0) {
        return err_invalid_arg;
    }
    const cl = fs_file.entry_first_cluster(&entry);
    if (cl < first_data) {
        return err_protocol_error;
    }
    out.is_root = 0;
    out.cluster = cl;
    return ok;
}

pub fn resolve_parent(m: *const Mount, path: [*:0]const u8, out_parent: *DirLoc, out_leaf: *[*:0]const u8) u16 {
    var i: usize = 0;
    while (path[i] == '/') i += 1;
    var cur: DirLoc = .{};
    cur.is_root = 1;
    var depth: u32 = 0;
    while (depth < path_max_depth) : (depth += 1) {
        var elen: usize = 0;
        while (path[i + elen] != 0 and path[i + elen] != '/') elen += 1;
        if (path[i + elen] == 0) {
            out_parent.* = cur;
            out_leaf.* = path + i;
            return ok;
        }
        var next: DirLoc = .{};
        const err = enterSubdir(m, &cur, path + i, @intCast(elen), &next);
        if (err != ok) {
            return err;
        }
        cur = next;
        i += elen;
        while (path[i] == '/') i += 1;
    }
    return err_invalid_arg; // deeper than path_max_depth
}

pub fn resolve_dir(m: *const Mount, path: [*:0]const u8, out: *DirLoc) u16 {
    var i: usize = 0;
    while (path[i] == '/') i += 1;
    if (path[i] == 0) {
        out.is_root = 1;
        out.cluster = 0;
        return ok;
    }
    var parent: DirLoc = .{};
    var leaf: [*:0]const u8 = undefined;
    const err = resolve_parent(m, path, &parent, &leaf);
    if (err != ok) {
        return err;
    }
    var len: u32 = 0;
    while (leaf[len] != 0) len += 1;
    if (len == 0) {
        out.* = parent; // trailing slash: the parent is the directory
        return ok;
    }
    return enterSubdir(m, &parent, leaf, len, out);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // Contract tests for the FAT path resolver (`ra8_fs_resolve.zig`):
    // parent/leaf splitting, per-component directory descent through the
    // lookup stand-in, the attribute and cluster guards, the depth and name
    // caps, and error propagation.

    const fs = @import("root.zig");
    const fake = @import("fs_walker_fake.zig");
    const resolve = fs.resolve;

    const ut_ok: u16 = c.ra8_ok;
    const ut_err_invalid_arg: u16 = c.ra8_err_invalid_arg;
    const ut_err_protocol_error: u16 = c.ra8_err_protocol_error;
    const err_not_found: u16 = c.ra8_err_not_found;

    const ut_entry_bytes: usize = @intCast(c.ra8_fs_dir_entry_bytes);
    const ut_off_attr: usize = @intCast(c.dir_off_attr);
    const off_hi: usize = @intCast(c.dir_off_fst_clus_hi);
    const off_lo: usize = @intCast(c.dir_off_fst_clus_lo);
    const ut_attr_directory: u8 = @intCast(c.ra8_fs_attr_directory);
    const attr_archive: u8 = @intCast(c.ra8_fs_attr_archive);

    /// The 11-byte name field the 8.3 find matches for the "d" component.
    const d11 = "D\x20\x20\x20\x20\x20\x20\x20\x20\x20\x20".*;

    fn setup() void {
        fake.reset(@fromBackingInt(@intCast(0)));
        // component lookups run the real 8.3 find over the walk buffer
        fake.lay83(0, &d11, ut_attr_directory, 0x21);
    }

    test "a single component resolves to the root with the full leaf" {
        setup();
        const m = fake.mount();
        var parent: c.DirLoc = undefined;
        var leaf: [*:0]const u8 = undefined;
        try std.testing.expectEqual(ut_ok, resolve.resolve_parent(m, "a.txt", &parent, &leaf));
        try std.testing.expectEqual(@as(u8, 1), parent.is_root);
        try std.testing.expectEqualStrings("a.txt", std.mem.span(leaf));
    }

    test "leading slashes are skipped" {
        setup();
        const m = fake.mount();
        var parent: c.DirLoc = undefined;
        var leaf: [*:0]const u8 = undefined;
        try std.testing.expectEqual(ut_ok, resolve.resolve_parent(m, "//a.txt", &parent, &leaf));
        try std.testing.expectEqual(@as(u8, 1), parent.is_root);
        try std.testing.expectEqualStrings("a.txt", std.mem.span(leaf));
    }

    test "a nested path descends through the directory lookup" {
        setup();
        const m = fake.mount();
        var parent: c.DirLoc = undefined;
        var leaf: [*:0]const u8 = undefined;
        try std.testing.expectEqual(ut_ok, resolve.resolve_parent(m, "/d/f.txt", &parent, &leaf));
        try std.testing.expectEqual(@as(u8, 0), parent.is_root);
        try std.testing.expectEqual(@as(u32, 0x21), parent.cluster);
        try std.testing.expectEqualStrings("f.txt", std.mem.span(leaf));
    }

    test "a non-directory component is refused" {
        setup();
        fake.lay83(0, &d11, attr_archive, 0x21);
        const m = fake.mount();
        var parent: c.DirLoc = undefined;
        var leaf: [*:0]const u8 = undefined;
        try std.testing.expectEqual(ut_err_invalid_arg, resolve.resolve_parent(m, "/d/f.txt", &parent, &leaf));
    }

    test "a directory entry without a data cluster is refused" {
        setup();
        fake.lay83(0, &d11, ut_attr_directory, 0);
        const m = fake.mount();
        var parent: c.DirLoc = undefined;
        var leaf: [*:0]const u8 = undefined;
        try std.testing.expectEqual(ut_err_protocol_error, resolve.resolve_parent(m, "/d/f.txt", &parent, &leaf));
    }

    test "a failing component lookup propagates" {
        setup();
        @memset(fake.sector, 0); // no entry for "d": the lookup misses
        const m = fake.mount();
        var parent: c.DirLoc = undefined;
        var leaf: [*:0]const u8 = undefined;
        try std.testing.expectEqual(err_not_found, resolve.resolve_parent(m, "/d/f.txt", &parent, &leaf));
    }

    test "a path deeper than the component cap is refused" {
        setup();
        // every "a" component must resolve, or the descent stops early: lay the
        // 8.3 name the find matches for "a"
        fake.lay83(0, "A\x20\x20\x20\x20\x20\x20\x20\x20\x20\x20", ut_attr_directory, 0x21);
        const m = fake.mount();
        var parent: c.DirLoc = undefined;
        var leaf: [*:0]const u8 = undefined;
        var deep_buf: [80]u8 = undefined;
        for (0..32) |i| {
            deep_buf[i * 2] = 'a';
            deep_buf[i * 2 + 1] = '/';
        }
        @memcpy(deep_buf[64..69], "z.txt");
        deep_buf[69] = 0;
        const deep: [*:0]const u8 = @ptrCast(&deep_buf);
        try std.testing.expectEqual(ut_err_invalid_arg, resolve.resolve_parent(m, deep, &parent, &leaf));
    }

    test "a component longer than the name cap is refused" {
        setup();
        const m = fake.mount();
        var parent: c.DirLoc = undefined;
        var leaf: [*:0]const u8 = undefined;
        var long_buf: [750]u8 = undefined;
        @memset(long_buf[0..742], 'x');
        @memcpy(long_buf[742..748], "/f.txt");
        long_buf[748] = 0;
        const long: [*:0]const u8 = @ptrCast(&long_buf);
        try std.testing.expectEqual(ut_err_invalid_arg, resolve.resolve_parent(m, long, &parent, &leaf));
    }

    test "resolve_dir on the root returns the root" {
        setup();
        const m = fake.mount();
        var out: c.DirLoc = undefined;
        try std.testing.expectEqual(ut_ok, resolve.resolve_dir(m, "/", &out));
        try std.testing.expectEqual(@as(u8, 1), out.is_root);
    }

    test "resolve_dir on an existing subdirectory returns its cluster" {
        setup();
        const m = fake.mount();
        var out: c.DirLoc = undefined;
        try std.testing.expectEqual(ut_ok, resolve.resolve_dir(m, "/d", &out));
        try std.testing.expectEqual(@as(u8, 0), out.is_root);
        try std.testing.expectEqual(@as(u32, 0x21), out.cluster);
    }

    test "a trailing slash resolves to the parent directory" {
        setup();
        const m = fake.mount();
        var out: c.DirLoc = undefined;
        try std.testing.expectEqual(ut_ok, resolve.resolve_dir(m, "/d/", &out));
        try std.testing.expectEqual(@as(u8, 0), out.is_root);
        try std.testing.expectEqual(@as(u32, 0x21), out.cluster);
    }

    test "a failed leaf lookup surfaces through resolve_dir" {
        setup();
        const m = fake.mount();
        var out: c.DirLoc = undefined;
        fake.lay83(0, &d11, attr_archive, 0x21); // leaf resolves to a file
        try std.testing.expectEqual(ut_err_invalid_arg, resolve.resolve_dir(m, "/d", &out));
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};
