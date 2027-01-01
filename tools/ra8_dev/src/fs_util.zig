//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared filesystem, path, and subprocess utilities for `ra8_dev`.

const std = @import("std");

pub fn resolveRepoRoot(alloc: std.mem.Allocator, io: std.Io, override: ?[]const u8) ![]const u8 {
    if (override) |p| {
        if (p.len > 0) return alloc.dupe(u8, p);
    }
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const cwd_len = try std.process.currentPath(io, &buf);
    var cur: []const u8 = buf[0..cwd_len];
    while (true) {
        const candidate = try std.fs.path.join(alloc, &.{ cur, "build.zig" });
        defer alloc.free(candidate);
        if (fileExists(io, candidate)) {
            return alloc.dupe(u8, cur);
        }
        const parent = std.fs.path.dirname(cur) orelse break;
        if (std.mem.eql(u8, parent, cur)) break;
        cur = parent;
    }
    return alloc.dupe(u8, buf[0..cwd_len]);
}

pub fn normalizeSlashes(alloc: std.mem.Allocator, path: []const u8) ![]u8 {
    const out = try alloc.dupe(u8, path);
    for (out) |*c| {
        if (c.* == '\\') c.* = '/';
    }
    return out;
}

pub fn fileExists(io: std.Io, path: []const u8) bool {
    const file = std.Io.Dir.cwd().openFile(io, path, .{}) catch return false;
    file.close(io);
    return true;
}

pub fn dirExists(io: std.Io, path: []const u8) bool {
    var dir = std.Io.Dir.cwd().openDir(io, path, .{}) catch return false;
    dir.close(io);
    return true;
}

pub fn readFileAlloc(alloc: std.mem.Allocator, io: std.Io, path: []const u8, max_bytes: usize) ![]u8 {
    return std.Io.Dir.cwd().readFileAlloc(io, path, alloc, .limited(max_bytes));
}

pub fn writeFile(io: std.Io, path: []const u8, data: []const u8) !void {
    if (std.fs.path.dirname(path)) |parent| {
        if (parent.len > 0) try std.Io.Dir.cwd().createDirPath(io, parent);
    }
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = data });
}

pub fn listChildDirsSorted(alloc: std.mem.Allocator, io: std.Io, dir_path: []const u8) !std.ArrayList([]const u8) {
    var out: std.ArrayList([]const u8) = .empty;
    var dir = std.Io.Dir.cwd().openDir(io, dir_path, .{ .iterate = true }) catch return out;
    defer dir.close(io);
    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind == .directory) {
            try out.append(alloc, try alloc.dupe(u8, entry.name));
        }
    }
    sortStrings(out.items);
    return out;
}

pub fn listChildFilesSorted(alloc: std.mem.Allocator, io: std.Io, dir_path: []const u8) !std.ArrayList([]const u8) {
    var out: std.ArrayList([]const u8) = .empty;
    var dir = std.Io.Dir.cwd().openDir(io, dir_path, .{ .iterate = true }) catch return out;
    defer dir.close(io);
    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind == .file) {
            try out.append(alloc, try alloc.dupe(u8, entry.name));
        }
    }
    sortStrings(out.items);
    return out;
}

pub fn sortStrings(items: [][]const u8) void {
    std.mem.sort([]const u8, items, {}, struct {
        fn lessThan(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.order(u8, a, b) == .lt;
        }
    }.lessThan);
}

pub fn containsAsciiIgnoreCase(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (haystack.len < needle.len) return false;
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (std.ascii.eqlIgnoreCase(haystack[i .. i + needle.len], needle)) return true;
    }
    return false;
}

pub fn toLowerAlloc(alloc: std.mem.Allocator, s: []const u8) ![]u8 {
    const out = try alloc.dupe(u8, s);
    for (out) |*c| c.* = std.ascii.toLower(c.*);
    return out;
}

pub fn replaceAllAlloc(alloc: std.mem.Allocator, s: []const u8, needle: []const u8, replacement: []const u8) ![]u8 {
    return std.mem.replaceOwned(u8, alloc, s, needle, replacement);
}

pub fn collectFilesRecursive(
    alloc: std.mem.Allocator,
    io: std.Io,
    base_dir: []const u8,
    skip_dirs: []const []const u8,
    out_paths: *std.ArrayList([]const u8),
) !void {
    var dir = std.Io.Dir.cwd().openDir(io, base_dir, .{ .iterate = true }) catch return;
    defer dir.close(io);
    var subdirs: std.ArrayList([]const u8) = .empty;
    var files: std.ArrayList([]const u8) = .empty;
    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind == .directory) {
            var skip = false;
            for (skip_dirs) |s| {
                if (std.mem.eql(u8, entry.name, s)) {
                    skip = true;
                    break;
                }
            }
            if (!skip) try subdirs.append(alloc, try alloc.dupe(u8, entry.name));
        } else if (entry.kind == .file) {
            try files.append(alloc, try alloc.dupe(u8, entry.name));
        }
    }
    sortStrings(files.items);
    sortStrings(subdirs.items);
    for (files.items) |f| {
        const joined = try std.fs.path.join(alloc, &.{ base_dir, f });
        try out_paths.append(alloc, try normalizeSlashes(alloc, joined));
    }
    for (subdirs.items) |sd| {
        const sub = try std.fs.path.join(alloc, &.{ base_dir, sd });
        try collectFilesRecursive(alloc, io, sub, skip_dirs, out_paths);
    }
}

pub fn runCmd(
    alloc: std.mem.Allocator,
    io: std.Io,
    argv: []const []const u8,
    cwd: ?[]const u8,
) !std.process.RunResult {
    return std.process.run(alloc, io, .{
        .argv = argv,
        .cwd = if (cwd) |c| .{ .path = c } else .inherit,
        .stdout_limit = .limited(32 * 1024 * 1024),
        .stderr_limit = .limited(4 * 1024 * 1024),
    });
}

test "ra8_dev fs_util normalizes backslashes to POSIX separators" {
    const testing = std.testing;
    const norm = try normalizeSlashes(testing.allocator, "libs\\core\\fw_core\\src\\root.zig");
    defer testing.allocator.free(norm);
    try testing.expectEqualStrings("libs/core/fw_core/src/root.zig", norm);
}

pub fn makeUniqueTempDir(
    alloc: std.mem.Allocator,
    io: std.Io,
    env: ?*const std.process.Environ.Map,
    prefix: []const u8,
) ![]u8 {
    const builtin = @import("builtin");
    const base_dir: []const u8 = blk: {
        if (env) |m| {
            if (m.get("TMPDIR")) |v| if (v.len > 0) break :blk v;
            if (m.get("TEMP")) |v| if (v.len > 0) break :blk v;
            if (m.get("TMP")) |v| if (v.len > 0) break :blk v;
        }
        break :blk if (builtin.os.tag == .windows) ".zig-cache/tmp" else "/tmp";
    };
    var rand_bytes: [8]u8 = undefined;
    io.random(&rand_bytes);
    const suffix = std.fmt.bytesToHex(&rand_bytes, .lower);
    const leaf = try std.fmt.allocPrint(alloc, "{s}-{s}", .{ prefix, &suffix });
    defer alloc.free(leaf);
    const full = try std.fs.path.join(alloc, &.{ base_dir, leaf });
    try std.Io.Dir.cwd().createDirPath(io, full);
    return full;
}
