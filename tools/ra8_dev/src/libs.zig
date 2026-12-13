//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Port of scripts/dev/list_libs.py: list and filter firmware, shared, and
//! third-party library descriptions.

const std = @import("std");
const fs_util = @import("fs_util.zig");

const description_limit: usize = 80;
const name_column_width: usize = 30;

pub const LibCategory = enum {
    first_party,
    shared_party,
    third_party,
};

pub const LibRecord = struct {
    name: []const u8,
    group: []const u8,
    rel_path: []const u8,
    abs_path: []const u8,
    brief: []const u8,
    category: LibCategory,
};

fn trimAscii(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n");
}

fn extractVendorBrief(alloc: std.mem.Allocator, io: std.Io, lib_dir: []const u8, lib_name: []const u8) ![]const u8 {
    const parent = std.fs.path.dirname(lib_dir) orelse return "";
    const readme_path = try std.fs.path.join(alloc, &.{ parent, "README.md" });
    const text = fs_util.readFileAlloc(alloc, io, readme_path, 512 * 1024) catch return "";
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (std.mem.indexOfScalar(u8, line, '|') == null) continue;
        var cols = std.mem.splitScalar(u8, line, '|');
        _ = cols.next(); // leading before first |
        const col1_raw = cols.next() orelse continue;
        const col2_raw = cols.next() orelse continue;
        const col1 = std.mem.trim(u8, trimAscii(col1_raw), "`");
        if (std.mem.eql(u8, col1, lib_name)) {
            return alloc.dupe(u8, trimAscii(col2_raw));
        }
    }
    return "";
}

fn extractBriefTag(alloc: std.mem.Allocator, text: []const u8) !?[]const u8 {
    if (std.mem.indexOf(u8, text, "@brief")) |idx| {
        const after = text[idx + "@brief".len ..];
        const line_end = std.mem.indexOfScalar(u8, after, '\n') orelse after.len;
        const trimmed = trimAscii(after[0..line_end]);
        if (trimmed.len > 0) return try alloc.dupe(u8, trimmed);
    }
    return null;
}

fn extractReadmeSummary(alloc: std.mem.Allocator, text: []const u8) ![]const u8 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = trimAscii(raw);
        if (line.len == 0) continue;
        if (line[0] == '#' or line[0] == '=' or line[0] == '-' or line[0] == '[' or line[0] == '!' or line[0] == '<') continue;
        if (std.mem.startsWith(u8, line, "Copyright") or std.mem.startsWith(u8, line, "SPDX")) continue;
        if (line.len > description_limit) {
            return std.fmt.allocPrint(alloc, "{s}...", .{line[0..description_limit]});
        }
        return alloc.dupe(u8, line);
    }
    return "";
}

pub fn extractBrief(alloc: std.mem.Allocator, io: std.Io, lib_dir: []const u8, lib_name: []const u8, is_third_party: bool) ![]const u8 {
    if (is_third_party) {
        return extractVendorBrief(alloc, io, lib_dir, lib_name);
    }
    const short_name = if (std.mem.startsWith(u8, lib_name, "ra8_")) lib_name["ra8_".len..] else lib_name;
    const candidates = [_][]const u8{
        try std.fs.path.join(alloc, &.{ lib_dir, "inc", try std.fmt.allocPrint(alloc, "{s}.h", .{lib_name}) }),
        try std.fs.path.join(alloc, &.{ lib_dir, "inc", try std.fmt.allocPrint(alloc, "{s}.h", .{short_name}) }),
        try std.fs.path.join(alloc, &.{ lib_dir, try std.fmt.allocPrint(alloc, "{s}.h", .{lib_name}) }),
        try std.fs.path.join(alloc, &.{ lib_dir, "README.md" }),
        try std.fs.path.join(alloc, &.{ lib_dir, "README.txt" }),
        try std.fs.path.join(alloc, &.{ lib_dir, "README" }),
    };
    for (candidates) |doc_path| {
        const text = fs_util.readFileAlloc(alloc, io, doc_path, 512 * 1024) catch continue;
        if (try extractBriefTag(alloc, text)) |b| return b;
        if (std.mem.startsWith(u8, std.fs.path.basename(doc_path), "README")) {
            const summary = try extractReadmeSummary(alloc, text);
            if (summary.len > 0) return summary;
        }
    }
    const inc_dir = try std.fs.path.join(alloc, &.{ lib_dir, "inc" });
    const headers = try fs_util.listChildFilesSorted(alloc, io, inc_dir);
    for (headers.items) |hdr| {
        if (!std.mem.endsWith(u8, hdr, ".h")) continue;
        const p = try std.fs.path.join(alloc, &.{ inc_dir, hdr });
        const text = fs_util.readFileAlloc(alloc, io, p, 512 * 1024) catch continue;
        if (try extractBriefTag(alloc, text)) |b| return b;
    }
    return "";
}

