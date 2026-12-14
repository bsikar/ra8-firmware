//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The ABI-export audit slice of the root build graph.
//! Proves via `abi_export_check` that every migrated Zig library archive
//! defines all non-static/inline C declarations in its `inc/*.h` headers,
//! plus a negative control against `libra8_box.a`.

const std = @import("std");
const cross_build = @import("cross_build.zig");

/// Wire `abi_export_check` unit tests, negative control, and full package
/// export audit onto `step`.
pub fn add(
    b: *std.Build,
    step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) void {
    const box_archive = b.dependency("ra8_box", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_box");

    const export_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/zig_build_graph/abi_export_check_test.zig"),
            .target = b.graph.host,
        }),
    });
    const run_export_tests = b.addRunArtifact(export_tests);
    step.dependOn(&run_export_tests.step);

    const nm_exe = cross_build.findProgram(b, "nm") orelse
        cross_build.findProgram(b, "llvm-nm") orelse
        "-";
    const export_tool = b.addExecutable(.{
        .name = "abi_export_check",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/zig_build_graph/abi_export_check.zig"),
            .target = b.graph.host,
        }),
    });

    const export_negative = b.addRunArtifact(export_tool);
    export_negative.setName("abi export negative missing_symbol");
    export_negative.setCwd(b.path("."));
    export_negative.addArg("negative");
    export_negative.addArg(nm_exe);
    export_negative.addFileArg(box_archive.getEmittedBin());
    _ = export_negative.addOutputFileArg("export_negative.ok");
    export_negative.expectExitCode(0);
    step.dependOn(&export_negative.step);

    const export_all = b.addRunArtifact(export_tool);
    export_all.setName("abi export check all");
    export_all.setCwd(b.path("."));
    export_all.has_side_effects = true;
    export_all.addArg("all");
    export_all.addFileArg(std.Build.LazyPath.zig_exe);
    export_all.addArg(nm_exe);
    export_all.addDirectoryArg(std.Build.LazyPath.cache_root);
    _ = export_all.addOutputFileArg("export_all.ok");
    export_all.expectExitCode(0);
    step.dependOn(&export_all.step);
}
