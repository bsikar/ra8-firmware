// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Paths that may name a file inside a pinned build.zig.zon package.
//!
//! `pkg:<name>/<rel>` is `<rel>` inside package `<name>`, which zig fetches
//! once into its global cache. Any other path is repo-relative, as before.
//! The packages are lazy: the configure pass that first asks for one gets
//! nothing back, zig fetches it, and the configure runs again with it there.

const std = @import("std");
const src_tree = @import("src_tree.zig");

pub const prefix = "pkg:";
pub const gen_prefix = "gen:";

pub const Split = struct {
    name: []const u8,
    rel: []const u8,
};

/// The package name and the path inside it, or null for a repo path.
pub fn split(path: []const u8) ?Split {
    if (!std.mem.startsWith(u8, path, prefix)) return null;
    const rest = path[prefix.len..];
    const slash = std.mem.indexOfScalar(u8, rest, '/') orelse return .{ .name = rest, .rel = "." };
    return .{ .name = rest[0..slash], .rel = rest[slash + 1 ..] };
}

const Owner = struct { *std.Build, []const u8 };

/// The builder whose root `path` is relative to, and the path under it. Null
/// on the pass that asks zig to fetch the package.
fn owner(b: *std.Build, path: []const u8) ?Owner {
    const pkg = split(path) orelse return .{ b, path };
    const dep = b.lazyDependency(pkg.name, .{}) orelse return null;
    return .{ dep.builder, pkg.rel };
}

/// The directory to glob, or null while its package is not fetched yet, in
/// which case the caller contributes nothing to a graph zig throws away.
pub fn openDir(b: *std.Build, path: []const u8) ?std.Io.Dir {
    const root, const rel = owner(b, path) orelse return null;
    return src_tree.openDir(root, rel) catch |err| {
        std.debug.panic("ra8: cannot read directory '{s}': {s}", .{ path, @errorName(err) });
    };
}

/// The build input for `path`. On the fetch pass the placeholder is never
/// built, because zig reruns the configure before any step runs.
const rtos_inc_templates = [_][]const u8{
    "tx_api.h",
    "tx_port.h",
    "tx_thread.h",
    "tx_timer.h",
    "tx_trace.h",
    "tx_user.h",
};

var cached_rtos_inc_builder: ?*std.Build = null;
var cached_rtos_inc_dir: std.Build.LazyPath = undefined;

fn rtosIncDir(b: *std.Build) std.Build.LazyPath {
    if (cached_rtos_inc_builder == b) return cached_rtos_inc_dir;
    const wf = b.addWriteFiles();
    for (rtos_inc_templates) |name| {
        const src_rel = b.fmt("libs/ra8_zig_rtos/inc/{s}.in", .{name});
        _ = wf.addCopyFile(b.path(src_rel), name);
    }
    cached_rtos_inc_builder = b;
    cached_rtos_inc_dir = wf.getDirectory();
    return cached_rtos_inc_dir;
}

pub fn lazy(b: *std.Build, path: []const u8) std.Build.LazyPath {
    if (std.mem.eql(u8, path, "libs/ra8_zig_rtos/inc")) return rtosIncDir(b);
    if (std.mem.startsWith(u8, path, gen_prefix)) {
        const rest = path[gen_prefix.len..];
        const colon = std.mem.indexOfScalar(u8, rest, ':') orelse std.debug.panic("ra8: invalid gen path '{s}'", .{path});
        const dep_name = rest[0..colon];
        const wf_name = rest[colon + 1 ..];
        const dep = b.lazyDependency(dep_name, .{}) orelse return b.path("build.zig.zon");
        return dep.namedWriteFiles(wf_name).getDirectory();
    }
    const pkg = split(path) orelse return b.path(path);
    const dep = b.lazyDependency(pkg.name, .{}) orelse return b.path("build.zig.zon");
    return dep.path(pkg.rel);
}

/// The absolute path, as the compile database writes it.
pub fn absolute(b: *std.Build, path: []const u8) []const u8 {
    const root, const rel = owner(b, path) orelse return path;
    return src_tree.absolute(root, rel);
}
