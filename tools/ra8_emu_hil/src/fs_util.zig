//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared filesystem, hashing, JSON serialization, and stored-ZIP helpers for ra8_emu_hil.

const std = @import("std");

pub const max_file_bytes: usize = 64 * 1024 * 1024;

pub const ZipEntry = struct {
    name: []const u8,
    data: []const u8,
};

pub fn isFile(io: std.Io, path: []const u8) bool {
    const stat = std.Io.Dir.cwd().statFile(io, path, .{}) catch return false;
    return stat.kind == .file;
}

pub fn readFileAlloc(allocator: std.mem.Allocator, io: std.Io, path: []const u8) ![]u8 {
    return std.Io.Dir.cwd().readFileAlloc(io, path, allocator, .limited(max_file_bytes));
}

pub fn readStdinAlloc(allocator: std.mem.Allocator, io: std.Io) ![]u8 {
    var buf: [4096]u8 = undefined;
    var reader = std.Io.File.stdin().reader(io, &buf);
    return reader.interface.allocRemaining(allocator, .limited(1024 * 1024));
}

pub fn writeFileAtomic(allocator: std.mem.Allocator, io: std.Io, path: []const u8, contents: []const u8) !void {
    const cwd = std.Io.Dir.cwd();
    const parent = std.fs.path.dirname(path) orelse ".";
    if (parent.len > 0 and !std.mem.eql(u8, parent, ".")) {
        try cwd.createDirPath(io, parent);
    }
    const base = std.fs.path.basename(path);
    const tmp_name = try std.fmt.allocPrint(allocator, "{s}/.{s}.tmp.{d}", .{
        parent,
        base,
        std.hash.Wyhash.hash(0, contents),
    });
    defer allocator.free(tmp_name);

    try cwd.writeFile(io, .{ .sub_path = tmp_name, .data = contents });
    errdefer cwd.deleteFile(io, tmp_name) catch {};
    try std.Io.Dir.rename(cwd, tmp_name, cwd, path, io);
}

pub fn sha256Hex(data: []const u8) [64]u8 {
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(data, &digest, .{});
    const hex_digits = "0123456789abcdef";
    var out: [64]u8 = undefined;
    for (digest, 0..) |b, i| {
        out[i * 2] = hex_digits[b >> 4];
        out[i * 2 + 1] = hex_digits[b & 0x0f];
    }
    return out;
}

