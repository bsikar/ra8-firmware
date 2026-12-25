//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Minimal parser for `*_memory_map.zon` files so Zig cross-build linker
//! scripts read board memory bounds from a single canonical source.

const std = @import("std");

pub const Vars = struct {
    map: std.StringHashMap([]const u8),

    pub fn get(self: Vars, name: []const u8, source: []const u8) []const u8 {
        return self.map.get(name) orelse std.debug.panic(
            "expected `{s}` in {s}",
            .{ name, source },
        );
    }
};

pub fn parse(allocator: std.mem.Allocator, content: []const u8) Vars {
    var vars = Vars{ .map = std.StringHashMap([]const u8).init(allocator) };
    var lines = std.mem.splitScalar(u8, content, '\n');
    while (lines.next()) |raw_line| {
        const line = std.mem.trim(u8, raw_line, " \t\r");
        if (line.len == 0 or !std.mem.startsWith(u8, line, ".")) continue;
        if (std.mem.eql(u8, line, ".{")) continue;
        const eq = std.mem.indexOfScalar(u8, line, '=') orelse continue;
        const name = std.mem.trim(u8, line[1..eq], " \t");
        if (name.len == 0) continue;
        var val = std.mem.trim(u8, line[eq + 1 ..], " \t,");
        if (val.len >= 2 and val[0] == '"' and val[val.len - 1] == '"') {
            val = val[1 .. val.len - 1];
        }
        vars.map.put(name, val) catch @panic("OOM");
    }
    return vars;
}
