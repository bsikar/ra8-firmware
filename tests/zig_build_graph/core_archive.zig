//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The `fw_core` Zig archive, which every image links.
//!
//! `cmake/ra8_app/sources.cmake` registers it unconditionally and says so in
//! the guard it hands to `_ra8_app_require_compilable_lib()`: "links fw_core
//! into every app". That is not a convenience. `libs/fw_core/src` holds no
//! `.c` at all, so the archive is the ONLY place an image can get
//! the freestanding runtime primitives (`memcpy`, `memset`, `str*`, `abs`) the
//! compiler emits calls to from ordinary struct assignment, alongside every
//! other fw_core port: the log backend, the timebase, the fault block.
//!
//! `libs/fw_core/build.zig` composes the two host archives into ONE named
//! `fw_core` when the target is freestanding, because
//! `_ra8_zig_build_archive()` names a cross-built archive `lib<lib>.a` and so
//! can only ever fetch `libfw_core.a`. Asking for `fw_core` at an ARM target
//! is therefore asking for both roots together, which is what an image wants.

const std = @import("std");
const workspace = @import("workspace/all.zig");
const arm_flags = @import("arm_flags.zig");

/// The dependency name, the artifact name and the archive basename are all
/// this one string; see the build.zig comment above for why they must be.
pub const lib_name = "fw_core";

/// The Armv8-M arch backend archive (`libs/fw_fw_arch_armv8m/`, RA8FW-300), linked
/// alongside `fw_core` into every firmware image.
pub const arch_lib_name = "fw_arch_armv8m";

/// An image's own core. `cpu_model` is the consumer's, not the app's: the M33
/// half of a dual-core app links an archive built for cortex_m33 even though
/// the app's main image is M85, because these names have to be present in each
/// image's own instruction set (cmake/ra8_add_app.cmake, the CPU1 expansion).
pub fn forCpu(
    b: *std.Build,
    cpu_model: *const std.Target.Cpu.Model,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const target = b.resolveTargetQuery(arm_flags.hardFloatQuery(cpu_model, null));
    return forTarget(b, target, optimize);
}

/// The same archive when the caller already resolved the target.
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

/// `fw_arch_armv8m` built for a specific Cortex-M CPU model (M85 or M33).
pub fn archForCpu(
    b: *std.Build,
    cpu_model: *const std.Target.Cpu.Model,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const target = b.resolveTargetQuery(arm_flags.hardFloatQuery(cpu_model, null));
    return archForTarget(b, target, optimize);
}

/// `fw_arch_armv8m` for an already-resolved target.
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
