//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared filesystem, subprocess, and string helpers for `ra8_gen`.

const std = @import("std");

pub fn joinRel(alloc: std.mem.Allocator, root: []const u8, rel: []const u8) ![]u8 {
    if (rel.len == 0) return alloc.dupe(u8, root);
    if (std.mem.eql(u8, root, ".")) return alloc.dupe(u8, rel);
    return std.fmt.allocPrint(alloc, "{s}/{s}", .{ std.mem.trimEnd(u8, root, "/"), rel });
}

pub fn fileExists(io: std.Io, path: []const u8) bool {
    const st = std.Io.Dir.cwd().statFile(io, path, .{ .follow_symlinks = true }) catch return false;
    return st.kind == .file;
}

pub fn dirExists(io: std.Io, path: []const u8) bool {
    const st = std.Io.Dir.cwd().statFile(io, path, .{ .follow_symlinks = true }) catch return false;
    return st.kind == .directory;
}

pub fn pathExists(io: std.Io, path: []const u8) bool {
    _ = std.Io.Dir.cwd().statFile(io, path, .{ .follow_symlinks = false }) catch return false;
    return true;
}

pub fn readFileAlloc(alloc: std.mem.Allocator, io: std.Io, path: []const u8, limit_bytes: usize) ![]u8 {
    return std.Io.Dir.cwd().readFileAlloc(io, path, alloc, .limited(limit_bytes));
}

pub fn ensureParentDir(io: std.Io, path: []const u8) !void {
    if (std.fs.path.dirname(path)) |parent| {
        if (parent.len > 0 and !std.mem.eql(u8, parent, ".")) {
            try std.Io.Dir.cwd().createDirPath(io, parent);
        }
    }
}

pub fn writeFile(io: std.Io, path: []const u8, data: []const u8) !void {
    try ensureParentDir(io, path);
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = data });
}

pub fn findRepoRoot(alloc: std.mem.Allocator, io: std.Io) ![]const u8 {
    var cur: []const u8 = ".";
    var depth: usize = 0;
    while (depth < 8) : (depth += 1) {
        const probe = try joinRel(alloc, cur, "build.zig.zon");
        if (fileExists(io, probe)) {
            const sbom = try joinRel(alloc, cur, "docs/sbom");
            if (dirExists(io, sbom)) return cur;
        }
        cur = if (std.mem.eql(u8, cur, ".")) ".." else try std.fmt.allocPrint(alloc, "{s}/..", .{cur});
    }
    return ".";
}

pub fn strLess(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.order(u8, a, b) == .lt;
}

pub fn isAsciiString(data: []const u8) bool {
    for (data) |b| {
        if (b >= 0x80) return false;
    }
    return true;
}

pub fn runCmd(
    alloc: std.mem.Allocator,
    io: std.Io,
    argv: []const []const u8,
    cwd_path: ?[]const u8,
) !std.process.RunResult {
    return std.process.run(alloc, io, .{
        .argv = argv,
        .cwd = if (cwd_path) |p| .{ .path = p } else .inherit,
        .stdout_limit = .limited(64 * 1024 * 1024),
        .stderr_limit = .limited(4 * 1024 * 1024),
    });
}