pub fn writeJsonString(writer: anytype, s: []const u8) !void {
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

pub fn writeJsonValue(writer: anytype, val: std.json.Value) !void {
    switch (val) {
        .null => try writer.writeAll("null"),
        .bool => |b| try writer.writeAll(if (b) "true" else "false"),
        .integer => |n| try writer.print("{d}", .{n}),
        .float => |f| try writer.print("{d}", .{f}),
        .number_string => |ns| try writer.writeAll(ns),
        .string => |s| try writeJsonString(writer, s),
        .array => |arr| {
            try writer.writeByte('[');
            for (arr.items, 0..) |item, i| {
                if (i > 0) try writer.writeAll(", ");
                try writeJsonValue(writer, item);
            }
            try writer.writeByte(']');
        },
        .object => |obj| {
            try writer.writeByte('{');
            var it = obj.iterator();
            var first = true;
            while (it.next()) |entry| {
                if (!first) try writer.writeAll(", ");
                first = false;
                try writeJsonString(writer, entry.key_ptr.*);
                try writer.writeAll(": ");
                try writeJsonValue(writer, entry.value_ptr.*);
            }
            try writer.writeByte('}');
        },
    }
}

pub fn jsonObjStr(obj: std.json.ObjectMap, key: []const u8) ?[]const u8 {
    const val = obj.get(key) orelse return null;
    return switch (val) {
        .string => |s| s,
        else => null,
    };
}

pub fn jsonObjBool(obj: std.json.ObjectMap, key: []const u8) ?bool {
    const val = obj.get(key) orelse return null;
    return switch (val) {
        .bool => |b| b,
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

pub fn jsonObjMap(obj: std.json.ObjectMap, key: []const u8) ?std.json.ObjectMap {
    const val = obj.get(key) orelse return null;
    return switch (val) {
        .object => |m| m,
        else => null,
    };
}

pub fn jsonObjArr(obj: std.json.ObjectMap, key: []const u8) ?[]const std.json.Value {
    const val = obj.get(key) orelse return null;
    return switch (val) {
        .array => |a| a.items,
        else => null,
    };
}

fn appendInt(comptime T: type, list: *std.ArrayList(u8), alloc: std.mem.Allocator, val: T) !void {
    var buf: [@sizeOf(T)]u8 = undefined;
    std.mem.writeInt(T, &buf, val, .little);
    try list.appendSlice(alloc, &buf);
}

/// Write a deterministic uncompressed (stored, method=0) ZIP archive matching
/// CPython's zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0)).
pub fn writeStoredZip(
    allocator: std.mem.Allocator,
    io: std.Io,
    entries: []const ZipEntry,
    out_path: []const u8,
) !void {
    if (entries.len > std.math.maxInt(u16)) return error.TooManyZipEntries;
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);

    const offsets = try allocator.alloc(u32, entries.len);
    defer allocator.free(offsets);
    const crcs = try allocator.alloc(u32, entries.len);
    defer allocator.free(crcs);

    const dos_time: u16 = 0;
    const dos_date: u16 = 0x0021; // 1980-01-01

    for (entries, 0..) |entry, idx| {
        if (entry.name.len > std.math.maxInt(u16)) return error.ZipEntryNameTooLong;
        if (entry.data.len > std.math.maxInt(u32)) return error.ZipEntryTooLarge;
        offsets[idx] = @intCast(out.items.len);
        const crc = std.hash.Crc32.hash(entry.data);
        crcs[idx] = crc;
        const nlen: u16 = @intCast(entry.name.len);
        const dlen: u32 = @intCast(entry.data.len);

        try out.appendSlice(allocator, "PK\x03\x04");
        try appendInt(u16, &out, allocator, 20); // version needed
        try appendInt(u16, &out, allocator, 0); // flags
        try appendInt(u16, &out, allocator, 0); // method = store
        try appendInt(u16, &out, allocator, dos_time);
        try appendInt(u16, &out, allocator, dos_date);
        try appendInt(u32, &out, allocator, crc);
        try appendInt(u32, &out, allocator, dlen);
        try appendInt(u32, &out, allocator, dlen);
        try appendInt(u16, &out, allocator, nlen);
        try appendInt(u16, &out, allocator, 0); // extra len
        try out.appendSlice(allocator, entry.name);
        try out.appendSlice(allocator, entry.data);
    }

    const cd_offset: u32 = @intCast(out.items.len);
    for (entries, 0..) |entry, idx| {
        const nlen: u16 = @intCast(entry.name.len);
        const dlen: u32 = @intCast(entry.data.len);
        try out.appendSlice(allocator, "PK\x01\x02");
        try appendInt(u16, &out, allocator, 20); // version made by
        try appendInt(u16, &out, allocator, 20); // version needed
        try appendInt(u16, &out, allocator, 0); // flags
        try appendInt(u16, &out, allocator, 0); // method = store
        try appendInt(u16, &out, allocator, dos_time);
        try appendInt(u16, &out, allocator, dos_date);
        try appendInt(u32, &out, allocator, crcs[idx]);
        try appendInt(u32, &out, allocator, dlen);
        try appendInt(u32, &out, allocator, dlen);
        try appendInt(u16, &out, allocator, nlen);
        try appendInt(u16, &out, allocator, 0); // extra len
        try appendInt(u16, &out, allocator, 0); // comment len
        try appendInt(u16, &out, allocator, 0); // disk start
        try appendInt(u16, &out, allocator, 0); // internal attrs
        try appendInt(u32, &out, allocator, 0); // external attrs
        try appendInt(u32, &out, allocator, offsets[idx]);
        try out.appendSlice(allocator, entry.name);
    }

    const cd_size: u32 = @intCast(out.items.len - cd_offset);
    const count: u16 = @intCast(entries.len);
    try out.appendSlice(allocator, "PK\x05\x06");
    try appendInt(u16, &out, allocator, 0); // disk
    try appendInt(u16, &out, allocator, 0); // cd disk
    try appendInt(u16, &out, allocator, count);
    try appendInt(u16, &out, allocator, count);
    try appendInt(u32, &out, allocator, cd_size);
    try appendInt(u32, &out, allocator, cd_offset);
    try appendInt(u16, &out, allocator, 0); // comment len

    try writeFileAtomic(allocator, io, out_path, out.items);
}

pub fn strLessThan(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.order(u8, a, b) == .lt;
}

pub fn trimWhitespace(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n");
}

pub fn unquote(s: []const u8) []const u8 {
    const t = trimWhitespace(s);
    if (t.len >= 2) {
        if ((t[0] == '"' and t[t.len - 1] == '"') or (t[0] == '\'' and t[t.len - 1] == '\'')) {
            return t[1 .. t.len - 1];
        }
    }
    return t;
}

pub fn normalizePosixPath(allocator: std.mem.Allocator, p: []const u8) ![]const u8 {
    const buf = try allocator.dupe(u8, p);
    for (buf) |*ch| {
        if (ch.* == '\\') ch.* = '/';
    }
    return buf;
}

test "ra8_emu_hil fs_util hashes SHA-256, trims whitespace, and unquotes strings" {
    const testing = std.testing;
    try testing.expectEqualStrings(
        "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
        &sha256Hex(""),
    );
    try testing.expectEqualStrings("ok", trimWhitespace("  \t ok \r\n"));
    try testing.expectEqualStrings("val", unquote("\"val\""));
    const norm = try normalizePosixPath(testing.allocator, "a\\b\\c.elf");
    defer testing.allocator.free(norm);
    try testing.expectEqualStrings("a/b/c.elf", norm);
}
