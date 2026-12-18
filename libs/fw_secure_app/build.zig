//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_secure_app`: the key vault, OTA bank-swap commit gate,
//! TRNG, AES/CMAC, and key-import modules plus exported ABI membrane.
//!
//! Build options:
//! * `off-target`: keep host shadows and software entropy stand-in (defaults
//!   from the target).
//! * `insecure-stub-crypto`: explicit dev/eval opt-in (defaults false).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    _ = b.addModule("fw_secure_app", .{
        .root_source_file = b.path("src/fw_secure_app.zig"),
        .target = target,
        .optimize = optimize,
    });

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

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/fw_secure_app_abi.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    library_module.addOptions("build_config", build_options);

    const library = b.addLibrary(.{
        .name = "fw_secure_app",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig fw_secure_app tests");

    const unit_test_module = b.createModule(.{
        .root_source_file = b.path("src/fw_secure_app_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    unit_test_module.addOptions("build_config", build_options);
    const unit_tests = b.addTest(.{ .root_module = unit_test_module });
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);

    addAbiTests(b, target, optimize, test_step);
}

/// Drive the C membrane through a linked archive on both sides of the
/// fail-closed split, whatever this build's own options say.
///
/// The membrane screens some arguments before the vault sees them, so the order
/// of those screens is tested at the exported symbol. `vault` comes from the
/// same source under the same options, so the test knows which side it is on
/// without restating the switch.
fn addAbiTests(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    test_step: *std.Build.Step,
) void {
    // `vault.enabled` is `off_target or insecure_stub_crypto`; with the second
    // held false, `off_target` alone picks the side.
    for ([_]bool{ true, false }) |off_target| {
        const abi_options = b.addOptions();
        abi_options.addOption(bool, "off_target", off_target);
        abi_options.addOption(bool, "insecure_stub_crypto", false);

        const abi_library_module = b.createModule(.{
            .root_source_file = b.path("src/fw_secure_app_abi.zig"),
            .target = target,
            .optimize = optimize,
        });
        abi_library_module.addOptions("build_config", abi_options);
        const abi_library = b.addLibrary(.{
            .name = if (off_target) "fw_secure_app_enabled" else "fw_secure_app_fail_closed",
            .linkage = .static,
            .root_module = abi_library_module,
        });

        const vault_module = b.createModule(.{
            .root_source_file = b.path("src/internal/vault.zig"),
            .target = target,
            .optimize = optimize,
        });
        vault_module.addOptions("build_config", abi_options);
        const test_module = b.createModule(.{
            .root_source_file = b.path("tests/abi_test.zig"),
            .target = target,
            .optimize = optimize,
        });
        test_module.addImport("vault", vault_module);
        test_module.linkLibrary(abi_library);
        const tests = b.addTest(.{ .root_module = test_module });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }
}
