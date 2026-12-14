//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig implementation of `ra8_tz_secure_boot`.
//!
//! The library CMake links, plus the tests. The membrane
//! (`src/ra8_tz_secure_boot_abi.zig`) is the archive's root: it owns every
//! symbol `inc/` declares, so the four C translation units are gone and both
//! the host suite and the ARM cross build consume this archive behind the
//! unchanged C headers.
//!
//! One build option, `enable-root-of-trust`, carries the C's
//! `RA8_ENABLE_ROOT_OF_TRUST` switch: whether the NS image must authenticate
//! before BLXNS. It defaults off, exactly as the C did.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    _ = b.addModule("ra8_tz_secure_boot", .{
        .root_source_file = b.path("src/ra8_tz_secure_boot.zig"),
        .target = target,
        .optimize = optimize,
    });
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");

    const regs_module = b.addModule("tz_regs", .{
        .root_source_file = b.path("src/internal/regs.zig"),
    });
    _ = b.addModule("ns_rot_header", .{
        .root_source_file = b.path("ns/ra8_ns_rot_header.zig"),
        .imports = &.{.{ .name = "tz_regs", .module = regs_module }},
    });

    const root_of_trust = b.option(
        bool,
        "enable-root-of-trust",
        "Require the NS image to authenticate before BLXNS (RA8_ENABLE_ROOT_OF_TRUST)",
    ) orelse false;

    // The installed archive reaches its registers by address on every build;
    // the host test suites back those addresses with the fake MMIO map. The
    // Zig unit tests below have no map, so they record into a capture.
    const host_capture = b.option(
        bool,
        "host-capture",
        "Record host register accesses instead of performing them",
    ) orelse false;

    const options = b.addOptions();
    options.addOption(bool, "root_of_trust", root_of_trust);
    options.addOption(bool, "host_capture", host_capture);

    const test_options = b.addOptions();
    test_options.addOption(bool, "root_of_trust", root_of_trust);
    test_options.addOption(bool, "host_capture", true);

    const library_module = b.createModule(.{
        .imports = &.{.{ .name = "ra8_hal", .module = hal_mod }},
        .root_source_file = b.path("src/ra8_tz_secure_boot_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    library_module.addOptions("build_options", options);

    const library = b.addLibrary(.{
        .name = "ra8_tz_secure_boot",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const implementation_module = b.createModule(.{
        .imports = &.{.{ .name = "ra8_hal", .module = hal_mod }},
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    implementation_module.addOptions("build_options", test_options);

    const internal_test_module = b.createModule(.{
        .root_source_file = b.path("tests/internal_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    internal_test_module.addImport("implementation", implementation_module);

    const internal_tests = b.addTest(.{ .root_module = internal_test_module });
    const run_internal_tests = b.addRunArtifact(internal_tests);

    // The membrane, compiled as its own test roots so both the internal
    // unit suite and the exported C ABI tests exercise the same build_options.
    const abi_module = b.createModule(.{
        .imports = &.{.{ .name = "ra8_hal", .module = hal_mod }},
        .root_source_file = b.path("src/ra8_tz_secure_boot_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_module.addOptions("build_options", test_options);

    const unit_test_module = b.createModule(.{
        .root_source_file = b.path("tests/unit_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    unit_test_module.addImport("abi", abi_module);
    const unit_tests = b.addTest(.{ .root_module = unit_test_module });
    const run_unit_tests = b.addRunArtifact(unit_tests);

    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);

    const abi_tests = b.addTest(.{ .root_module = abi_test_module });
    const run_abi_tests = b.addRunArtifact(abi_tests);

    const test_step = b.step("test", "Run Zig ra8_tz_secure_boot tests");
    test_step.dependOn(&run_unit_tests.step);
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_abi_tests.step);
}
