//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Command-line membrane for `font_to_c` (RA8FW-335, RA8FW-1560).
//!
//! Exit statuses:
//!   0  the output artifact (.zig, .bin, or .c) was written
//!   1  the font could not be read, was empty, or the output could not be written
//!   2  wrong argument count or invalid flags (usage error)

const std = @import("std");
const font_to_c = @import("internal/root.zig");

pub const usage =
    "usage: font_to_c [--format=zig|bin|c] <input-font> <output> [<symbol_name> [<header_or_embed_path>]]";

pub const exit_ok: u8 = 0;
pub const exit_error: u8 = 1;
pub const exit_usage: u8 = 2;

const max_font_bytes = 64 * 1024 * 1024;
const font_read_limit: std.Io.Limit = .limited(max_font_bytes + 1);

fn parseFormatFlag(arg: []const u8) ?font_to_c.OutputFormat {
    if (std.mem.eql(u8, arg, "--format=zig")) return .zig;
    if (std.mem.eql(u8, arg, "--format=bin")) return .bin;
    if (std.mem.eql(u8, arg, "--format=c")) return .c;
    return null;
}

/// Bake a font file into a Zig `@embedFile` module, binary asset, or C array.
pub fn run(
    allocator: std.mem.Allocator,
    io: std.Io,
    dir: std.Io.Dir,
    argv: []const []const u8,
    stdout: anytype,
    stderr: anytype,
) !u8 {
    var explicit_format: ?font_to_c.OutputFormat = null;
    var pos_buf: [5][]const u8 = undefined;
    var pos_len: usize = 0;

    for (argv[1..]) |arg| {
        if (std.mem.startsWith(u8, arg, "--format=")) {
            explicit_format = parseFormatFlag(arg) orelse {
                try stderr.print("{s}\n", .{usage});
                return exit_usage;
            };
            continue;
        }
        if (pos_len >= pos_buf.len) {
            try stderr.print("{s}\n", .{usage});
            return exit_usage;
        }
        pos_buf[pos_len] = arg;
        pos_len += 1;
    }

    const pos = pos_buf[0..pos_len];
    if (pos.len < 2) {
        try stderr.print("{s}\n", .{usage});
        return exit_usage;
    }

    const source = pos[0];
    const destination = pos[1];
    const format = explicit_format orelse font_to_c.OutputFormat.fromPath(destination);

    switch (format) {
        .bin => if (pos.len != 2) {
            try stderr.print("{s}\n", .{usage});
            return exit_usage;
        },
        .zig => if (pos.len < 3 or pos.len > 4) {
            try stderr.print("{s}\n", .{usage});
            return exit_usage;
        },
        .c => if (pos.len != 3 and pos.len != 4) {
            try stderr.print("{s}\n", .{usage});
            return exit_usage;
        },
    }

    const data = dir.readFileAlloc(io, source, allocator, font_read_limit) catch |err| {
        try stderr.print("font_to_c: {s}: {s}\n", .{ source, @errorName(err) });
        return exit_error;
    };
    defer allocator.free(data);

    if (data.len == 0) {
        try stderr.print("font_to_c: empty input {s}\n", .{source});
        return exit_error;
    }

    const base_name = font_to_c.basename(source);
    const out_bytes: []const u8 = switch (format) {
        .bin => data,
        .zig => blk: {
            const symbol = pos[2];
            const embed_path = if (pos.len == 4) pos[3] else base_name;
            break :blk try font_to_c.renderZig(allocator, base_name, data.len, symbol, embed_path);
        },
        .c => blk: {
            const symbol = pos[2];
            const header = if (pos.len == 4) pos[3] else "-";
            break :blk try font_to_c.render(allocator, base_name, data, symbol, header);
        },
    };
    defer if (format != .bin) allocator.free(out_bytes);

    dir.writeFile(io, .{ .sub_path = destination, .data = out_bytes }) catch |err| {
        try stderr.print("font_to_c: {s}: {s}\n", .{ destination, @errorName(err) });
        return exit_error;
    };

    try stdout.print("font_to_c: baked {d} bytes -> {s}\n", .{ data.len, destination });
    return exit_ok;
}
