//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Intel HEX record writer and two-image merger matching tools/merge_ihex.

const std = @import("std");

pub fn appendRecord(allocator: std.mem.Allocator, out: *std.ArrayList(u8), rec: []const u8) !void {
    var sum: u8 = 0;
    for (rec) |b| sum +%= b;
    const chk: u8 = 0 -% sum;
    try out.append(allocator, ':');
    const hex_chars = "0123456789ABCDEF";
    for (rec) |b| {
        try out.append(allocator, hex_chars[b >> 4]);
        try out.append(allocator, hex_chars[b & 0xF]);
    }
    try out.append(allocator, hex_chars[chk >> 4]);
    try out.append(allocator, hex_chars[chk & 0xF]);
    try out.append(allocator, '\n');
}

pub fn appendDataBlock(allocator: std.mem.Allocator, out: *std.ArrayList(u8), data: []const u8, base_addr: u32) !void {
    var cur_upper: ?u16 = null;
    var i: usize = 0;
    if (data.len > 0) {
        const end_off = std.math.cast(u32, data.len - 1) orelse return error.AddressOverflow;
        _ = std.math.add(u32, base_addr, end_off) catch return error.AddressOverflow;
    }
    while (i < data.len) {
        const addr = base_addr + @as(u32, @intCast(i));
        const hi: u16 = @intCast((addr >> 16) & 0xFFFF);
        const lo: u16 = @intCast(addr & 0xFFFF);
        if (cur_upper == null or cur_upper.? != hi) {
            cur_upper = hi;
            const ela = [_]u8{ 2, 0, 0, 4, @intCast(hi >> 8), @intCast(hi & 0xFF) };
            try appendRecord(allocator, out, &ela);
        }
        const chunk_max: usize = @min(16, @as(usize, 0x10000) - @as(usize, lo));
        const chunk_len: usize = @min(chunk_max, data.len - i);
        var buf: [4 + 16]u8 = undefined;
        buf[0] = @intCast(chunk_len);
        buf[1] = @intCast(lo >> 8);
        buf[2] = @intCast(lo & 0xFF);
        buf[3] = 0;
        @memcpy(buf[4 .. 4 + chunk_len], data[i .. i + chunk_len]);
        try appendRecord(allocator, out, buf[0 .. 4 + chunk_len]);
        i += chunk_len;
    }
}

pub fn appendEof(allocator: std.mem.Allocator, out: *std.ArrayList(u8)) !void {
    try out.appendSlice(allocator, ":00000001FF\n");
}

pub fn mergeHexTexts(allocator: std.mem.Allocator, hex_a: []const u8, hex_b: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    for ([_][]const u8{ hex_a, hex_b }) |txt| {
        var lines = std.mem.splitScalar(u8, txt, '\n');
        while (lines.next()) |raw| {
            const line = std.mem.trim(u8, raw, " \t\r");
            if (line.len == 0 or line[0] != ':') continue;
            if (line.len >= 9 and std.mem.eql(u8, line[7..9], "01")) continue;
            try out.appendSlice(allocator, line);
            try out.append(allocator, '\n');
        }
    }
    try appendEof(allocator, &out);
    return out.toOwnedSlice(allocator);
}
