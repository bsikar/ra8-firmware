//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig middleware (`USES`) registry for the root build graph.

const std = @import("std");
const lld_toolchain = @import("lld_toolchain.zig");

pub const Middleware = struct {
    name: []const u8,
    public_defines: []const []const u8 = &.{},
    requires: []const []const u8 = &.{},
};

pub const fw_rtos: Middleware = .{
    .name = "fw_rtos",
};

pub const ra8_usb_core: Middleware = .{
    .name = "ra8_usb_core",
    .requires = &.{"fw_rtos"},
};

pub const ra8_wear_level_standalone: Middleware = .{
    .name = "ra8_wear_level_standalone",
};

pub const ra8_wear_level: Middleware = .{
    .name = "ra8_wear_level",
    .requires = &.{"fw_rtos"},
};

pub const ra8_tcpip: Middleware = .{
    .name = "ra8_tcpip",
    .requires = &.{"fw_rtos"},
};

pub const fw_tls: Middleware = .{
    .name = "fw_tls",
};

pub const ra8_c6proto: Middleware = .{
    .name = "ra8_c6proto",
    .requires = &.{"fw_rtos"},
};

pub const ra8_ble_host: Middleware = .{
    .name = "ra8_ble_host",
    .requires = &.{"fw_rtos"},
};

const known = [_]Middleware{
    fw_rtos,
    ra8_usb_core,
    ra8_wear_level_standalone,
    ra8_wear_level,
    ra8_tcpip,
    fw_tls,
    ra8_c6proto,
    ra8_ble_host,
};

pub fn find(name: []const u8) ?Middleware {
    for (known) |mw| if (std.mem.eql(u8, mw.name, name)) return mw;
    return null;
}

pub fn resolve(allocator: std.mem.Allocator, uses: []const []const u8) []const Middleware {
    var out: std.ArrayList(Middleware) = .empty;
    for (uses) |name| {
        const mw = find(name) orelse std.debug.panic("ra8: unknown middleware '{s}' in USES", .{name});
        appendWithRequires(allocator, &out, mw);
    }
    return out.toOwnedSlice(allocator) catch @panic("OOM");
}

fn appendWithRequires(allocator: std.mem.Allocator, out: *std.ArrayList(Middleware), mw: Middleware) void {
    for (mw.requires) |req_name| {
        const req = find(req_name) orelse std.debug.panic("ra8: unknown required middleware '{s}'", .{req_name});
        appendWithRequires(allocator, out, req);
    }
    for (out.items) |existing| if (std.mem.eql(u8, existing.name, mw.name)) return;
    out.append(allocator, mw) catch @panic("OOM");
}

pub fn appDefines(allocator: std.mem.Allocator, mws: []const Middleware) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (mws) |mw| out.appendSlice(allocator, mw.public_defines) catch @panic("OOM");
    return out.toOwnedSlice(allocator) catch @panic("OOM");
}

pub const Define = struct { name: []const u8, value: []const u8 };

pub fn splitDefine(flag: []const u8) ?Define {
    if (!std.mem.startsWith(u8, flag, "-D")) return null;
    const body = flag[2..];
    if (body.len == 0 or body[0] == '=') return null;
    if (std.mem.indexOfScalar(u8, body, '=')) |eq| {
        return .{ .name = body[0..eq], .value = body[eq + 1 ..] };
    }
    return .{ .name = body, .value = "1" };
}

pub const Toolchain = struct {
    gcc: []const u8 = "",
    ar: []const u8,
    zigcc: ?lld_toolchain.Config = null,
};
