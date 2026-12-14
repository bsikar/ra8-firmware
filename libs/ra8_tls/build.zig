//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the consolidated pure-Zig `ra8_tls` library:
//!   - Exposes Zig module `ra8_tls` (RFC 8446 TLS 1.3 stack, X.509 v3 verifier,
//!     RSIP/software crypto provider).
//!   - Installs static archive `ra8_tls` for C/CMake consumers (`inc/ra8_tls.h`).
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

    // Materialize PSA/MbedTLS/p256-m compatibility headers from `.h.in`
    // templates without adding tracked `.h` files to git.
    const tls_headers = b.addNamedWriteFiles("tls_headers");
    const hdr_copies = [_]struct { src: []const u8, dst: []const u8 }{
        .{ .src = "inc/psa_crypto.h.in", .dst = "psa/crypto.h" },
        .{ .src = "inc/mbedtls_aes.h.in", .dst = "mbedtls/aes.h" },
        .{ .src = "inc/mbedtls_platform_util.h.in", .dst = "mbedtls/platform_util.h" },
        .{ .src = "inc/mbedtls_memory_buffer_alloc.h.in", .dst = "mbedtls/memory_buffer_alloc.h" },
        .{ .src = "inc/mbedtls_platform.h.in", .dst = "mbedtls/platform.h" },
        .{ .src = "inc/mbedtls_ssl.h.in", .dst = "mbedtls/ssl.h" },
        .{ .src = "inc/mbedtls_x509_crt.h.in", .dst = "mbedtls/x509_crt.h" },
        .{ .src = "inc/mbedtls_error.h.in", .dst = "mbedtls/error.h" },
        .{ .src = "inc/mbedtls_net_sockets.h.in", .dst = "mbedtls/net_sockets.h" },
        .{ .src = "inc/mbedtls_build_info.h.in", .dst = "mbedtls/build_info.h" },
        .{ .src = "inc/mbedtls_private_ctr_drbg.h.in", .dst = "mbedtls/private/ctr_drbg.h" },
        .{ .src = "inc/mbedtls_private_entropy.h.in", .dst = "mbedtls/private/entropy.h" },
        .{ .src = "inc/mbedtls_private_sha256.h.in", .dst = "mbedtls/private/sha256.h" },
        .{ .src = "inc/mbedtls_config.h.in", .dst = "mbedtls_config.h" },
        .{ .src = "inc/tf_psa_crypto_config.h.in", .dst = "tf_psa_crypto_config.h" },
        .{ .src = "inc/tf_psa_crypto_config_drivers.h.in", .dst = "tf_psa_crypto_config_drivers.h" },
        .{ .src = "inc/tf_psa_crypto_config_mechanisms.h.in", .dst = "tf_psa_crypto_config_mechanisms.h" },
        .{ .src = "inc/tf_psa_crypto_config_platform.h.in", .dst = "tf_psa_crypto_config_platform.h" },
        .{ .src = "inc/p256_m.h.in", .dst = "p256-m.h" },
    };
    for (hdr_copies) |hc| {
        _ = tls_headers.addCopyFile(b.path(hc.src), hc.dst);
    }
    const core_mod = b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).module("ra8_core");

    const off_target = b.option(
        bool,
        "off-target",
        "Use the loopback transport stand-in instead of the pure-Zig TLS 1.3 backend",
    ) orelse (target.result.os.tag != .freestanding);

    const build_options = b.addOptions();
    build_options.addOption(bool, "off_target", off_target);

    const tls_module = b.addModule("ra8_tls", .{
        .root_source_file = b.path("src/tls.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const library_module = b.createModule(.{
        .imports = &.{.{ .name = "ra8_core", .module = core_mod }},
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    library_module.addOptions("build_config", build_options);

    const library = b.addLibrary(.{
        .name = "ra8_tls",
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
    crypto_compat_mod.addImport("ra8_tls", tls_module);
    const compat_lib = b.addLibrary(.{
        .name = "ra8_tls_compat",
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
    tls_compat_mod.addImport("ra8_tls", tls_module);
    const mbedtls_lib = b.addLibrary(.{
        .name = "ra8_tls_mbedtls",
        .linkage = .static,
        .root_module = tls_compat_mod,
    });
    mbedtls_lib.bundle_compiler_rt = !is_freestanding;
    mbedtls_lib.link_function_sections = true;
    mbedtls_lib.link_data_sections = true;
    b.installArtifact(mbedtls_lib);

    const test_step = b.step("test", "Run consolidated Zig ra8_tls unit, vector, and handshake tests");
    const root_tests = b.addTest(.{ .root_module = tls_module });
    test_step.dependOn(&b.addRunArtifact(root_tests).step);

    // One unit module per internal facade slice so no internal file is pulled
    // into two modules of the same binary.
    const internal_suites = [_]struct {
        name: []const u8,
        source: []const u8,
        root: []const u8,
        needs_config: bool = false,
        run_self_tests: bool = false,
    }{
        .{ .name = "mss", .source = "src/internal/mss.zig", .root = "tests/mss_test.zig" },
        .{ .name = "cstr", .source = "src/internal/cstr.zig", .root = "tests/cstr_test.zig" },
        .{ .name = "pool", .source = "src/internal/pool.zig", .root = "tests/pool_test.zig" },
        .{
            .name = "backend_fake",
            .source = "src/internal/backend_fake.zig",
            .root = "tests/backend_fake_test.zig",
        },
        .{
            .name = "backend_tls13",
            .source = "src/internal/backend_tls13.zig",
            .root = "tests/backend_tls13_test.zig",
            .run_self_tests = true,
        },
        .{
            .name = "facade",
            .source = "src/internal/facade.zig",
            .root = "tests/facade_test.zig",
            .needs_config = true,
        },
    };
    for (internal_suites) |suite| {
        const under_test = b.createModule(.{
            .root_source_file = b.path(suite.source),
            .target = target,
            .optimize = optimize,
        });
        under_test.addImport("ra8_core", core_mod);
        if (suite.needs_config) under_test.addOptions("build_config", build_options);
        if (suite.run_self_tests) {
            const self_tests = b.addTest(.{ .root_module = under_test });
            test_step.dependOn(&b.addRunArtifact(self_tests).step);
        }
        const test_module = b.createModule(.{
            .root_source_file = b.path(suite.root),
            .target = target,
            .optimize = optimize,
        });
        test_module.addImport(suite.name, under_test);
        const tests = b.addTest(.{ .root_module = test_module });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }

    const core_test_suites = [_][]const u8{
        "tests/crypto_test.zig",
        "tests/x509_test.zig",
        "tests/tls_vectors_test.zig",
        "tests/handshake_test.zig",
    };
    for (core_test_suites) |suite_path| {
        const mod = b.createModule(.{
            .root_source_file = b.path(suite_path),
            .target = target,
            .optimize = optimize,
        });
        mod.addImport("ra8_tls", tls_module);
        const t = b.addTest(.{ .root_module = mod });
        test_step.dependOn(&b.addRunArtifact(t).step);
    }

    // Freestanding Cortex-M85 compile gate (forces full codegen with zero heap/OS).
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
    const m85_options = b.addOptions();
    m85_options.addOption(bool, "off_target", false);

    const m85_tls_mod = b.createModule(.{
        .root_source_file = b.path("src/tls.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
    });
    const m85_core_mod = b.dependency("ra8_core", .{
        .target = m85_target,
        .optimize = .ReleaseSmall,
    }).module("ra8_core");
    const m85_abi_mod = b.createModule(.{
        .imports = &.{.{ .name = "ra8_core", .module = m85_core_mod }},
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
    m85_smoke_mod.addImport("ra8_tls", m85_tls_mod);
    const m85_smoke_obj = b.addObject(.{
        .name = "ra8_tls_m85_smoke",
        .root_module = m85_smoke_mod,
    });
    freestanding_step.dependOn(&m85_smoke_obj.step);

    const m85_abi_obj = b.addObject(.{
        .name = "ra8_tls_m85_abi",
        .root_module = m85_abi_mod,
    });
    freestanding_step.dependOn(&m85_abi_obj.step);
}
