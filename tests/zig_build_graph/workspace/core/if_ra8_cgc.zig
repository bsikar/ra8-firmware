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
const ws = @import("../workspace.zig");

pub fn build(pb: *ws.PkgBuilder) void {
    const b = pb.b;
    const target = pb.target;
    const optimize = pb.optimize;
    _ = pb.addModule("if_ra8_cgc", .{
        .root_source_file = pb.path("src/if_ra8_cgc.zig"),
        .target = target,
        .optimize = optimize,
    });
    const fw_if_api_mod = pb.dependency("if", .{ .target = target, .optimize = optimize }).module("fw_if_api");
    const ra8_hal_mod = pb.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");

    const clock_map = b.createModule(.{
        .root_source_file = pb.path("src/internal/clock_map.zig"),
        .target = target,
        .optimize = optimize,
    });

    const map_abi = b.createModule(.{
        .root_source_file = pb.path("src/clock_map.zig"),
        .target = target,
        .optimize = optimize,
    });
    map_abi.addImport("clock_map", clock_map);
    map_abi.addImport("fw_if_api", fw_if_api_mod);

    const ops_abi = b.createModule(.{
        .imports = &.{ .{ .name = "fw_if_api", .module = fw_if_api_mod }, .{ .name = "ra8_hal", .module = ra8_hal_mod } },
        .root_source_file = pb.path("src/clock_ops.zig"),
        .target = target,
        .optimize = optimize,
    });
    ops_abi.addImport("clock_map_unit", map_abi);

    const root_module = b.createModule(.{
        .root_source_file = pb.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    root_module.addImport("clock_map_unit", map_abi);
    root_module.addImport("clock_ops_unit", ops_abi);

    root_module.addImport("clock_map", clock_map);

    const test_step = pb.addStep("test", "Run Zig if_ra8_cgc tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = clock_map })).step);

    const library = pb.addLibrary(.{
        .name = "if_ra8_cgc",
        .linkage = .static,
        .root_module = root_module,
    });
    // Bundle compiler_rt on hosted builds so standalone host test binaries
    // have Zig runtime helpers without shadowing newlib on Cortex-M.
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
}
