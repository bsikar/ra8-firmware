//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified workspace registry combining the declarative simple-package table,
//! custom multi-module/option packages, codec packages, and `ra8_*` packages.

const std = @import("std");
const ws = @import("workspace.zig");
const simple_pkgs = @import("simple_pkgs.zig");
const custom_pkgs = @import("custom_pkgs.zig");
const codec_pkgs = @import("codec_pkgs.zig");
const ra8_pkgs = @import("ra8_pkgs.zig");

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
        simple_pkgs.specs,
        custom_pkgs.specs,
        codec_pkgs.specs,
        ra8_pkgs.specs,
    });
    cached_build = b;
    cached_ws = created;
    return created;
}

pub fn dependency(b: *std.Build, name: []const u8, opts: Options) Package {
    return forBuild(b).dependency(name, opts);
}
