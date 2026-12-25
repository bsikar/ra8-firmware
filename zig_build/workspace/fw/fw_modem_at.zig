//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_modem_at`: the AT-command line accumulator, classifier
//! table, and exported entry points.

const std = @import("std");
const ws = @import("../workspace.zig");

pub fn build(pb: *ws.PkgBuilder) void {
    const b = pb.b;
    const target = pb.target;
    const optimize = pb.optimize;
    const core_mod = pb.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const test_helpers = pb.opts.test_helpers orelse false;

    const build_options = b.addOptions();
    build_options.addOption(bool, "test_helpers", test_helpers);

    const library_module = pb.addModule("fw_modem_at", .{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = pb.path("src/modem_at.zig"),
        .target = target,
        .optimize = optimize,
    });
    library_module.addOptions("build_options", build_options);

    const library = pb.addLibrary(.{
        .name = if (test_helpers) "fw_modem_at_test_helpers" else "fw_modem_at",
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
    const abi_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = pb.path("src/modem_at.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_module.addOptions("build_options", build_options);

    const internal_tests = b.addTest(.{ .root_module = implementation_module });

    const abi_test_module = b.createModule(.{
        .root_source_file = pb.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    const test_helpers_module = b.createModule(.{
        .root_source_file = pb.path("src/fw_modem_at_test_helpers.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_helpers_module.addImport("abi", abi_module);
    abi_test_module.addImport("test_helpers", test_helpers_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const test_step = pb.addStep("test", "Run Zig fw_modem_at tests");
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_abi_tests.step);
}
