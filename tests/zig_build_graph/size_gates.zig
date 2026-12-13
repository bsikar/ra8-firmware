//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root build graph bridge for `stack-usage` (RA8FW-1494) and `app-sizes` (RA8FW-1495).

const std = @import("std");

pub const stack_usage_desc = "Enforce per-function STACK_BYTES budgets across .su files";
pub const app_sizes_desc = "Emit ELF text/data/bss size report across zig-out/arm/*.elf";

pub fn add(
    b: *std.Build,
    stack_step: *std.Build.Step,
    sizes_step: *std.Build.Step,
    zig_test_step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) void {
    const lib_mod = b.createModule(.{
        .root_source_file = b.path("tools/ra8_size_gates/src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const exe = b.addExecutable(.{
        .name = "ra8_size_gates",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/ra8_size_gates/src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    const run_su = b.addRunArtifact(exe);
    run_su.addArgs(&.{ "stack-usage", "--allow-empty" });
    stack_step.dependOn(&run_su.step);

    const run_sz = b.addRunArtifact(exe);
    run_sz.addArgs(&.{ "app-sizes", "--allow-empty" });
    sizes_step.dependOn(&run_sz.step);

    const test_mod = b.createModule(.{
        .root_source_file = b.path("tools/ra8_size_gates/tests/size_gates_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_mod.addImport("gates_lib", lib_mod);
    zig_test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_mod })).step);
}
