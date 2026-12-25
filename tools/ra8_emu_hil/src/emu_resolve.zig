//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HIL manifest ELF hashing, runner yield-request JSON check, emulator override state,
//! cache key calculation, and scalar JSON field extraction.

const std = @import("std");
const fs_util = @import("fs_util.zig");

pub fn printManifestHashes(
    allocator: std.mem.Allocator,
    io: std.Io,
    manifest_path: []const u8,
    out_writer: anytype,
) !void {
    const raw = try fs_util.readFileAlloc(allocator, io, manifest_path);
    const parsed = try std.json.parseFromSlice(std.json.Value, allocator, raw, .{});
    defer parsed.deinit();
    if (parsed.value != .object) return error.InvalidManifest;
    const cases = fs_util.jsonObjArr(parsed.value.object, "cases") orelse return;
    for (cases) |cval| {
        if (cval != .object) continue;
        const cobj = cval.object;
        if (fs_util.jsonObjBool(cobj, "self_build") == true) continue;
        const elf = fs_util.jsonObjStr(cobj, "elf") orelse continue;
        if (elf.len == 0 or !fs_util.isFile(io, elf)) continue;
        const id = fs_util.jsonObjStr(cobj, "id") orelse "";
        const mode = fs_util.jsonObjStr(cobj, "mode") orelse "";
        const bytes = fs_util.readFileAlloc(allocator, io, elf) catch continue;
        const hex = fs_util.sha256Hex(bytes);
        try out_writer.print("==> Case: {s} ({s}) elf={s} sha256={s}\n", .{ id, mode, elf, hex });
    }
}

pub fn isYieldRequested(allocator: std.mem.Allocator, json_bytes: []const u8) bool {
    const parsed = std.json.parseFromSlice(std.json.Value, allocator, json_bytes, .{}) catch return false;
    defer parsed.deinit();
    if (parsed.value != .object) return false;
    const obj = parsed.value.object;
    if (fs_util.jsonObjStr(obj, "Phase")) |p| {
        if (std.mem.eql(u8, p, "yield_requested")) return true;
    }
    if (fs_util.jsonObjStr(obj, "phase")) |p| {
        if (std.mem.eql(u8, p, "yield_requested")) return true;
    }
    if (fs_util.jsonObjBool(obj, "yield_requested") == true) return true;
    return false;
}

fn parseTruthy(raw: []const u8) bool {
    const t = fs_util.trimWhitespace(raw);
    return std.ascii.eqlIgnoreCase(t, "1") or
        std.ascii.eqlIgnoreCase(t, "true") or
        std.ascii.eqlIgnoreCase(t, "yes") or
        std.ascii.eqlIgnoreCase(t, "on");
}

pub fn writeOverrideJson(
    allocator: std.mem.Allocator,
    io: std.Io,
    out_path: []const u8,
    commit_raw: []const u8,
    force_raw: []const u8,
) !void {
    const commit = fs_util.trimWhitespace(commit_raw);
    const force = parseTruthy(force_raw);
    var buf: std.ArrayList(u8) = .empty;
    var aw = std.Io.Writer.Allocating.fromArrayList(allocator, &buf);
    const w = &aw.writer;
    try w.writeAll("{\"commit\": ");
    if (commit.len > 0) try fs_util.writeJsonString(w, commit) else try w.writeAll("null");
    try w.print(", \"force_recompile\": {}}}\n", .{force});
    var owned = aw.toArrayList();
    defer owned.deinit(allocator);
    try fs_util.writeFileAtomic(allocator, io, out_path, owned.items);
}

pub fn formatJsonField(allocator: std.mem.Allocator, json_bytes: []const u8, field: []const u8) !?[]u8 {
    const parsed = try std.json.parseFromSlice(std.json.Value, allocator, json_bytes, .{});
    defer parsed.deinit();
    if (parsed.value != .object) return null;
    const val = parsed.value.object.get(field) orelse return null;
    return switch (val) {
        .null => try allocator.dupe(u8, ""),
        .string => |s| try allocator.dupe(u8, s),
        .bool => |b| try allocator.dupe(u8, if (b) "true" else "false"),
        .integer => |n| try std.fmt.allocPrint(allocator, "{d}", .{n}),
        .float => |f| try std.fmt.allocPrint(allocator, "{d}", .{f}),
        .number_string => |ns| try allocator.dupe(u8, ns),
        else => null,
    };
}

pub fn readOverrideField(allocator: std.mem.Allocator, io: std.Io, override_path: []const u8, field: []const u8) ![]u8 {
    const raw = fs_util.readFileAlloc(allocator, io, override_path) catch return allocator.dupe(u8, "");
    const parsed = std.json.parseFromSlice(std.json.Value, allocator, raw, .{}) catch return allocator.dupe(u8, "");
    defer parsed.deinit();
    if (parsed.value != .object) return allocator.dupe(u8, "");
    const val = parsed.value.object.get(field) orelse return allocator.dupe(u8, "");
    return switch (val) {
        .null => allocator.dupe(u8, ""),
        .string => |s| allocator.dupe(u8, s),
        .bool => |b| allocator.dupe(u8, if (b) "true" else "false"),
        else => allocator.dupe(u8, ""),
    };
}

pub fn formatCacheKey(allocator: std.mem.Allocator, commit: []const u8, arch: []const u8, zig_ver: []const u8, flags: []const u8) ![]u8 {
    const hex = fs_util.sha256Hex(flags);
    return std.fmt.allocPrint(allocator, "{s}-{s}-{s}-{s}", .{ commit, arch, zig_ver, hex[0..12] });
}

test "emu_resolve parses truthy flags and yield_requested JSON payloads" {
    const testing = std.testing;
    try testing.expect(parseTruthy("1") and parseTruthy("TRUE") and parseTruthy(" yes ") and parseTruthy("On"));
    try testing.expect(!parseTruthy("0") and !parseTruthy("false") and !parseTruthy(""));
    try testing.expect(isYieldRequested(testing.allocator, "{\"Phase\":\"yield_requested\"}"));
    try testing.expect(isYieldRequested(testing.allocator, "{\"yield_requested\":true}"));
    try testing.expect(!isYieldRequested(testing.allocator, "{\"phase\":\"running\"}"));
    try testing.expect(!isYieldRequested(testing.allocator, "not-json"));
}
