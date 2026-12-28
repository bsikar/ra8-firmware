//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_secure_app`: pure-Zig key vault, OTA commit gate,
//! TRNG, AES/CMAC, and key-import module (no static archive).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const off_target = b.option(
        bool,
        "off-target",
        "Keep the host shadows and the software entropy stand-in",
    ) orelse (target.result.os.tag != .freestanding);

    const insecure_stub_crypto = b.option(
        bool,
        "insecure-stub-crypto",
        "Declare this an insecure dev/eval image; never for production",
    ) orelse false;

    const build_options = b.addOptions();
    build_options.addOption(bool, "off_target", off_target);
    build_options.addOption(bool, "insecure_stub_crypto", insecure_stub_crypto);

    const root_mod = b.addModule("fw_secure_app", .{
        .root_source_file = b.path("src/fw_secure_app.zig"),
        .target = target,
        .optimize = optimize,
    });
    root_mod.addOptions("build_config", build_options);

    const test_step = b.step("test", "Run Zig fw_secure_app tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = root_mod })).step);

    for ([_]bool{ true, false }) |side_off_target| {
        const side_opts = b.addOptions();
        side_opts.addOption(bool, "off_target", side_off_target);
        side_opts.addOption(bool, "insecure_stub_crypto", false);

        const side_mod = b.createModule(.{
            .root_source_file = b.path("src/fw_secure_app.zig"),
            .target = target,
            .optimize = optimize,
        });
        side_mod.addOptions("build_config", side_opts);

        const test_module = b.createModule(.{
            .root_source_file = b.path("tests/abi.zig"),
            .target = target,
            .optimize = optimize,
        });
        test_module.addImport("fw_secure_app", side_mod);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_module })).step);
    }
}
