//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_wdt_supervisor`: the watchdog supervisor policy core
//! and exported entry points.
//!
//! Build option `off-target` defaults from the target (`true` on host,
//! `false` on freestanding).

const std = @import("std");
const ws = @import("../workspace.zig");

pub fn build(pb: *ws.PkgBuilder) void {
    const b = pb.b;
    const target = pb.target;
    const optimize = pb.optimize;
    _ = pb.addModule("fw_wdt_supervisor", .{
        .root_source_file = pb.path("src/fw_wdt_supervisor.zig"),
        .target = target,
        .optimize = optimize,
    });

    const off_target = pb.opts.off_target orelse (target.result.os.tag != .freestanding);

    const build_options = b.addOptions();
    build_options.addOption(bool, "off_target", off_target);

    const library_module = b.createModule(.{
        .root_source_file = pb.path("src/wdt_supervisor.zig"),
        .target = target,
        .optimize = optimize,
    });
    library_module.addOptions("build_config", build_options);

    const library = pb.addLibrary(.{
        .name = "fw_wdt_supervisor",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;

    const implementation_module = b.createModule(.{
        .root_source_file = pb.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const internal_tests = b.addTest(.{ .root_module = implementation_module });

    const abi_module = b.createModule(.{
        .root_source_file = pb.path("src/wdt_supervisor.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_module.addOptions("build_config", build_options);

    const abi_test_module = b.createModule(.{
        .root_source_file = pb.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const test_step = pb.addStep("test", "Run Zig fw_wdt_supervisor tests");
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_abi_tests.step);
}
