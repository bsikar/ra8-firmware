//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_cache_store`: pure-Zig NOR cache store module (no static archive).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");

    // Standalone tests inject `cache_fake.norOps()`; workspace builds bind the NOR wear-level backend module.
    const stub_wf = b.addWriteFiles();
    const stub_src = stub_wf.add("wl_nor_stub.zig",
        \\pub fn fw_wl_nor_initialize() u32 { return 1; }
        \\pub fn fw_wl_nor_format(_: ?*anyopaque, _: ?[*:0]u8, _: ?*const anyopaque, _: ?*anyopaque) u32 { return 1; }
        \\pub fn fw_wl_nor_open(_: ?*anyopaque, _: ?[*:0]u8, _: ?*const anyopaque) u32 { return 1; }
        \\pub fn fw_wl_nor_close(_: ?*anyopaque) u32 { return 1; }
        \\pub fn fw_wl_nor_sector_read(_: ?*anyopaque, _: c_ulong, _: ?*anyopaque) u32 { return 1; }
        \\pub fn fw_wl_nor_sector_write(_: ?*anyopaque, _: c_ulong, _: ?*anyopaque) u32 { return 1; }
        \\pub fn fw_wl_nor_sector_release(_: ?*anyopaque, _: c_ulong) u32 { return 1; }
        \\
    );
    const wl_nor_stub = b.createModule(.{
        .root_source_file = stub_src,
        .target = target,
        .optimize = optimize,
    });

    const root_mod = b.addModule("fw_cache_store", .{
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_wl_nor", .module = wl_nor_stub },
        },
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_module = b.createModule(.{
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_wl_nor", .module = wl_nor_stub },
        },
        .root_source_file = b.path("src/fw_cache_store.zig"),
        .target = target,
        .optimize = optimize,
    });
    const mount_module = b.createModule(.{
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_wl_nor", .module = wl_nor_stub },
        },
        .root_source_file = b.path("src/mount.zig"),
        .target = target,
        .optimize = optimize,
    });

    const test_step = b.step("test", "Run Zig fw_cache_store tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = root_mod })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = implementation_module })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = abi_module })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mount_module })).step);
}
