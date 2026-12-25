//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Filesystem, path normalization, sorting, and JSON formatting utilities for `ra8_verify`.

const std = @import("std");

pub const max_manifest_bytes: usize = 4 * 1024 * 1024;

pub fn fileExists(io: std.Io, path: []const u8) bool {
    const f = std.Io.Dir.cwd().openFile(io, path, .{}) catch return false;
    f.close(io);
    return true;
}

pub fn dirExists(io: std.Io, path: []const u8) bool {
    var d = std.Io.Dir.cwd().openDir(io, path, .{}) catch return false;
    d.close(io);
    return true;
}

pub fn resolveRepoRoot(alloc: std.mem.Allocator, io: std.Io, override: ?[]const u8) ![]const u8 {
    if (override) |p| {
        if (p.len > 0) return normalizeTrimmed(alloc, p);
    }
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const cwd_len = try std.process.currentPath(io, &buf);
    var cur: []const u8 = buf[0..cwd_len];
    while (true) {
        const cand = try std.fs.path.join(alloc, &.{ cur, "ci", "hil-lanes.json" });
        defer alloc.free(cand);
        if (fileExists(io, cand)) return normalizeTrimmed(alloc, cur);
        const parent = std.fs.path.dirname(cur) orelse break;
        if (std.mem.eql(u8, parent, cur)) break;
        cur = parent;
    }
    return normalizeTrimmed(alloc, buf[0..cwd_len]);
}

pub fn normalizeTrimmed(alloc: std.mem.Allocator, path: []const u8) ![]const u8 {
    const out = try normalizeSlashes(alloc, path);
    if (out.len > 1 and out[out.len - 1] == '/') {
        const trimmed = std.mem.trimEnd(u8, out, "/");
        if (trimmed.len == 0) return out[0..1];
        return trimmed;
    }
    return out;
}

pub fn readFileAlloc(alloc: std.mem.Allocator, io: std.Io, path: []const u8) ![]u8 {
    return std.Io.Dir.cwd().readFileAlloc(io, path, alloc, .limited(max_manifest_bytes));
}

pub fn readFileAllocZ(alloc: std.mem.Allocator, io: std.Io, path: []const u8) ![:0]u8 {
    const bytes = try readFileAlloc(alloc, io, path);
    const z = try alloc.allocSentinel(u8, bytes.len, 0);
    @memcpy(z[0..bytes.len], bytes);
    return z;
}

pub fn writeFile(io: std.Io, path: []const u8, data: []const u8) !void {
    if (std.fs.path.dirname(path)) |parent| {
        if (parent.len > 0) try std.Io.Dir.cwd().createDirPath(io, parent);
    }
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = data });
}

pub fn normalizeSlashes(alloc: std.mem.Allocator, path: []const u8) ![]u8 {
    const out = try alloc.dupe(u8, path);
    for (out) |*c| {
        if (c.* == '\\') c.* = '/';
    }
    return out;
}

pub fn joinRel(alloc: std.mem.Allocator, base: []const u8, rel: []const u8) ![]u8 {
    const joined = try std.fs.path.join(alloc, &.{ base, rel });
    return normalizeSlashes(alloc, joined);
}

pub fn trimWhitespace(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n");
}

pub fn strLessThan(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.order(u8, a, b) == .lt;
}

pub fn sortStrings(items: [][]const u8) void {
    std.mem.sort([]const u8, items, {}, strLessThan);
}

pub fn sliceContainsStr(haystack: []const []const u8, needle: []const u8) bool {
    for (haystack) |item| {
        if (std.mem.eql(u8, item, needle)) return true;
    }
    return false;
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
            if (entry.name.len > 0 and entry.name[0] == '.') continue;
            if (sliceContainsStr(skip_dirs, entry.name)) continue;
            try subdirs.append(alloc, try alloc.dupe(u8, entry.name));
        } else if (entry.kind == .file) {
            try files.append(alloc, try alloc.dupe(u8, entry.name));
        }
    }
    sortStrings(files.items);
    sortStrings(subdirs.items);

    for (files.items) |f| {
        try out_paths.append(alloc, try joinRel(alloc, base_dir, f));
    }
    for (subdirs.items) |sd| {
        const sub = try joinRel(alloc, base_dir, sd);
        try collectFilesRecursive(alloc, io, sub, skip_dirs, out_paths);
    }
}

pub fn collectImmediateSubdirs(
    alloc: std.mem.Allocator,
    io: std.Io,
    base_dir: []const u8,
) ![][]const u8 {
    var dir = std.Io.Dir.cwd().openDir(io, base_dir, .{ .iterate = true }) catch return &.{};
    defer dir.close(io);

    var subdirs: std.ArrayList([]const u8) = .empty;
    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind != .directory) continue;
        if (entry.name.len == 0 or entry.name[0] == '.') continue;
        if (std.mem.eql(u8, entry.name, "build")) continue;
        try subdirs.append(alloc, try alloc.dupe(u8, entry.name));
    }
    sortStrings(subdirs.items);
    return subdirs.toOwnedSlice(alloc);
}

pub fn relativeTo(base: []const u8, full_path: []const u8) []const u8 {
    if (std.mem.startsWith(u8, full_path, base)) {
        const tail = full_path[base.len..];
        return std.mem.trimStart(u8, tail, "/");
    }
    return full_path;
}

pub fn writeJsonString(writer: *std.Io.Writer, s: []const u8) !void {
    try writer.writeByte('"');
    for (s) |c| {
        switch (c) {
            '"' => try writer.writeAll("\\\""),
            '\\' => try writer.writeAll("\\\\"),
            '\n' => try writer.writeAll("\\n"),
            '\r' => try writer.writeAll("\\r"),
            '\t' => try writer.writeAll("\\t"),
            else => {
                if (c < 0x20) {
                    try writer.print("\\u{x:0>4}", .{c});
                } else {
                    try writer.writeByte(c);
                }
            },
        }
    }
    try writer.writeByte('"');
}

pub fn writeJsonOptString(writer: *std.Io.Writer, s: ?[]const u8) !void {
    if (s) |val| {
        try writeJsonString(writer, val);
    } else {
        try writer.writeAll("null");
    }
}

pub fn writeJsonStringArray(writer: *std.Io.Writer, items: []const []const u8) !void {
    try writer.writeByte('[');
    for (items, 0..) |item, i| {
        if (i > 0) try writer.writeByte(',');
        try writeJsonString(writer, item);
    }
    try writer.writeByte(']');
}

pub fn jsonObjStr(obj: std.json.ObjectMap, key: []const u8) ?[]const u8 {
    const val = obj.get(key) orelse return null;
    return switch (val) {
        .string => |s| s,
        else => null,
    };
}

pub fn jsonObjMap(obj: std.json.ObjectMap, key: []const u8) ?std.json.ObjectMap {
    const val = obj.get(key) orelse return null;
    return switch (val) {
        .object => |m| m,
        else => null,
    };
}

pub fn jsonObjArray(obj: std.json.ObjectMap, key: []const u8) ?[]const std.json.Value {
    const val = obj.get(key) orelse return null;
    return switch (val) {
        .array => |a| a.items,
        else => null,
    };
}

pub fn jsonObjInt(obj: std.json.ObjectMap, key: []const u8) ?i64 {
    const val = obj.get(key) orelse return null;
    return switch (val) {
        .integer => |n| n,
        else => null,
    };
}
