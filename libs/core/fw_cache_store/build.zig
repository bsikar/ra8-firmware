//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_cache_store`: Zig NOR cache store module (no static archive).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");

    // Standalone tests inject `cache_fake.norOps()`; workspace builds bind `ra8_wear_level_nor`.
    const stub_wf = b.addWriteFiles();
    const stub_src = stub_wf.add("wl_nor_stub.zig",
        \\const fw_core = @import("fw_core");
        \\pub fn formatPartition(_: ?*anyopaque, _: ?*const anyopaque) fw_core.err.Err { return fw_core.err.hw_init_failed; }
        \\pub fn openPartition(_: ?*anyopaque, _: ?*const anyopaque) fw_core.err.Err { return fw_core.err.hw_init_failed; }
        \\pub fn closePartition(_: ?*anyopaque) fw_core.err.Err { return fw_core.err.hw_init_failed; }
        \\pub fn readPartitionSector(_: ?*anyopaque, _: u32, _: ?[*]u8) fw_core.err.Err { return fw_core.err.hw_init_failed; }
        \\pub fn writePartitionSector(_: ?*anyopaque, _: u32, _: ?[*]const u8) fw_core.err.Err { return fw_core.err.hw_init_failed; }
        \\pub fn releasePartitionSector(_: ?*anyopaque, _: u32) fw_core.err.Err { return fw_core.err.hw_init_failed; }
        \\
    );
    const wl_nor_stub = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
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
