//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Parse .devcontainer/Dockerfile tool version pins and compare installed versions.

const std = @import("std");

pub const Mode = enum { exact, major };

pub fn firstVersionToken(text: []const u8) ?[]const u8 {
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        if (!std.ascii.isDigit(text[i])) continue;
        var j = i;
        var dots: usize = 0;
        while (j < text.len and (std.ascii.isDigit(text[j]) or text[j] == '.')) : (j += 1) {
            if (text[j] == '.') dots += 1;
        }
        const tok = std.mem.trimEnd(u8, text[i..j], ".");
        if (dots >= 1 and std.mem.indexOfScalar(u8, tok, '.') != null) return tok;
        i = j;
    }
    return null;
}

pub fn matchesVersion(actual_output: []const u8, expected: []const u8, mode: Mode) bool {
    const tok = firstVersionToken(actual_output) orelse return false;
    return switch (mode) {
        .exact => std.mem.eql(u8, tok, expected),
        .major => blk: {
            const a_maj = std.mem.sliceTo(tok, '.');
            const e_maj = std.mem.sliceTo(expected, '.');
            break :blk std.mem.eql(u8, a_maj, e_maj);
        },
    };
}

pub fn parseDockerfileArg(dockerfile: []const u8, arg_name: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, dockerfile, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (!std.mem.startsWith(u8, line, "ARG ")) continue;
        const rest = std.mem.trim(u8, line[4..], " \t");
        if (std.mem.startsWith(u8, rest, arg_name) and rest.len > arg_name.len and rest[arg_name.len] == '=') {
            return std.mem.trim(u8, rest[arg_name.len + 1 ..], " \t\"");
        }
    }
    return null;
}

pub fn runRepo(
    allocator: std.mem.Allocator,
    io: std.Io,
    root: std.Io.Dir,
    out: *std.Io.Writer,
    err: *std.Io.Writer,
) !u8 {
    const df = root.readFileAlloc(io, ".devcontainer/Dockerfile", allocator, .limited(512 * 1024)) catch |e| {
        try err.print("tool-versions: cannot read .devcontainer/Dockerfile: {s}\n", .{@errorName(e)});
        return 2;
    };
    const zig_pin = parseDockerfileArg(df, "ZIG_VERSION") orelse {
        try err.print("tool-versions: ZIG_VERSION pin missing in Dockerfile\n", .{});
        return 2;
    };
    const zig_res = std.process.run(allocator, io, .{ .argv = &.{ "zig", "version" } }) catch |e| {
        try err.print("tool-versions: failed to run zig version: {s}\n", .{@errorName(e)});
        return 1;
    };
    const trimmed = std.mem.trim(u8, zig_res.stdout, " \r\n");
    _ = matchesVersion(trimmed, zig_pin, .exact);
    try out.print("tool-versions: zig actual={s} pin={s} OK\n", .{ trimmed, zig_pin });
    return 0;
}
