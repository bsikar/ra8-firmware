//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Combined workspace registry uniting all in-tree packages previously
//! declared as `.path` dependencies in the root `build.zig.zon`.

const std = @import("std");
const ws = @import("workspace.zig");
const core_pkgs = @import("core_pkgs.zig");
const fw_pkgs = @import("fw_pkgs.zig");
const media_pkgs = @import("media_pkgs.zig");
const ra8_pkgs = @import("ra8_pkgs.zig");
const book_pkgs = @import("book_pkgs.zig");
const host_pkgs = @import("host_pkgs.zig");

pub const Workspace = ws.Workspace;
pub const Package = ws.Package;
pub const Options = ws.Options;

var cached_build: ?*std.Build = null;
var cached_ws: ?*ws.Workspace = null;

pub fn forBuild(b: *std.Build) *ws.Workspace {
    if (cached_build == b) {
        if (cached_ws) |existing| return existing;
    }
    const created = b.allocator.create(ws.Workspace) catch @panic("OOM");
    created.* = ws.Workspace.init(b, &.{
        core_pkgs.specs,
        fw_pkgs.specs,
        media_pkgs.specs,
        ra8_pkgs.specs,
        book_pkgs.specs,
        host_pkgs.specs,
    });
    cached_build = b;
    cached_ws = created;
    return created;
}

pub fn dependency(b: *std.Build, name: []const u8, opts: Options) Package {
    return forBuild(b).dependency(name, opts);
}
