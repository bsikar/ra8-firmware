//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_audio`: the audio facade plus memory and PDM source
//! backends rooted at `src/root.zig`, plus lossless/lossy codecs, DSP,
//! music library, and harness suites (`RA8FW-1664`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");

    const audio_abi_types_mod = b.addModule("audio_abi_types", .{
        .root_source_file = b.path("src/abi_types.zig"),
    });

    const root_mod = b.addModule("fw_audio", .{
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "audio_abi_types", .module = audio_abi_types_mod },
        },
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const library = b.addLibrary(.{
        .name = "fw_audio",
        .linkage = .static,
        .root_module = root_mod,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const audio_module = b.createModule(.{
        .root_source_file = b.path("src/source_memory.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "audio_abi_types", .module = audio_abi_types_mod }},
    });

    const internal_tests = b.addTest(.{ .root_module = implementation_module });
    const audio_tests = b.addTest(.{ .root_module = audio_module });

    const test_step = b.step("test", "Run Zig fw_audio tests");
    test_step.dependOn(&b.addRunArtifact(internal_tests).step);
    test_step.dependOn(&b.addRunArtifact(audio_tests).step);

    const sub_lanes = [_][]const u8{ "lossless", "lossy", "dsp", "library", "harness" };
    for (sub_lanes) |lane| {
        const mod_path = b.fmt("src/{s}/root.zig", .{lane});
        const sub_mod = b.createModule(.{
            .root_source_file = b.path(mod_path),
            .target = target,
            .optimize = optimize,
        });
        const sub_mod_tests = b.addTest(.{ .root_module = sub_mod });
        test_step.dependOn(&b.addRunArtifact(sub_mod_tests).step);
    }
}
