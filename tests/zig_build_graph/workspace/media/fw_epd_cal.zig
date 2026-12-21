//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_epd_cal`: installs the static ABI archive and runs
//! unit tests for the record codec and exported API.
//!
//! `-Dbench-vcom-mv=<millivolts>` and `-Dproduction-build` are mutually
//! exclusive and trigger a compile error if both are enabled.

const std = @import("std");
const ws = @import("../workspace.zig");

pub fn build(pb: *ws.PkgBuilder) void {
    const b = pb.b;
    const target = pb.target;
    const optimize = pb.optimize;
    const core_mod = pb.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");

    const bench_vcom_mv = pb.opts.bench_vcom_mv;
    const production_build = pb.opts.production_build orelse false;

    const build_config = b.addOptions();
    build_config.addOption(?u16, "bench_vcom_mv", bench_vcom_mv);
    build_config.addOption(bool, "production_build", production_build);

    _ = pb.addModule("fw_epd_cal", .{
        .root_source_file = pb.path("src/internal/root.zig"),
    });

    const library_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = pb.path("src/fw_epd_cal.zig"),
        .target = target,
        .optimize = optimize,
    });
    library_module.addOptions("build_config", build_config);

    const library = pb.addLibrary(.{
        .name = "fw_epd_cal",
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
        .root_source_file = pb.path("src/fw_epd_cal.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_module.addOptions("build_config", build_config);

    const internal_tests = b.addTest(.{ .root_module = implementation_module });

    const abi_test_module = b.createModule(.{
        .root_source_file = pb.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const test_step = pb.addStep("test", "Run Zig fw_epd_cal tests");
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_abi_tests.step);
}
