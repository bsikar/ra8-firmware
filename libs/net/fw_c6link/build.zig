//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig build graph for `fw_c6link`.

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

fn registerFreestandingCheck(b: *std.Build) void {
    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const fs_headers = buildHeaders(b, cm85_target, .ReleaseSmall);
    const fs_c6proto = b.createModule(.{
        .root_source_file = b.path("src/proto/root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    const fs_fw_c6link = b.createModule(.{
        .root_source_file = b.path("src/fw_c6link.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    addHeaders(fs_fw_c6link, fs_headers);
    addVendorHeaders(fs_fw_c6link, fs_headers);
    fs_fw_c6link.addImport("c6proto", fs_c6proto);

    const fs_lib = b.createModule(.{
        .root_source_file = b.path("src/fw_c6link_lib.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    addHeaders(fs_lib, fs_headers);
    addVendorHeaders(fs_lib, fs_headers);
    fs_lib.addImport("c6proto", fs_c6proto);

    const fs_step = b.step(
        "freestanding-check",
        "Verify freestanding Cortex-M85 thumb-freestanding-eabihf compilation of fw_c6link",
    );
    fs_step.dependOn(&b.addObject(.{ .name = "fw_c6link_cm85_check", .root_module = fs_fw_c6link }).step);
    fs_step.dependOn(&b.addObject(.{ .name = "fw_c6link_lib_cm85_check", .root_module = fs_lib }).step);
    fs_step.dependOn(&b.addObject(.{ .name = "c6proto_cm85_check", .root_module = fs_c6proto }).step);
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

    registerFreestandingCheck(b);
}

fn addVendorHeaders(module: *std.Build.Module, headers: Headers) void {
    if (headers.rpc) |rpc| module.addImport("c6link_rpc_h", rpc);
}

fn addHeaders(module: *std.Build.Module, headers: Headers) void {
    module.addImport("c6link_h", headers.public);
}
