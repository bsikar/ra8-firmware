//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 package providing:
//!   - Unified crypto provider trait (`std.crypto` + `ra8_hal` RSIP/TRNG hooks)
//!   - Strict zero-allocation ASN.1 DER + X.509 v3 certificate chain verifier
//!   - Bounded-buffer RFC 8446 TLS 1.3 client & test server state machines
//!   - C-ABI compatibility libraries (`ra8_zig_tls_compat`, `ra8_zig_tls_mbedtls`)
//!     and generated headers (`tls_headers`) for PSA Crypto & Mbed TLS callers

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");

    const root_mod = b.addModule("ra8_zig_tls", .{
        .imports = &.{.{ .name = "ra8_hal", .module = hal_mod }},
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const lib = b.addLibrary(.{
        .name = "ra8_zig_tls",
        .linkage = .static,
        .root_module = root_mod,
    });
    lib.bundle_compiler_rt = !is_freestanding;
    b.installArtifact(lib);

    // Materialize PSA/MbedTLS/p256-m compatibility headers from `.h.in`
    // templates without adding tracked `.h` files to git.
    const tls_headers = b.addNamedWriteFiles("tls_headers");
    _ = tls_headers.addCopyFile(b.path("inc/psa_crypto.h.in"), "psa/crypto.h");
    _ = tls_headers.addCopyFile(b.path("inc/mbedtls_aes.h.in"), "mbedtls/aes.h");
    _ = tls_headers.addCopyFile(b.path("inc/mbedtls_platform_util.h.in"), "mbedtls/platform_util.h");
    _ = tls_headers.addCopyFile(b.path("inc/mbedtls_memory_buffer_alloc.h.in"), "mbedtls/memory_buffer_alloc.h");
    _ = tls_headers.addCopyFile(b.path("inc/mbedtls_platform.h.in"), "mbedtls/platform.h");
    _ = tls_headers.addCopyFile(b.path("inc/mbedtls_ssl.h.in"), "mbedtls/ssl.h");
    _ = tls_headers.addCopyFile(b.path("inc/mbedtls_x509_crt.h.in"), "mbedtls/x509_crt.h");
    _ = tls_headers.addCopyFile(b.path("inc/mbedtls_error.h.in"), "mbedtls/error.h");
    _ = tls_headers.addCopyFile(b.path("inc/mbedtls_net_sockets.h.in"), "mbedtls/net_sockets.h");
    _ = tls_headers.addCopyFile(b.path("inc/mbedtls_build_info.h.in"), "mbedtls/build_info.h");
    _ = tls_headers.addCopyFile(b.path("inc/mbedtls_private_ctr_drbg.h.in"), "mbedtls/private/ctr_drbg.h");
    _ = tls_headers.addCopyFile(b.path("inc/mbedtls_private_entropy.h.in"), "mbedtls/private/entropy.h");
    _ = tls_headers.addCopyFile(b.path("inc/mbedtls_private_sha256.h.in"), "mbedtls/private/sha256.h");
    _ = tls_headers.addCopyFile(b.path("inc/mbedtls_config.h.in"), "mbedtls_config.h");
    _ = tls_headers.addCopyFile(b.path("inc/tf_psa_crypto_config.h.in"), "tf_psa_crypto_config.h");
    _ = tls_headers.addCopyFile(b.path("inc/tf_psa_crypto_config_drivers.h.in"), "tf_psa_crypto_config_drivers.h");
    _ = tls_headers.addCopyFile(b.path("inc/tf_psa_crypto_config_mechanisms.h.in"), "tf_psa_crypto_config_mechanisms.h");
    _ = tls_headers.addCopyFile(b.path("inc/tf_psa_crypto_config_platform.h.in"), "tf_psa_crypto_config_platform.h");
    _ = tls_headers.addCopyFile(b.path("inc/p256_m.h.in"), "p256-m.h");

    const crypto_compat_mod = b.createModule(.{
        .root_source_file = b.path("src/crypto_compat.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    crypto_compat_mod.addImport("ra8_zig_tls", root_mod);
    const compat_lib = b.addLibrary(.{
        .name = "ra8_zig_tls_compat",
        .linkage = .static,
        .root_module = crypto_compat_mod,
    });
    compat_lib.bundle_compiler_rt = !is_freestanding;
    compat_lib.link_function_sections = true;
    compat_lib.link_data_sections = true;
    b.installArtifact(compat_lib);

    const tls_compat_mod = b.createModule(.{
        .root_source_file = b.path("src/tls_compat.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    tls_compat_mod.addImport("ra8_zig_tls", root_mod);
    const mbedtls_lib = b.addLibrary(.{
        .name = "ra8_zig_tls_mbedtls",
        .linkage = .static,
        .root_module = tls_compat_mod,
    });
    mbedtls_lib.bundle_compiler_rt = !is_freestanding;
    mbedtls_lib.link_function_sections = true;
    mbedtls_lib.link_data_sections = true;
    b.installArtifact(mbedtls_lib);

    const test_step = b.step("test", "Run ra8_zig_tls unit, vector, and handshake tests");
    const root_tests = b.addTest(.{ .root_module = root_mod });
    test_step.dependOn(&b.addRunArtifact(root_tests).step);

    const test_suites = [_][]const u8{
        "tests/crypto_test.zig",
        "tests/x509_test.zig",
        "tests/tls_vectors_test.zig",
        "tests/handshake_test.zig",
    };

    for (test_suites) |suite_path| {
        const mod = b.createModule(.{
            .root_source_file = b.path(suite_path),
            .target = target,
            .optimize = optimize,
        });
        mod.addImport("ra8_zig_tls", root_mod);
        const t = b.addTest(.{ .root_module = mod });
        test_step.dependOn(&b.addRunArtifact(t).step);
    }

    const compat_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/compat_c_test.zig"),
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
    const m85_hal_mod = b.dependency("ra8_hal", .{ .target = m85_target, .optimize = .ReleaseSmall }).module("ra8_hal");
    const m85_root_mod = b.createModule(.{
        .imports = &.{.{ .name = "ra8_hal", .module = m85_hal_mod }},
        .root_source_file = b.path("src/root.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
    });
    const m85_smoke_mod = b.createModule(.{
        .root_source_file = b.path("tests/freestanding_smoke.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
    });
    m85_smoke_mod.addImport("ra8_zig_tls", m85_root_mod);
    const m85_obj = b.addObject(.{
        .name = "ra8_zig_tls_m85_smoke",
        .root_module = m85_smoke_mod,
    });
    freestanding_step.dependOn(&m85_obj.step);
}
