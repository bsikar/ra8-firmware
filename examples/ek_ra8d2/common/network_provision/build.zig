//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `examples/ek_ra8d2/common/network_provision` (RA8FW-1547).
//! Exports both a reusable Zig module (`network_provision`) and the static C ABI
//! archive (`ra8_net_provision`) implemented in pure Zig.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const unwind: ?std.lang.UnwindTables = if (target.result.os.tag == .freestanding) .none else null;

    const module = b.addModule("network_provision", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .unwind_tables = unwind,
    });

    const library = b.addLibrary(.{
        .name = "ra8_net_provision",
        .linkage = .static,
        .root_module = module,
    });
    // Avoid pulling soft-float compiler_rt libm into freestanding ARM links.
    library.bundle_compiler_rt = target.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const test_mod = b.createModule(.{
        .root_source_file = b.path("tests/net_provision_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_mod.addImport("network_provision", module);
    const tests = b.addTest(.{ .root_module = test_mod });

    const test_step = b.step("test", "Run Zig network_provision tests");
    test_step.dependOn(&b.addRunArtifact(tests).step);
    const inline_tests = b.addTest(.{ .root_module = module });
    test_step.dependOn(&b.addRunArtifact(inline_tests).step);
}
