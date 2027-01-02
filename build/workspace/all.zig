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
pub const Spec = ws.Spec;
pub const scopedOpts = ws.scopedOpts;
pub const usesHalOpts = ws.usesHalOpts;
pub const usesOffTarget = ws.usesOffTarget;

pub const PackageMeta = struct {
    name: []const u8,
    root: []const u8,
};

const simple_non_lib_roots = [_]PackageMeta{
    .{ .name = "fw_rpc", .root = "" },
    .{ .name = "ra8_target_model", .root = "" },
    .{ .name = "ra8_net_provision", .root = "examples/ek_ra8d2/common/network_provision" },
    .{ .name = "ra8_example_helpers", .root = "examples/ek_ra8d2/common/example_helpers" },
};

pub const package_meta: []const PackageMeta = blk: {
    const n = simple_pkgs.package_names.len + custom_pkgs.specs.len + codec_pkgs.specs.len + ra8_pkgs.specs.len;
    var out: [n]PackageMeta = undefined;
    var idx: usize = 0;
    for (simple_pkgs.package_names) |name| {
        var root: []const u8 = "libs/";
        for (simple_non_lib_roots) |nl| {
            if (std.mem.eql(u8, name, nl.name)) {
                root = nl.root;
                break;
            }
        }
        out[idx] = .{ .name = name, .root = root };
        idx += 1;
    }
    for ([_][]const ws.Spec{ custom_pkgs.specs, codec_pkgs.specs, ra8_pkgs.specs }) |group| {
        for (group) |spec| {
            out[idx] = .{ .name = spec.name, .root = spec.root };
            idx += 1;
        }
    }
    const final = out;
    break :blk &final;
};

pub const package_names: []const []const u8 = blk: {
    const n = simple_pkgs.package_names.len + custom_pkgs.specs.len + codec_pkgs.specs.len + ra8_pkgs.specs.len;
    var out: [n][]const u8 = undefined;
    var idx: usize = 0;
    for (simple_pkgs.package_names) |name| {
        out[idx] = name;
        idx += 1;
    }
    for (custom_pkgs.specs) |spec| {
        out[idx] = spec.name;
        idx += 1;
    }
    for (codec_pkgs.specs) |spec| {
        out[idx] = spec.name;
        idx += 1;
    }
    for (ra8_pkgs.specs) |spec| {
        out[idx] = spec.name;
        idx += 1;
    }
    const final = out;
    break :blk &final;
};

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
