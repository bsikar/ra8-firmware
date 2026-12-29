//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `if_ra8_cgc`, the RA8 chip adapter behind the neutral
//! `fw_if_clock` port.
//!
//! Two membranes over one pure table. `clock_map_abi` is the table's own
//! export; `clock_ops_abi` is the three ops, which reach `ra8_cgc`,
//! `ra8_mstp` and `fw_clock_bind` as externs resolved at the final link. Only
//! the table can run on the host without a peripheral block, so only the
//! table has a standalone unit test here; the ops are covered by the host
//! integration suite in `tests/if/`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const fw_if_api_mod = b.dependency("if", .{ .target = target, .optimize = optimize }).module("fw_if_api");
    const cgc_mod = b.addModule("if_ra8_cgc", .{
        .root_source_file = b.path("src/if_ra8_cgc.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_if_api", .module = fw_if_api_mod }},
    });
    const ra8_hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");

    const clock_map = b.createModule(.{
        .root_source_file = b.path("src/internal/clock_map.zig"),
        .target = target,
        .optimize = optimize,
    });

    const map_abi = b.createModule(.{
        .root_source_file = b.path("src/clock_map.zig"),
        .target = target,
        .optimize = optimize,
    });
    map_abi.addImport("clock_map", clock_map);
    map_abi.addImport("fw_if_api", fw_if_api_mod);

    const ops_abi = b.createModule(.{
        .imports = &.{ .{ .name = "fw_if_api", .module = fw_if_api_mod }, .{ .name = "ra8_hal", .module = ra8_hal_mod } },
        .root_source_file = b.path("src/clock_ops.zig"),
        .target = target,
        .optimize = optimize,
    });
    ops_abi.addImport("clock_map_unit", map_abi);
    cgc_mod.addImport("clock_map_unit", map_abi);
    cgc_mod.addImport("clock_ops_unit", ops_abi);

    const root_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    root_module.addImport("clock_map_unit", map_abi);
    root_module.addImport("clock_ops_unit", ops_abi);

    root_module.addImport("clock_map", clock_map);

    const test_step = b.step("test", "Run Zig if_ra8_cgc tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = clock_map })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = map_abi })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = ops_abi })).step);

    const library = b.addLibrary(.{
        .name = "if_ra8_cgc",
        .linkage = .static,
        .root_module = root_module,
    });
    // Bundle compiler_rt on hosted builds so standalone host test binaries
    // have Zig runtime helpers without shadowing newlib on Cortex-M.
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    b.installArtifact(library);
}