pub fn discoverLibs(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8) ![]LibRecord {
    const specs = [_]struct { rel: []const u8, group: []const u8, cat: LibCategory }{
        .{ .rel = "libs", .group = "first-party", .cat = .first_party },
        .{ .rel = "libs/third_party", .group = "third-party", .cat = .third_party },
        .{ .rel = "apps/shared_libs", .group = "shared", .cat = .shared_party },
        .{ .rel = "apps/shared_libs/third_party", .group = "third-party", .cat = .third_party },
    };

    var records: std.ArrayList(LibRecord) = .empty;
    for (specs) |spec| {
        const base = try std.fs.path.join(alloc, &.{ repo_root, spec.rel });
        const children = try fs_util.listChildDirsSorted(alloc, io, base);
        for (children.items) |name| {
            if (std.mem.eql(u8, name, "third_party")) continue;
            const abs_dir = try std.fs.path.join(alloc, &.{ base, name });
            const rel_dir = try std.fmt.allocPrint(alloc, "{s}/{s}", .{ spec.rel, name });
            const brief = try extractBrief(alloc, io, abs_dir, name, spec.cat == .third_party);
            try records.append(alloc, .{
                .name = name,
                .group = spec.group,
                .rel_path = rel_dir,
                .abs_path = abs_dir,
                .brief = brief,
                .category = spec.cat,
            });
        }
    }
    std.mem.sort(LibRecord, records.items, {}, struct {
        fn lessThan(_: void, a: LibRecord, b: LibRecord) bool {
            return std.mem.order(u8, a.abs_path, b.abs_path) == .lt;
        }
    }.lessThan);
    return records.items;
}

fn writeEntry(writer: *std.Io.Writer, rec: LibRecord) !void {
    try writer.print("  - {s}", .{rec.name});
    if (rec.name.len < name_column_width) {
        try writer.splatByteAll(' ', name_column_width - rec.name.len);
    }
    try writer.print(" {s}\n", .{rec.brief});
}

pub fn run(
    alloc: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    args: []const []const u8,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) !u8 {
    _ = stderr;
    var query: ?[]const u8 = null;
    for (args) |arg| {
        if (std.mem.eql(u8, arg, "--selftest")) {
            return try runSelftest(alloc, io, repo_root, stdout);
        }
        if (query == null and arg.len > 0) query = arg;
    }

    const libs = try discoverLibs(alloc, io, repo_root);
    var first_list: std.ArrayList(LibRecord) = .empty;
    var shared_list: std.ArrayList(LibRecord) = .empty;
    var third_list: std.ArrayList(LibRecord) = .empty;

    for (libs) |lib| {
        if (query) |q| {
            if (!fs_util.containsAsciiIgnoreCase(lib.name, q) and
                !fs_util.containsAsciiIgnoreCase(lib.brief, q))
            {
                continue;
            }
        }
        switch (lib.category) {
            .first_party => try first_list.append(alloc, lib),
            .shared_party => try shared_list.append(alloc, lib),
            .third_party => try third_list.append(alloc, lib),
        }
    }

    if (query) |q| {
        const lower = try fs_util.toLowerAlloc(alloc, q);
        try stdout.print("SEARCH RESULTS IN LIBRARIES FOR '{s}':\n", .{lower});
        if (first_list.items.len == 0 and shared_list.items.len == 0 and third_list.items.len == 0) {
            try stdout.writeAll("  (No matches found)\n");
            try stdout.flush();
            return 0;
        }
    } else {
        try stdout.writeAll("FIRMWARE LIBRARIES:\n");
    }

    for (first_list.items) |rec| try writeEntry(stdout, rec);
    if (shared_list.items.len > 0) {
        if (query == null) try stdout.writeAll("\nSHARED LIBRARIES:\n");
        for (shared_list.items) |rec| try writeEntry(stdout, rec);
    }
    if (third_list.items.len > 0) {
        if (query == null) try stdout.writeAll("\nTHIRD-PARTY LIBRARIES:\n");
        for (third_list.items) |rec| try writeEntry(stdout, rec);
    }
    try stdout.flush();
    return 0;
}

pub fn runSelftest(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8, stdout: *std.Io.Writer) !u8 {
    const libs = try discoverLibs(alloc, io, repo_root);
    if (libs.len == 0) {
        return error.NoLibrariesDiscovered;
    }
    try stdout.print("ra8_dev libs --selftest: PASS ({d} libraries discovered)\n", .{libs.len});
    try stdout.flush();
    return 0;
}
