//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 package for first-party NOR/NAND flash
//! wear-leveling block storage (`ra8_zig_levelx`), built to retire vendored
//! LevelX (`RA8FW-1611`).
//!
//! Exports:
//! - Zig module `ra8_zig_levelx` (`src/root.zig`)
//! - Static library `libra8_zig_levelx.a` (`src/c_abi.zig`, C header `inc/ra8_zig_levelx.h`)
//! - Host simulation & torn-write fault-injection test suite (`zig build test`)

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const core_mod = b.addModule("ra8_zig_levelx", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const abi_mod = b.createModule(.{
        .root_source_file = b.path("src/c_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_mod.addImport("ra8_zig_levelx", core_mod);

    const lib = b.addLibrary(.{
        .name = "ra8_zig_levelx",
        .linkage = .static,
        .root_module = abi_mod,
    });
    lib.bundle_compiler_rt = lib.root_module.resolved_target.?.result.os.tag != .freestanding;
    lib.root_module.pic = true;
    b.installArtifact(lib);

    const test_step = b.step("test", "Run ra8_zig_levelx unit, simulation, and fault-injection tests");

    const test_files = [_][]const u8{
        "tests/core_test.zig",
        "tests/nor_test.zig",
        "tests/nand_test.zig",
        "tests/fault_test.zig",
        "tests/c_abi_test.zig",
    };

    for (test_files) |tf| {
        const tm = b.createModule(.{
            .root_source_file = b.path(tf),
            .target = target,
            .optimize = optimize,
        });
        tm.addImport("ra8_zig_levelx", core_mod);
        tm.addImport("c_abi", abi_mod);
        const t = b.addTest(.{ .root_module = tm });
        const run_t = b.addRunArtifact(t);
        test_step.dependOn(&run_t.step);
    }
}
