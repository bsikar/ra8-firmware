// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig security test suites ported from `tests/security/src/*.c`.
//!
//! Each suite runs as a `b.addTest(...)` artifact linked against `CoreHalBundle`
//! (`ra8_fake_mmap.o`, `libra8_core_hal.a`, and all migrated Zig archives) with
//! C headers imported via `translate-c`, except `test_mbedtls_psa_rng` which
//! compiles the production RNG adapter without `RA8_OFF_TARGET`.

const std = @import("std");
const Translator = @import("translate_c").Translator;
const paths = @import("paths.zig");
const special_tests = @import("special_tests.zig");

const SecurityTestSpec = struct {
    name: []const u8,
    root_source: []const u8,
    headers: []const u8,
    header_group: []const u8,
    extra_defines: []const []const u8 = &.{},
};

const standard_specs = [_]SecurityTestSpec{
    .{
        .name = "test_ra8_secure_cov",
        .root_source = "security/tests/ra8_secure_cov_test.zig",
        .header_group = "secure_cov",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_secure.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_pin_validator",
        .root_source = "security/tests/ra8_pin_validator_test.zig",
        .header_group = "pin_validator",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_dlm",
        .root_source = "security/tests/ra8_dlm_test.zig",
        .header_group = "dlm",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_dlm.h"
        \\#include "ra8_dlm_regs.h"
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "test_tz_ipc_attr",
        .root_source = "security/tests/tz_ipc_attr_test.zig",
        .header_group = "tz_ipc_attr",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_tz_ipc_attr.h"
        \\#include "ra8_tz_secure_boot.h"
        \\
        ,
    },
    .{
        .name = "test_tz_secure_boot",
        .root_source = "security/tests/tz_secure_boot_test.zig",
        .header_group = "tz_secure_boot",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_board_memmap.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_sau.h"
        \\#include "ra8_sau_regs.h"
        \\#include "ra8_target_model.h"
        \\#include "ra8_tz_secure_boot.h"
        \\
        ,
    },
    .{
        .name = "test_stub_crypto_gate",
        .root_source = "security/tests/stub_crypto_gate_test.zig",
        .header_group = "stub_crypto_gate",
        .extra_defines = &.{"RA8_INSECURE_STUB_CRYPTO"},
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "key_vault.h"
        \\#include "ra8_err.h"
        \\#include "ra8_rsip_key_injection.h"
        \\#include "secure_trng_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_keycache",
        .root_source = "security/tests/ra8_keycache_test.zig",
        .header_group = "keycache",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_keycache.h"
        \\#include "ra8_log.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_key_vault",
        .root_source = "security/tests/ra8_key_vault_test.zig",
        .header_group = "key_vault",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "key_vault.h"
        \\#include "ra8_err.h"
        \\#include "ra8_nsc.h"
        \\
        ,
    },
    .{
        .name = "test_secure_app_ota_commit",
        .root_source = "security/tests/secure_app_ota_commit_test.zig",
        .header_group = "secure_app_ota_commit",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ota_commit.h"
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "test_secure_app_secure_trng",
        .root_source = "security/tests/secure_app_secure_trng_test.zig",
        .header_group = "secure_app_secure_trng",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "secure_trng_internal.h"
        \\
        ,
    },
    .{
        .name = "test_secure_app_key_import",
        .root_source = "security/tests/secure_app_key_import_test.zig",
        .header_group = "secure_app_key_import",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "key_import_internal.h"
        \\#include "key_vault.h"
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "test_secure_app_sec_cmac",
        .root_source = "security/tests/secure_app_sec_cmac_test.zig",
        .header_group = "secure_app_sec_cmac",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "sec_cmac_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_keyboard",
        .root_source = "security/tests/ra8_keyboard_test.zig",
        .header_group = "keyboard",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_keyboard.h"
        \\#include "ra8_keyboard_test_contracts.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_psa_sha256_kat",
        .root_source = "security/tests/ra8_psa_sha256_kat_test.zig",
        .header_group = "psa_sha256_kat",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_psa_crypto.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_psa_crypto_api",
        .root_source = "security/tests/ra8_psa_crypto_api_test.zig",
        .header_group = "psa_crypto_api",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_psa_crypto.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_psa_crypto_guards",
        .root_source = "security/tests/ra8_psa_crypto_guards_test.zig",
        .header_group = "psa_crypto_guards",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_psa_crypto.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_psa_crypto_aead_mcdc",
        .root_source = "security/tests/ra8_psa_crypto_aead_mcdc_test.zig",
        .header_group = "psa_crypto_aead_mcdc",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_psa_crypto.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_root_of_trust",
        .root_source = "security/tests/ra8_root_of_trust_test.zig",
        .header_group = "root_of_trust",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_psa_crypto.h"
        \\#include "ra8_rot.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_dfu_enc_key",
        .root_source = "security/tests/ra8_dfu_enc_key_test.zig",
        .header_group = "dfu_enc_key",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_dfu_enc_key.h"
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_dfu_decrypt",
        .root_source = "security/tests/ra8_dfu_decrypt_test.zig",
        .header_group = "dfu_decrypt",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_dfu_decrypt.h"
        \\#include "ra8_dfu_enc_key.h"
        \\#include "ra8_err.h"
        \\#include "ra8_psa_crypto.h"
        \\#include "ra8_rot.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_rsip_sha256_mcdc",
        .root_source = "security/tests/ra8_rsip_sha256_mcdc_test.zig",
        .header_group = "rsip_sha256_mcdc",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_rsip.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_rsip_key_injection",
        .root_source = "security/tests/ra8_rsip_key_injection_test.zig",
        .header_group = "rsip_key_injection",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_rsip.h"
        \\#include "ra8_rsip_key_injection.h"
        \\#include "ra8_rsip_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_rsip_hmac_kat",
        .root_source = "security/tests/ra8_rsip_hmac_kat_test.zig",
        .header_group = "rsip_hmac_kat",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_rsip.h"
        \\#include "ra8_rsip_core.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_rsip_eddsa",
        .root_source = "security/tests/ra8_rsip_eddsa_test.zig",
        .header_group = "rsip_eddsa",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_rsip.h"
        \\#include "ra8_rsip_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_rsip_devsec",
        .root_source = "security/tests/ra8_rsip_devsec_test.zig",
        .header_group = "rsip_devsec",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_rsip.h"
        \\#include "ra8_rsip_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_rsip_protected",
        .root_source = "security/tests/ra8_rsip_protected_test.zig",
        .header_group = "rsip_protected",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_rsip.h"
        \\#include "ra8_rsip_key_injection.h"
        \\#include "ra8_rsip_protected.h"
        \\#include "ra8_rsip_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_rsip_sym",
        .root_source = "security/tests/ra8_rsip_sym_test.zig",
        .header_group = "rsip_sym",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_rsip.h"
        \\#include "ra8_rsip_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_rsip_core",
        .root_source = "security/tests/ra8_rsip_core_test.zig",
        .header_group = "rsip_core",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_rsip.h"
        \\#include "ra8_rsip_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_rsip_edge_cases",
        .root_source = "security/tests/ra8_rsip_edge_cases_test.zig",
        .header_group = "rsip_edge_cases",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_rsip.h"
        \\#include "ra8_rsip_regs.h"
        \\
        ,
    },
};

