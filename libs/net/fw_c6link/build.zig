//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig build graph for `fw_c6link`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

const Headers = struct {
    public: *std.Build.Module,
    rpc: ?*std.Build.Module,
};

fn buildHeaders(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) Headers {
    const public = b.createModule(.{
        .root_source_file = b.path("src/internal/c6link_types.zig"),
        .target = target,
        .optimize = optimize,
    });
    const rpc = b.createModule(.{
        .root_source_file = b.path("src/internal/c6link_rpc_types.zig"),
        .target = target,
        .optimize = optimize,
    });
    rpc.addImport("c6link_h", public);
    return .{ .public = public, .rpc = rpc };
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const headers = buildHeaders(b, target, optimize);
    const c6proto_mod = b.addModule("c6proto", .{
        .root_source_file = b.path("src/proto/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const fw_c6link_mod = b.addModule("fw_c6link", .{
        .root_source_file = b.path("src/fw_c6link.zig"),
        .target = target,
        .optimize = optimize,
    });
    addHeaders(fw_c6link_mod, headers);
    addVendorHeaders(fw_c6link_mod, headers);
    fw_c6link_mod.addImport("c6proto", c6proto_mod);

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/fw_c6link_lib.zig"),
        .target = target,
        .optimize = optimize,
    });
    addHeaders(library_module, headers);
    addVendorHeaders(library_module, headers);
    library_module.addImport("c6proto", c6proto_mod);

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const test_step = b.step("test", "Run Zig fw_c6link tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = implementation_module })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = library_module })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = c6proto_mod })).step);
}

fn addVendorHeaders(module: *std.Build.Module, headers: Headers) void {
    if (headers.rpc) |rpc| module.addImport("c6link_rpc_h", rpc);
}

fn addHeaders(module: *std.Build.Module, headers: Headers) void {
    module.addImport("c6link_h", headers.public);
}
