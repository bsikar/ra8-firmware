//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig replacement for scripts/checks/check_cmake_source_paths.py (RA8FW-1497).

const std = @import("std");

pub fn extractRepoRootRefs(allocator: std.mem.Allocator, content: []const u8) ![][]const u8 {
    var refs: std.ArrayList([]const u8) = .empty;
    errdefer refs.deinit(allocator);
    const prefix = "${RA8_REPO_ROOT}/";
    var lines = std.mem.splitScalar(u8, content, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (line.len == 0 or line[0] == '#') continue;
        var pos: usize = 0;
        while (std.mem.indexOfPos(u8, line, pos, prefix)) |hit| {
            const start = hit + prefix.len;
            var end = start;
            while (end < line.len and !std.ascii.isWhitespace(line[end]) and line[end] != ')' and line[end] != '"' and line[end] != ';') {
                end += 1;
            }
            const rel = line[start..end];
            if (rel.len > 0 and std.mem.indexOfScalar(u8, rel, '$') == null and std.mem.indexOfAny(u8, rel, "*?[") == null) {
                try refs.append(allocator, try allocator.dupe(u8, rel));
            }
            pos = end;
        }
    }
    return refs.toOwnedSlice(allocator);
}

pub fn runRepo(
    allocator: std.mem.Allocator,
    io: std.Io,
    root: std.Io.Dir,
    out: *std.Io.Writer,
    err: *std.Io.Writer,
) !u8 {
    var walker = try root.walk(allocator);
    defer walker.deinit();
    var checked: usize = 0;
    var broken: usize = 0;
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        if (!std.mem.endsWith(u8, entry.path, ".cmake") and !std.mem.eql(u8, std.fs.path.basename(entry.path), "CMakeLists.txt")) continue;
        if (std.mem.startsWith(u8, entry.path, "tools/ra8_emulator/") or std.mem.indexOf(u8, entry.path, "third_party") != null or std.mem.indexOf(u8, entry.path, ".zig-cache") != null or std.mem.indexOf(u8, entry.path, "zig-pkg") != null or std.mem.indexOf(u8, entry.path, "/build") != null) continue;
        const c = root.readFileAlloc(io, entry.path, allocator, .limited(2 * 1024 * 1024)) catch continue;
        defer allocator.free(c);
        const refs = try extractRepoRootRefs(allocator, c);
        for (refs) |rel| {
            checked += 1;
            root.access(io, rel, .{}) catch {
                try err.print("cmake-paths: {s}: missing ${{RA8_REPO_ROOT}}/{s}\n", .{ entry.path, rel });
                broken += 1;
            };
        }
    }
    try out.print("cmake-paths: {d} ${{RA8_REPO_ROOT}} reference(s) resolved, {d} broken\n", .{ checked, broken });
    return if (broken == 0) 0 else 1;
}