fn translateHeaders(
    b: *std.Build,
    ctx: special_tests.SpecialContext,
    translate_c_dep: *std.Build.Dependency,
    name: []const u8,
    header_source: []const u8,
    extra_defines: []const []const u8,
) *std.Build.Module {
    const wf = b.addWriteFiles();
    const hdr_file = wf.add(b.fmt("sec_{s}_c_api.h", .{name}), header_source);
    const translator: Translator = .init(translate_c_dep, .{
        .c_source_file = hdr_file,
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = false,
        .default_init = true,
    });
    translator.defineCMacro("RA8_OFF_TARGET", "1");
    translator.defineCMacro("UNIT_TEST", "1");
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignas", "_Alignas");
    translator.defineCMacro("alignof", "_Alignof");
    translator.defineCMacro("nullptr", "((void*)0)");
    for (extra_defines) |def| {
        translator.defineCMacro(def, "1");
    }
    for (paths.test_shared_include_dirs) |dir| {
        translator.addIncludePath(b.path(dir));
    }
    for (paths.common_include_dirs) |dir| {
        translator.addIncludePath(b.path(dir));
    }
    return translator.mod;
}

fn wireMbedtlsPsaRng(
    b: *std.Build,
    ctx: special_tests.SpecialContext,
    translate_c_dep: *std.Build.Dependency,
) usize {
    if (!special_tests.matchesAnySuite(
        ctx,
        "test_mbedtls_psa_rng",
        &.{ "security", "crypto" },
    )) {
        return 0;
    }
    const tfpsa = b.lazyDependency("tf_psa_crypto", .{}) orelse return 0;

    const wf = b.addWriteFiles();
    const hdr_file = wf.add("sec_mbedtls_psa_rng_c_api.h",
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "psa/crypto.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_rsip.h"
        \\
    );
    const translator: Translator = .init(translate_c_dep, .{
        .c_source_file = hdr_file,
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = false,
        .default_init = true,
    });
    translator.defineCMacro("UNIT_TEST", "1");
    translator.defineCMacro("MBEDTLS_PSA_CRYPTO_EXTERNAL_RNG", "1");
    translator.defineCMacro("RA8_LOG_LEVEL", "0");
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignas", "_Alignas");
    translator.addIncludePath(b.path("support/inc"));
    translator.addIncludePath(b.path("../libs/ra8_core/inc"));
    translator.addIncludePath(b.path("../soc/ra8/inc"));
    translator.addIncludePath(b.path("../libs/ra8_hal/inc"));
    translator.addSystemIncludePath(tfpsa.path("drivers/builtin/include"));
    translator.addSystemIncludePath(tfpsa.path("include"));

    const test_mod = b.createModule(.{
        .root_source_file = b.path("security/tests/mbedtls_psa_rng_test.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    test_mod.addImport("c", translator.mod);
    test_mod.addIncludePath(b.path("support/inc"));
    test_mod.addIncludePath(b.path("../libs/ra8_core/inc"));
    test_mod.addIncludePath(b.path("../soc/ra8/inc"));
    test_mod.addIncludePath(b.path("../libs/ra8_hal/inc"));
    test_mod.addSystemIncludePath(tfpsa.path("drivers/builtin/include"));
    test_mod.addSystemIncludePath(tfpsa.path("include"));
    test_mod.addCSourceFile(.{
        .file = b.path("../examples/_unsupported/threadx_https_client/src/mbedtls_psa_rng.c"),
        .flags = &.{
            "-std=gnu23",
            "-DUNIT_TEST",
            "-DMBEDTLS_PSA_CRYPTO_EXTERNAL_RNG=1",
            "-DRA8_LOG_LEVEL=0",
            "-Wall",
            "-Wextra",
            "-Werror",
        },
    });

    const exe = b.addTest(.{
        .name = "test_mbedtls_psa_rng",
        .root_module = test_mod,
    });
    ctx.build_step.dependOn(&exe.step);
    ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
    special_tests.recordTest(b, ctx.manifest, "security", "test_mbedtls_psa_rng");
    return 1;
}

pub fn wireSecuritySuites(b: *std.Build, ctx: special_tests.SpecialContext) usize {
    if (ctx.collect_names != null) {
        _ = special_tests.matchesAnySuite(ctx, "test_mbedtls_psa_rng", &.{ "security", "crypto" });
        for (standard_specs) |spec| {
            _ = special_tests.matchesAnySuite(ctx, spec.name, &.{"security"});
        }
        return 0;
    }

    var wanted_any = special_tests.matchesAnySuite(
        ctx,
        "test_mbedtls_psa_rng",
        &.{ "security", "crypto" },
    );
    if (!wanted_any) {
        for (standard_specs) |spec| {
            if (special_tests.matchesAnySuite(ctx, spec.name, &.{"security"})) {
                wanted_any = true;
                break;
            }
        }
    }
    if (!wanted_any) return 0;

    const translate_c_dep = b.dependency("translate_c", .{});
    var count: usize = wireMbedtlsPsaRng(b, ctx, translate_c_dep);

    for (standard_specs) |spec| {
        if (!special_tests.matchesAnySuite(ctx, spec.name, &.{"security"})) {
            continue;
        }
        const c_mod = translateHeaders(
            b,
            ctx,
            translate_c_dep,
            spec.header_group,
            spec.headers,
            spec.extra_defines,
        );
        const test_mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        test_mod.addImport("c", c_mod);

        const exe = b.addTest(.{
            .name = spec.name,
            .root_module = test_mod,
            .use_llvm = true,
            .use_lld = true,
        });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special_tests.recordTest(b, ctx.manifest, "security", spec.name);
        count += 1;
    }
    return count;
}
