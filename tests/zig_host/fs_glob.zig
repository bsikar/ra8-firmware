// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Filesystem discovery helpers for host C unit test builds.
//!
//! All directory walks resolve relative to the `tests/` build root and return
//! sorted slices so build graphs and generated module runners stay
//! deterministic across hosts and filesystems.

const std = @import("std");

/// Return whether `rel` (relative to `tests/`) exists as a directory.
pub fn dirExists(b: *std.Build, rel: []const u8) bool {
    const stat = b.root.statFile(b.graph.io, rel) catch return false;
    return stat.kind == .directory;
}

/// Return whether `rel` (relative to `tests/`) exists as a regular file.
pub fn fileExists(b: *std.Build, rel: []const u8) bool {
    const stat = b.root.statFile(b.graph.io, rel) catch return false;
    return stat.kind == .file;
}

/// Return the canonical absolute path of `rel` (relative to `tests/`).
pub fn absolutePath(b: *std.Build, rel: []const u8) []const u8 {
    const cwd = std.process.currentPathAlloc(b.graph.io, b.allocator) catch |err|
        std.debug.panic("host_tests: cannot read cwd: {s}", .{@errorName(err)});
    const joined = b.root.joinString(b.allocator, rel) catch @panic("OOM");
    return b.pathResolve(&.{ cwd, joined });
}

/// Collect sorted file paths relative to `root_rel` matching `suffix` (e.g. ".c"),
/// optionally recursing into subdirectories. Returns an empty slice when
/// `root_rel` does not exist.
pub fn globBySuffix(
    b: *std.Build,
    root_rel: []const u8,
    suffix: []const u8,
    recursive: bool,
    exclude_basenames: []const []const u8,
) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var dir = b.root.openDir(b.graph.io, root_rel, .{ .iterate = true }) catch return &.{};
    defer dir.close(b.graph.io);

    if (recursive) {
        b.graph.poisonCache();
        var walker = dir.walk(b.allocator) catch @panic("OOM");
        defer walker.deinit();
        while (walker.next(b.graph.io) catch @panic("walk error")) |entry| {
            if (entry.kind != .file) continue;
            if (!std.mem.endsWith(u8, entry.basename, suffix)) continue;
            if (containsString(exclude_basenames, entry.basename)) continue;
            out.append(b.allocator, b.dupe(entry.path)) catch @panic("OOM");
        }
    } else {
        b.dependOnDirectoryContents(b.path(root_rel));
        var iter = dir.iterate();
        while (iter.next(b.graph.io) catch @panic("iterate error")) |entry| {
            if (entry.kind != .file) continue;
            if (!std.mem.endsWith(u8, entry.name, suffix)) continue;
            if (containsString(exclude_basenames, entry.name)) continue;
            out.append(b.allocator, b.dupe(entry.name)) catch @panic("OOM");
        }
    }

    sortStrings(out.items);
    return out.toOwnedSlice(b.allocator) catch @panic("OOM");
}

/// Collect sorted filenames (relative to `root_rel`) matching both `prefix`
/// and `suffix` (e.g. `test_` and `.c`) in a single non-recursive directory.
pub fn globPrefixSuffix(
    b: *std.Build,
    root_rel: []const u8,
    prefix: []const u8,
    suffix: []const u8,
) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var dir = b.root.openDir(b.graph.io, root_rel, .{ .iterate = true }) catch return &.{};
    defer dir.close(b.graph.io);
    b.dependOnDirectoryContents(b.path(root_rel));

    var iter = dir.iterate();
    while (iter.next(b.graph.io) catch @panic("iterate error")) |entry| {
        if (entry.kind != .file) continue;
        if (!std.mem.startsWith(u8, entry.name, prefix)) continue;
        if (!std.mem.endsWith(u8, entry.name, suffix)) continue;
        out.append(b.allocator, b.dupe(entry.name)) catch @panic("OOM");
    }

    sortStrings(out.items);
    return out.toOwnedSlice(b.allocator) catch @panic("OOM");
}

/// Collect sorted immediate subdirectory names under `root_rel`.
pub fn listSubdirs(b: *std.Build, root_rel: []const u8) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var dir = b.root.openDir(b.graph.io, root_rel, .{ .iterate = true }) catch return &.{};
    defer dir.close(b.graph.io);
    b.dependOnDirectoryContents(b.path(root_rel));

    var iter = dir.iterate();
    while (iter.next(b.graph.io) catch @panic("iterate error")) |entry| {
        if (entry.kind != .directory) continue;
        out.append(b.allocator, b.dupe(entry.name)) catch @panic("OOM");
    }

    sortStrings(out.items);
    return out.toOwnedSlice(b.allocator) catch @panic("OOM");
}

/// Collect sorted `.c` files inside a package dependency directory.
pub fn globDepBySuffix(
    b: *std.Build,
    dep: *std.Build.Dependency,
    sub_dir: []const u8,
    prefix: []const u8,
    suffix: []const u8,
    exclude_basenames: []const []const u8,
) []const []const u8 {
    var dir = dep.builder.root.openDir(b.graph.io, sub_dir, .{ .iterate = true }) catch return &.{};
    defer dir.close(b.graph.io);

    var out: std.ArrayList([]const u8) = .empty;
    var iter = dir.iterate();
    while (iter.next(b.graph.io) catch @panic("iterate dep error")) |entry| {
        if (entry.kind != .file) continue;
        if (!std.mem.startsWith(u8, entry.name, prefix)) continue;
        if (!std.mem.endsWith(u8, entry.name, suffix)) continue;
        if (containsString(exclude_basenames, entry.name)) continue;
        out.append(b.allocator, b.dupe(entry.name)) catch @panic("OOM");
    }

    sortStrings(out.items);
    return out.toOwnedSlice(b.allocator) catch @panic("OOM");
}

pub fn containsString(haystack: []const []const u8, needle: []const u8) bool {
    for (haystack) |item| {
        if (std.mem.eql(u8, item, needle)) return true;
    }
    return false;
}

pub fn sortStrings(items: [][]const u8) void {
    std.mem.sort([]const u8, items, {}, struct {
        fn lessThan(_: void, a: []const u8, b_str: []const u8) bool {
            return std.mem.order(u8, a, b_str) == .lt;
        }
    }.lessThan);
}
