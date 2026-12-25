//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Static archive wiring for `fw_core` and `fw_arch_armv8m`, linked into every
//! firmware image for freestanding runtime primitives (`memcpy`, `memset`,
//! `str*`, `abs`), singleton runtime services (log backend, timebase, fault
//! block), and Armv8-M fault/arch primitives.
//!
//! Apps import `fw_core` natively via `@import("fw_core")` (wired in
//! `cross_image_zig.zig`); this archive provides the single linked runtime
//! instance per CPU target (Cortex-M85 vs. Cortex-M33).

const std = @import("std");
const workspace = @import("workspace/all.zig");
const arm_flags = @import("arm_flags.zig");

/// Workspace dependency name and archive artifact name for `fw_core`.
pub const lib_name = "fw_core";

/// Workspace dependency name and archive artifact name for `fw_arch_armv8m`.
pub const arch_lib_name = "fw_arch_armv8m";

/// `fw_core` archive built for a specific Cortex-M CPU model (M85 or M33).
pub fn forCpu(
    b: *std.Build,
    cpu_model: *const std.Target.Cpu.Model,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const target = b.resolveTargetQuery(arm_flags.hardFloatQuery(cpu_model, null));
    return forTarget(b, target, optimize);
}

/// `fw_core` archive for an already-resolved target.
pub fn forTarget(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const dependency = workspace.dependency(b, lib_name, .{
        .target = target,
        .optimize = optimize,
    });
    return dependency.artifact(lib_name).getEmittedBin();
}

/// `fw_arch_armv8m` archive built for a specific Cortex-M CPU model (M85 or M33).
pub fn archForCpu(
    b: *std.Build,
    cpu_model: *const std.Target.Cpu.Model,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const target = b.resolveTargetQuery(arm_flags.hardFloatQuery(cpu_model, null));
    return archForTarget(b, target, optimize);
}

/// `fw_arch_armv8m` archive for an already-resolved target.
pub fn archForTarget(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const dependency = workspace.dependency(b, arch_lib_name, .{
        .target = target,
        .optimize = optimize,
    });
    return dependency.artifact(arch_lib_name).getEmittedBin();
}
