//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_devcfg`: device-configuration record codec, extra-MRAM
//! store, and exported entry points.
//!
//! Build option `off-target` defaults from the target (`true` on host shadow,
//! `false` on silicon extra-MRAM).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");

    // The C wrote this as `#ifdef RA8_OFF_TARGET`, set only by the host unit
    // build. A freestanding target is silicon by definition, so derive the
    // default and let an explicit -Doff-target override it.
    const off_target = b.option(
        bool,
        "off-target",
        "Back the default store with a host RAM shadow instead of the extra-MRAM window",
    ) orelse (target.result.os.tag != .freestanding);

    const enable_test_hooks = b.option(
        bool,
        "enable-test-hooks",
        "Export devcfg test/provisioning helper hooks (default: true off-target, false on silicon)",
    ) orelse off_target;

    const build_options = b.addOptions();
    build_options.addOption(bool, "off_target", off_target);
    build_options.addOption(bool, "enable_test_hooks", enable_test_hooks);

    _ = b.addModule("ra8_devcfg", .{
        .root_source_file = b.path("src/ra8_devcfg.zig"),
        .target = target,
        .optimize = optimize,
    });

    const library_module = b.createModule(.{
        .imports = &.{ .{ .name = "fw_core", .module = core_mod }, .{ .name = "ra8_hal", .module = hal_mod } },
        .root_source_file = b.path("src/devcfg.zig"),
        .target = target,
        .optimize = optimize,
    });
    library_module.addOptions("build_config", build_options);

    const library = b.addLibrary(.{
        .name = "ra8_devcfg",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_module = b.createModule(.{
        .imports = &.{ .{ .name = "fw_core", .module = core_mod }, .{ .name = "ra8_hal", .module = hal_mod } },
        .root_source_file = b.path("src/devcfg.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_module.addOptions("build_config", build_options);

    const internal_tests = b.addTest(.{ .root_module = implementation_module });

    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const store_module = b.createModule(.{
        .imports = &.{ .{ .name = "fw_core", .module = core_mod }, .{ .name = "ra8_hal", .module = hal_mod } },
        .root_source_file = b.path("src/store_extra_mram.zig"),
        .target = target,
        .optimize = optimize,
    });
    store_module.addOptions("build_config", build_options);

    const store_test_module = b.createModule(.{
        .root_source_file = b.path("tests/store_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    store_test_module.addImport("store", store_module);
    const store_tests = b.addTest(.{ .root_module = store_test_module });

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const run_store_tests = b.addRunArtifact(store_tests);
    const test_step = b.step("test", "Run Zig ra8_devcfg tests");
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_abi_tests.step);
    test_step.dependOn(&run_store_tests.step);
}
