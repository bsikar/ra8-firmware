//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_rot`, the root of trust: image verification
//! (SHA-256 + ECDSA-P256 against the provisioned root public key) and the
//! anti-rollback counter behind it.
//!
//! The library is Zig only; it has no C implementation. It lived inside
//! `ra8_dfu` while it was being ported, which left its archive
//! unreachable: `cmake/ra8_app/sources.cmake` resolves a `LIBS` entry to
//! `libs/<name>`, so the four apps that declare `LIBS ra8_rot` resolved
//! nothing and linked no root of trust at all. Its own directory is what
//! makes those declarations true.
//!
//! Each unit under `src/internal/` is a module the tests import directly, so
//! the decision tables are driven without an engine behind them.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

/// Every unit under `src/internal/`, with the exported ABI surface that wraps
/// it and the test that drives it. Adding a unit means adding one row.
const units = [_]struct {
    name: []const u8,
    abi_source: []const u8,
    test_source: []const u8,
}{
    .{
        .name = "rot",
        .abi_source = "src/rot_abi.zig",
        .test_source = "tests/rot_test.zig",
    },
    .{
        .name = "antirollback",
        .abi_source = "src/antirollback_abi.zig",
        .test_source = "tests/antirollback_test.zig",
    },
    .{
        .name = "enc_key",
        .abi_source = "src/enc_key_abi.zig",
        .test_source = "tests/enc_key_test.zig",
    },
    .{
        .name = "dfu_decrypt",
        .abi_source = "src/dfu_decrypt_abi.zig",
        .test_source = "tests/dfu_decrypt_test.zig",
    },
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).module("ra8_core");
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const psa_mod = b.dependency("ra8_psa_crypto", .{ .target = target, .optimize = optimize }).module("ra8_psa_crypto");


    const root_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const test_step = b.step("test", "Run Zig ra8_rot tests");

    const rot_facade = b.addModule("ra8_rot", .{
        .root_source_file = b.path("src/ra8_rot.zig"),
        .target = target,
        .optimize = optimize,
    });
    var enc_key_mod: ?*std.Build.Module = null;

    inline for (units) |unit| {
        const logic = b.createModule(.{
            .root_source_file = b.path(b.fmt("src/internal/{s}.zig", .{unit.name})),
            .target = target,
            .optimize = optimize,
        });
        if (comptime std.mem.eql(u8, unit.name, "enc_key")) {
            enc_key_mod = logic;
        }
        if (comptime std.mem.eql(u8, unit.name, "dfu_decrypt")) {
            logic.addImport("enc_key", enc_key_mod.?);
        }

        const abi = b.createModule(.{
            .root_source_file = b.path(unit.abi_source),
            .target = target,
            .optimize = optimize,
        });
        abi.addImport(unit.name, logic);
        abi.addImport("ra8_core", core_mod);
        abi.addImport("ra8_hal", hal_mod);
        abi.addImport("ra8_psa_crypto", psa_mod);
        abi.addImport("ra8_rot", rot_facade);
        root_module.addImport(b.fmt("{s}_abi", .{unit.name}), abi);

        const unit_test = b.createModule(.{
            .root_source_file = b.path(unit.test_source),
            .target = target,
            .optimize = optimize,
        });
        unit_test.addImport(unit.name, logic);
        const tests = b.addTest(.{ .root_module = unit_test });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }

    const library = b.addLibrary(.{
        .name = "ra8_rot",
        .linkage = .static,
        .root_module = root_module,
    });
    // The host C test executables are linked by the system toolchain rather
    // than by `zig cc`, so nothing else on that link line provides Zig's
    // runtime helpers.
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.link_function_sections = true;
    library.link_data_sections = true;
    b.installArtifact(library);
}
