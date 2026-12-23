//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Parse ci/toolchain.json tool version pins and compare installed versions.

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

pub fn parseToolchainPin(
    allocator: std.mem.Allocator,
    manifest_json: []const u8,
    tool_name: []const u8,
) !?[]u8 {
    var parsed = std.json.parseFromSlice(std.json.Value, allocator, manifest_json, .{}) catch return null;
    defer parsed.deinit();
    if (parsed.value != .object) return null;
    const schema = parsed.value.object.get("schema_version") orelse return null;
    if (schema != .integer or schema.integer != 1) return null;
    const tools = parsed.value.object.get("tools") orelse return null;
    if (tools != .object) return null;
    const entry = tools.object.get(tool_name) orelse return null;
    if (entry != .object) return null;
    const version = entry.object.get("version") orelse return null;
    if (version != .string or version.string.len == 0) return null;
    return try allocator.dupe(u8, version.string);
}

pub fn runRepo(
    allocator: std.mem.Allocator,
    io: std.Io,
    root: std.Io.Dir,
    out: *std.Io.Writer,
    err: *std.Io.Writer,
) !u8 {
    const manifest = root.readFileAlloc(io, "ci/toolchain.json", allocator, .limited(64 * 1024)) catch |e| {
        try err.print("tool-versions: cannot read ci/toolchain.json: {s}\n", .{@errorName(e)});
        return 2;
    };
    defer allocator.free(manifest);
    const zig_pin = (try parseToolchainPin(allocator, manifest, "zig")) orelse {
        try err.print("tool-versions: zig pin missing in ci/toolchain.json\n", .{});
        return 2;
    };
    defer allocator.free(zig_pin);
    const zig_res = std.process.run(allocator, io, .{ .argv = &.{ "zig", "version" } }) catch |e| {
        try err.print("tool-versions: failed to run zig version: {s}\n", .{@errorName(e)});
        return 1;
    };
    defer allocator.free(zig_res.stdout);
    defer allocator.free(zig_res.stderr);
    const trimmed = std.mem.trim(u8, zig_res.stdout, " \r\n");
    if (!matchesVersion(trimmed, zig_pin, .exact)) {
        try err.print("tool-versions: zig actual={s} != pin={s}\n", .{ trimmed, zig_pin });
        return 1;
    }
    try out.print("tool-versions: zig actual={s} pin={s} OK\n", .{ trimmed, zig_pin });
    return 0;
}
