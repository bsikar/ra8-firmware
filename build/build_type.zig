//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build configurations (`Debug`, `Release`, `RelWithDebInfo`), global ARM link
//! flags, and MRAM size parsing.

const std = @import("std");

pub const BuildType = enum { debug, release, relwithdebinfo };

pub const Configuration = struct {
    build_type: BuildType,
    name: []const u8,
    link_opt_flags: []const []const u8,
    zig_optimize: std.lang.OptimizeMode,
};

pub const configurations = [_]Configuration{
    .{ .build_type = .debug, .name = "Debug", .link_opt_flags = &.{ "-O0", "-g3" }, .zig_optimize = .ReleaseSmall },
    .{ .build_type = .release, .name = "Release", .link_opt_flags = &.{ "-Os", "-g1" }, .zig_optimize = .ReleaseSmall },
    .{ .build_type = .relwithdebinfo, .name = "RelWithDebInfo", .link_opt_flags = &.{ "-Og", "-g3" }, .zig_optimize = .ReleaseSmall },
};

pub fn forType(bt: BuildType) Configuration {
    for (configurations) |c| if (c.build_type == bt) return c;
    std.debug.panic("ra8: unknown build type {s}", .{@tagName(bt)});
}

pub fn names(_: std.mem.Allocator) []const u8 {
    return "Debug, Release, RelWithDebInfo";
}

pub fn parse(raw: []const u8) ?BuildType {
    if (std.ascii.eqlIgnoreCase(raw, "debug")) return .debug;
    if (std.ascii.eqlIgnoreCase(raw, "release")) return .release;
    if (std.ascii.eqlIgnoreCase(raw, "relwithdebinfo")) return .relwithdebinfo;
    return null;
}

pub fn validateProductionBuild(production_build: bool, bt: BuildType) ?[]const u8 {
    if (production_build and bt == .debug) {
        return "ra8: -Dproduction-build requires -Dbuild-type=RelWithDebInfo or Release (not Debug)";
    }
    return null;
}

pub const Base = struct {
    cpu_flags: []const []const u8,
    link_flags: []const []const u8,
};

pub const Globals = struct {
    configuration: Configuration,
    link_flags: []const []const u8,
    production_build: bool = false,
    full_nsc_surface: bool = false,
    dlm_lockdown_opt_in: bool = false,
    allow_test_signing_key: bool = true,
    appimg_pubkey_hex: ?[]const u8 = null,
};

pub fn compose(allocator: std.mem.Allocator, bt: BuildType, b_in: Base) Globals {
    const cfg = forType(bt);
    var lf: std.ArrayList([]const u8) = .empty;
    lf.appendSlice(allocator, b_in.cpu_flags) catch @panic("OOM");
    lf.appendSlice(allocator, cfg.link_opt_flags) catch @panic("OOM");
    lf.appendSlice(allocator, b_in.link_flags) catch @panic("OOM");
    return .{
        .configuration = cfg,
        .link_flags = lf.toOwnedSlice(allocator) catch @panic("OOM"),
    };
}

pub fn globalsWithProduction(
    allocator: std.mem.Allocator,
    bt: BuildType,
    b_in: Base,
    production_build: bool,
) Globals {
    var g = compose(allocator, bt, b_in);
    g.production_build = production_build;
    return g;
}

pub fn effectiveForTarget(requested: BuildType, min_build_type: ?BuildType) BuildType {
    const min = min_build_type orelse return requested;
    if (requested == .debug and min != .debug) return min;
    return requested;
}

pub fn globalsForTarget(
    allocator: std.mem.Allocator,
    globals: Globals,
    min_build_type: ?BuildType,
    b_in: Base,
) Globals {
    const eff = effectiveForTarget(globals.configuration.build_type, min_build_type);
    if (eff == globals.configuration.build_type) return globals;
    var out = compose(allocator, eff, b_in);
    out.production_build = globals.production_build;
    out.full_nsc_surface = globals.full_nsc_surface;
    out.dlm_lockdown_opt_in = globals.dlm_lockdown_opt_in;
    out.allow_test_signing_key = globals.allow_test_signing_key;
    out.appimg_pubkey_hex = globals.appimg_pubkey_hex;
    return out;
}

pub fn parseMramBytes(spec: []const u8) ?u64 {
    if (spec.len == 0) return null;
    const last = spec[spec.len - 1];
    const mult: u64, const digits = switch (last) {
        'K', 'k' => .{ @as(u64, 1024), spec[0 .. spec.len - 1] },
        'M', 'm' => .{ @as(u64, 1024 * 1024), spec[0 .. spec.len - 1] },
        else => .{ @as(u64, 1), spec },
    };
    if (digits.len == 0) return null;
    const n = std.fmt.parseInt(u64, digits, 10) catch return null;
    return std.math.mul(u64, n, mult) catch null;
}

pub const release_tool_optimize: std.lang.OptimizeMode = .ReleaseFast;
