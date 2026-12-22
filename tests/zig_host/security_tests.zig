// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig security test suites ported from `tests/security/src/*.c`.
//!
//! Each suite runs as a `b.addTest(...)` artifact linked against `CoreHalBundle`
//! (`ra8_fake_mmap.o`, `libra8_core_hal.a`, and all migrated Zig archives) with
//! pure-Zig C-ABI bindings from `security_api.zig`.

const std = @import("std");
const repo = @import("repo.zig");
const workspace = @import("../zig_build_graph/workspace/all.zig");
const special_tests = @import("special_tests.zig");

const SecurityTestSpec = struct {
    name: []const u8,
    root_source: []const u8,
};

const standard_specs = [_]SecurityTestSpec{
    .{ .name = "test_ra8_secure_cov", .root_source = "security/tests/ra8_secure_cov_test.zig" },
    .{ .name = "test_ra8_pin_validator", .root_source = "security/tests/ra8_pin_validator_test.zig" },
    .{ .name = "test_ra8_dlm", .root_source = "security/tests/ra8_dlm_test.zig" },
    .{ .name = "test_tz_ipc_attr", .root_source = "security/tests/tz_ipc_attr_test.zig" },
    .{ .name = "test_tz_secure_boot", .root_source = "security/tests/tz_secure_boot_test.zig" },
    .{ .name = "test_stub_crypto_gate", .root_source = "security/tests/stub_crypto_gate_test.zig" },
    .{ .name = "test_ra8_keycache", .root_source = "security/tests/ra8_keycache_test.zig" },
    .{ .name = "test_ra8_key_vault", .root_source = "security/tests/ra8_key_vault_test.zig" },
    .{ .name = "test_secure_app_ota_commit", .root_source = "security/tests/secure_app_ota_commit_test.zig" },
    .{ .name = "test_secure_app_secure_trng", .root_source = "security/tests/secure_app_secure_trng_test.zig" },
    .{ .name = "test_secure_app_key_import", .root_source = "security/tests/secure_app_key_import_test.zig" },
    .{ .name = "test_secure_app_sec_cmac", .root_source = "security/tests/secure_app_sec_cmac_test.zig" },
    .{ .name = "test_ra8_keyboard", .root_source = "security/tests/ra8_keyboard_test.zig" },
    .{ .name = "test_ra8_psa_sha256_kat", .root_source = "security/tests/ra8_psa_sha256_kat_test.zig" },
    .{ .name = "test_ra8_psa_crypto_api", .root_source = "security/tests/ra8_psa_crypto_api_test.zig" },
    .{ .name = "test_ra8_psa_crypto_guards", .root_source = "security/tests/ra8_psa_crypto_guards_test.zig" },
    .{ .name = "test_ra8_psa_crypto_aead_mcdc", .root_source = "security/tests/ra8_psa_crypto_aead_mcdc_test.zig" },
    .{ .name = "test_ra8_root_of_trust", .root_source = "security/tests/ra8_root_of_trust_test.zig" },
    .{ .name = "test_ra8_dfu_enc_key", .root_source = "security/tests/ra8_dfu_enc_key_test.zig" },
    .{ .name = "test_ra8_dfu_decrypt", .root_source = "security/tests/ra8_dfu_decrypt_test.zig" },
    .{ .name = "test_ra8_rsip_sha256_mcdc", .root_source = "security/tests/ra8_rsip_sha256_mcdc_test.zig" },
    .{ .name = "test_ra8_rsip_key_injection", .root_source = "security/tests/ra8_rsip_key_injection_test.zig" },
    .{ .name = "test_ra8_rsip_hmac_kat", .root_source = "security/tests/ra8_rsip_hmac_kat_test.zig" },
    .{ .name = "test_ra8_rsip_eddsa", .root_source = "security/tests/ra8_rsip_eddsa_test.zig" },
    .{ .name = "test_ra8_rsip_devsec", .root_source = "security/tests/ra8_rsip_devsec_test.zig" },
    .{ .name = "test_ra8_rsip_protected", .root_source = "security/tests/ra8_rsip_protected_test.zig" },
    .{ .name = "test_ra8_rsip_sym", .root_source = "security/tests/ra8_rsip_sym_test.zig" },
    .{ .name = "test_ra8_rsip_core", .root_source = "security/tests/ra8_rsip_core_test.zig" },
    .{ .name = "test_ra8_rsip_edge_cases", .root_source = "security/tests/ra8_rsip_edge_cases_test.zig" },
};

fn createCompatModule(b: *std.Build, ctx: special_tests.SpecialContext) *std.Build.Module {
    const ra8_regs_mod = workspace.dependency(b, "ra8_hal", .{}).module("ra8_regs");
    const host_common_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/host_common_api.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    host_common_mod.addImport("fw_core", ctx.bundle.zig_archives.fw_core_mod);
    host_common_mod.addImport("ra8_regs", ra8_regs_mod);

    const compat_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/security_api.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = true,
    });
    compat_mod.addImport("host_common_api", host_common_mod);
    compat_mod.addImport("ra8_regs", ra8_regs_mod);
    return compat_mod;
}

pub fn wireSecuritySuites(b: *std.Build, ctx: special_tests.SpecialContext) usize {
    if (ctx.collect_names != null) {
        for (standard_specs) |spec| {
            _ = special_tests.matchesAnySuite(ctx, spec.name, &.{"security"});
        }
        return 0;
    }

    var wanted_any = false;
    for (standard_specs) |spec| {
        if (special_tests.matchesAnySuite(ctx, spec.name, &.{"security"})) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const compat_mod = createCompatModule(b, ctx);
    const hal_ext_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/ra8_hal_ext.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    var count: usize = 0;

    for (standard_specs) |spec| {
        if (!special_tests.matchesAnySuite(ctx, spec.name, &.{"security"})) {
            continue;
        }
        const test_mod = b.createModule(.{
            .root_source_file = repo.path(b, spec.root_source),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        test_mod.addImport("security_api", compat_mod);
        test_mod.addImport("ra8_hal_ext", hal_ext_mod);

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
