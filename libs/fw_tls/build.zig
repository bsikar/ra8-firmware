//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the consolidated pure-Zig `fw_tls` library:
//!   - Exposes Zig module `fw_tls` (RFC 8446 TLS 1.3 stack, X.509 v3 verifier,
//!     RSIP/software crypto provider).
//!   - Installs static archive `fw_tls` exporting the `ra8_tls_*` C ABI.
//!   - Option `off-target` switches the C ABI facade between the loopback
//!     stand-in (`backend_fake.zig`, default on host) and the pure-Zig TLS 1.3
//!     backend (`backend_tls13.zig`, default on freestanding targets).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;

    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");

    const off_target = b.option(
        bool,
        "off-target",
        "Use the loopback transport stand-in instead of the pure-Zig TLS 1.3 backend",
    ) orelse (target.result.os.tag != .freestanding);

    const build_options = b.addOptions();
    build_options.addOption(bool, "off_target", off_target);

    const tls_module = b.addModule("fw_tls", .{
        .root_source_file = b.path("src/tls.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const library_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    library_module.addOptions("build_config", build_options);

    const library = b.addLibrary(.{
        .name = "fw_tls",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const crypto_compat_mod = b.createModule(.{
        .root_source_file = b.path("src/internal/core/crypto_compat.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    crypto_compat_mod.addImport("fw_tls", tls_module);
    const compat_lib = b.addLibrary(.{
        .name = "fw_tls_compat",
        .linkage = .static,
        .root_module = crypto_compat_mod,
    });
    compat_lib.bundle_compiler_rt = !is_freestanding;
    compat_lib.link_function_sections = true;
    compat_lib.link_data_sections = true;
    b.installArtifact(compat_lib);

    const tls_compat_mod = b.createModule(.{
        .root_source_file = b.path("src/internal/core/tls_compat.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    tls_compat_mod.addImport("fw_tls", tls_module);
    const mbedtls_lib = b.addLibrary(.{
        .name = "fw_tls_mbedtls",
        .linkage = .static,
        .root_module = tls_compat_mod,
    });
    mbedtls_lib.bundle_compiler_rt = !is_freestanding;
    mbedtls_lib.link_function_sections = true;
    mbedtls_lib.link_data_sections = true;
    b.installArtifact(mbedtls_lib);

    const test_step = b.step("test", "Run consolidated Zig fw_tls unit, vector, and handshake tests");
    const root_tests = b.addTest(.{ .root_module = tls_module });
    test_step.dependOn(&b.addRunArtifact(root_tests).step);
    const crypto_compat_tests = b.addTest(.{ .root_module = crypto_compat_mod });
    test_step.dependOn(&b.addRunArtifact(crypto_compat_tests).step);

    const internal_mod = b.createModule(.{
        .root_source_file = b.path("src/internal/facade.zig"),
        .target = target,
        .optimize = optimize,
    });
    internal_mod.addImport("fw_core", core_mod);
    internal_mod.addOptions("build_config", build_options);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = internal_mod })).step);

    const core_test_suites = [_][]const u8{
        "tests/crypto_test.zig",
        "tests/x509_test.zig",
        "tests/tls_vectors_test.zig",
        "tests/handshake_test.zig",
        "tests/constant_time_test.zig",
        "tests/wycheproof_test.zig",
        "tests/mtls_test.zig",
        "tests/resumption_alpn_test.zig",
        "tests/hrr_frag_test.zig",
        "tests/endurance_test.zig",
        "tests/interop_test.zig",
    };
    for (core_test_suites) |suite_path| {
        const mod = b.createModule(.{
            .root_source_file = b.path(suite_path),
            .target = target,
            .optimize = optimize,
        });
        mod.addImport("fw_tls", tls_module);
        const t = b.addTest(.{ .root_module = mod });
        test_step.dependOn(&b.addRunArtifact(t).step);
    }

    // Freestanding Cortex-M85 compile gate (forces full codegen with zero heap/OS).
    const compat_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/compat_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    compat_test_mod.addImport("crypto_compat", crypto_compat_mod);
    compat_test_mod.addImport("tls_compat", tls_compat_mod);
    const compat_test = b.addTest(.{ .root_module = compat_test_mod });
    compat_test.root_module.linkLibrary(compat_lib);
    test_step.dependOn(&b.addRunArtifact(compat_test).step);

    const freestanding_step = b.step("freestanding-check", "Verify freestanding thumb-freestanding-eabihf Cortex-M85 codegen");
    const m85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const m85_options = b.addOptions();
    m85_options.addOption(bool, "off_target", false);

    const m85_tls_mod = b.createModule(.{
        .root_source_file = b.path("src/tls.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
    });
    const m85_core_mod = b.dependency("fw_core", .{
        .target = m85_target,
        .optimize = .ReleaseSmall,
    }).module("fw_core");
    const m85_abi_mod = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = m85_core_mod }},
        .root_source_file = b.path("src/root.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
    });
    m85_abi_mod.addOptions("build_config", m85_options);

    const m85_smoke_mod = b.createModule(.{
        .root_source_file = b.path("tests/freestanding_smoke.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
    });
    m85_smoke_mod.addImport("fw_tls", m85_tls_mod);
    const m85_smoke_obj = b.addObject(.{
        .name = "fw_tls_m85_smoke",
        .root_module = m85_smoke_mod,
    });
    freestanding_step.dependOn(&m85_smoke_obj.step);

    const m85_abi_obj = b.addObject(.{
        .name = "fw_tls_m85_abi",
        .root_module = m85_abi_mod,
    });
    freestanding_step.dependOn(&m85_abi_obj.step);
}
