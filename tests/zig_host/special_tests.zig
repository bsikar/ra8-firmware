// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Special host C unit-test targets outside the standard auto-glob:
//! - freestanding runtime primitives (`test_ra8_freestanding`, `test_ra8_rand_stub`)
//! - standalone exFAT fixture test (`test_ra8_fs_exfat`)
//! - real TF-PSA-Crypto backend suites (`test_mbedtls_psa_rng`, `test_psa_real_kat`)
//! - RA8P1-gated NPU C suites (`test_ra8_npu`, `test_ra8_npu_loader`)
//! - LevelX / VFS storage suites (`test_ra8_cache_store`, `test_lx_fs_backend`,
//!   `test_lx_fs_vfs_e2e`, `test_vfs_port_demo_consumer`, `test_cache_store_demo`)
//! - hosted Alphabet Soup unit suite (`test_alphabet_soup`)

const std = @import("std");
const core_hal = @import("core_hal.zig");
const fs_glob = @import("fs_glob.zig");
const paths = @import("paths.zig");

pub const SpecialContext = struct {
    bundle: core_hal.CoreHalBundle,
    target: std.Build.ResolvedTarget,
    c_optimize: std.lang.Optimize,
    suite: []const u8,
    filter: ?[]const u8,
    build_step: *std.Build.Step,
    run_step: *std.Build.Step,
    manifest: *std.ArrayList(u8),
};

pub fn matchesAnySuite(
    suite_opt: []const u8,
    filter_opt: ?[]const u8,
    name: []const u8,
    suites: []const []const u8,
) bool {
    if (filter_opt) |needle| {
        if (needle.len > 0 and std.mem.indexOf(u8, name, needle) == null) return false;
    }
    if (std.mem.eql(u8, suite_opt, "all") or std.mem.eql(u8, suite_opt, "special")) return true;
    for (suites) |s| {
        if (std.mem.eql(u8, suite_opt, s)) return true;
    }
    return false;
}

pub fn recordTest(b: *std.Build, manifest: *std.ArrayList(u8), suite_name: []const u8, name: []const u8) void {
    manifest.print(b.allocator, "{s}\tstandalone\t{s}\n", .{ suite_name, name }) catch @panic("OOM");
}

pub fn wireCoreCryptoNpuStorage(b: *std.Build, ctx: SpecialContext) usize {
    var count: usize = 0;

    // 1. Freestanding core primitives (prefixed ra8_core archive)
    const freestanding_suites = [_]struct { name: []const u8, src: []const u8 }{
        .{ .name = "test_ra8_freestanding", .src = "core/src/test_ra8_freestanding.c" },
        .{ .name = "test_ra8_rand_stub", .src = "core/src/test_ra8_rand_stub.c" },
    };
    for (freestanding_suites) |item| {
        if (!matchesAnySuite(ctx.suite, ctx.filter, item.name, &.{"core"})) continue;
        const mod = b.createModule(.{
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        for (paths.test_shared_include_dirs) |dir| mod.addIncludePath(b.path(dir));
        mod.addIncludePath(b.path("../libs/ra8_core/inc"));
        mod.addCSourceFile(.{
            .file = b.path(item.src),
            .flags = &.{
                "-std=gnu23",
                "-DRA8_OFF_TARGET",
                "-DUNIT_TEST",
                "-DRA8_TEST_FREESTANDING",
                "-Wall",
                "-Wextra",
                "-Werror",
                "-fno-builtin",
            },
        });
        const exe = b.addExecutable(.{ .name = item.name, .root_module = mod });
        exe.root_module.linkLibrary(ctx.bundle.zig_archives.core_freestanding_prefixed);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "core", item.name);
        count += 1;
    }

    // 2. Standalone exFAT fixture suite
    if (matchesAnySuite(ctx.suite, ctx.filter, "test_ra8_fs_exfat", &.{ "host", "storage", "storage_special" })) {
        const gunzip = b.addSystemCommand(&.{ "sh", "-c", "gzip -dc \"$1\" > \"$2\"", "--" });
        gunzip.addFileArg(b.path("fixtures/ra8_fs/exfat_small.img.gz"));
        const fixture_img = gunzip.addOutputFileArg("exfat_small.img");

        const mod = b.createModule(.{
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addIncludePath(b.path("support/inc"));
        mod.addIncludePath(b.path("../libs/ra8_fs/inc"));
        mod.addIncludePath(b.path("../libs/ra8_core/inc"));
        mod.addIncludePath(b.path("../soc/ra8/inc"));
        mod.addIncludePath(b.path("../libs/ra8_hal/inc"));
        mod.addCSourceFile(.{
            .file = b.path("host/src/exfat_fs_test.c"),
            .flags = &paths.special_test_c_flags,
        });
        const exe = b.addExecutable(.{ .name = "test_ra8_fs_exfat", .root_module = mod });
        exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_fs);
        ctx.build_step.dependOn(&exe.step);
        const run = b.addRunArtifact(exe);
        run.addFileArg(fixture_img);
        ctx.run_step.dependOn(&run.step);
        recordTest(b, ctx.manifest, "host", "test_ra8_fs_exfat");
        count += 1;
    }

    // 3. Real TF-PSA-Crypto suites
    const want_rng = matchesAnySuite(ctx.suite, ctx.filter, "test_mbedtls_psa_rng", &.{ "security", "crypto" });
    const want_kat = matchesAnySuite(ctx.suite, ctx.filter, "test_psa_real_kat", &.{ "misc", "security", "crypto" });
    if (want_rng or want_kat) {
        if (b.lazyDependency("tf_psa_crypto", .{})) |tfpsa| {
            if (want_rng) {
                const mod = b.createModule(.{
                    .target = ctx.target,
                    .optimize = ctx.c_optimize,
                    .link_libc = true,
                    .sanitize_c = .off,
                });
                mod.addIncludePath(b.path("support/inc"));
                mod.addIncludePath(b.path("../libs/ra8_core/inc"));
                mod.addIncludePath(b.path("../soc/ra8/inc"));
                mod.addIncludePath(b.path("../libs/ra8_hal/inc"));
                mod.addSystemIncludePath(tfpsa.path("drivers/builtin/include"));
                mod.addSystemIncludePath(tfpsa.path("include"));
                const flags = &[_][]const u8{
                    "-std=gnu23",
                    "-DUNIT_TEST",
                    "-DMBEDTLS_PSA_CRYPTO_EXTERNAL_RNG=1",
                    "-DRA8_LOG_LEVEL=0",
                    "-Wall",
                    "-Wextra",
                    "-Werror",
                };
                mod.addCSourceFile(.{ .file = b.path("security/src/test_mbedtls_psa_rng.c"), .flags = flags });
                mod.addCSourceFile(.{
                    .file = b.path("../examples/_unsupported/threadx_https_client/src/mbedtls_psa_rng.c"),
                    .flags = flags,
                });
                const exe = b.addExecutable(.{ .name = "test_mbedtls_psa_rng", .root_module = mod });
                ctx.build_step.dependOn(&exe.step);
                ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
                recordTest(b, ctx.manifest, "crypto", "test_mbedtls_psa_rng");
                count += 1;
            }
            if (want_kat) {
                const tfpsa_lib = buildTfPsaKatLib(b, ctx.target, ctx.c_optimize, tfpsa);
                const mod = b.createModule(.{
                    .target = ctx.target,
                    .optimize = ctx.c_optimize,
                    .link_libc = true,
                    .sanitize_c = .off,
                });
                addTfPsaIncludes(mod, tfpsa);
                for (paths.test_shared_include_dirs) |dir| mod.addIncludePath(b.path(dir));
                mod.addIncludePath(b.path("../libs/ra8_core/inc"));
                mod.addCSourceFile(.{
                    .file = b.path("misc/src/test_psa_real_kat.c"),
                    .flags = &.{ "-std=gnu23", "-DUNIT_TEST", "-Wall", "-Wextra", "-Werror" },
                });
                const exe = b.addExecutable(.{ .name = "test_psa_real_kat", .root_module = mod });
                exe.root_module.linkLibrary(tfpsa_lib);
                ctx.build_step.dependOn(&exe.step);
                ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
                recordTest(b, ctx.manifest, "crypto", "test_psa_real_kat");
                count += 1;
            }
        }
    }

    // 4. RA8P1-gated NPU C suites
    count += wireNpuCSuites(b, ctx);

    // 5. LevelX & VFS storage suites
    count += wireStorageSpecialSuites(b, ctx);

    // 6. Hosted Alphabet Soup unit suite
    if (matchesAnySuite(ctx.suite, ctx.filter, "test_alphabet_soup", &.{ "host", "apps", "host_alphabet_soup" })) {
        count += wireAlphabetSoup(b, ctx);
    }

    return count;
}

fn wireNpuCSuites(b: *std.Build, ctx: SpecialContext) usize {
    var count: usize = 0;
    const npu_flags = &[_][]const u8{
        "-std=gnu23",
        "-DRA8_OFF_TARGET",
        "-DUNIT_TEST",
        "-DRA8_DEVICE_RA8P1",
        "-Wall",
        "-Wextra",
        "-Werror",
    };

    const Translator = @import("translate_c").Translator;
    const translate_c_dep = b.dependency("translate_c", .{});
    const wf_npu = b.addWriteFiles();

    if (matchesAnySuite(ctx.suite, ctx.filter, "test_ra8_npu", &.{ "misc", "npu" })) {
        const hdr = wf_npu.add("npu_c.h",
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include "ra8_err.h"
            \\#include "ra8_fake_mmap.h"
            \\#include "ra8_fake_mmio.h"
            \\#include "ra8_mstp.h"
            \\#include "ra8_mstp_regs.h"
            \\#include "ra8_npu.h"
            \\#include "ra8_npu_fake_cmd.h"
            \\#include "ra8_npu_regs.h"
            \\
        );
        const t: Translator = .init(translate_c_dep, .{
            .c_source_file = hdr,
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .default_init = true,
        });
        t.defineCMacro("RA8_OFF_TARGET", "1");
        t.defineCMacro("UNIT_TEST", "1");
        t.defineCMacro("RA8_DEVICE_RA8P1", "1");
        t.defineCMacro("static_assert", "_Static_assert");
        t.defineCMacro("alignas", "_Alignas");
        t.defineCMacro("alignof", "_Alignof");
        t.defineCMacro("nullptr", "((void*)0)");
        for (paths.test_shared_include_dirs) |dir| t.addIncludePath(b.path(dir));
        t.addIncludePath(b.path("../libs/ra8_core/inc"));
        t.addIncludePath(b.path("../soc/ra8/inc"));
        t.addIncludePath(b.path("../libs/ra8_hal/inc"));

        const mod = b.createModule(.{
            .root_source_file = b.path("misc/tests/ra8_npu_test.zig"),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("c", t.mod);
        for (paths.test_shared_include_dirs) |dir| mod.addIncludePath(b.path(dir));
        mod.addIncludePath(b.path("../libs/ra8_core/inc"));
        mod.addIncludePath(b.path("../soc/ra8/inc"));
        mod.addIncludePath(b.path("../libs/ra8_hal/inc"));
        mod.addCSourceFile(.{ .file = b.path("../libs/ra8_hal/src/ra8_npu.c"), .flags = npu_flags });
        const exe = b.addTest(.{ .name = "test_ra8_npu", .root_module = mod, .use_llvm = true, .use_lld = true });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "npu", "test_ra8_npu");
        count += 1;
    }

    if (matchesAnySuite(ctx.suite, ctx.filter, "test_ra8_npu_loader", &.{ "misc", "npu" })) {
        const hdr = wf_npu.add("npu_loader_c.h",
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include "ra8_err.h"
            \\#include "ra8_fake_mmap.h"
            \\#include "ra8_npu.h"
            \\#include "ra8_npu_blob.h"
            \\#include "ra8_npu_fake_cmd.h"
            \\#include "ra8_npu_loader.h"
            \\#include "ra8_npu_model_addk_fake.h"
            \\#include "ra8_npu_regs.h"
            \\
        );
        const t: Translator = .init(translate_c_dep, .{
            .c_source_file = hdr,
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .default_init = true,
        });
        t.defineCMacro("RA8_OFF_TARGET", "1");
        t.defineCMacro("UNIT_TEST", "1");
        t.defineCMacro("RA8_DEVICE_RA8P1", "1");
        t.defineCMacro("static_assert", "_Static_assert");
        t.defineCMacro("alignas", "_Alignas");
        t.defineCMacro("alignof", "_Alignof");
        t.defineCMacro("nullptr", "((void*)0)");
        for (paths.test_shared_include_dirs) |dir| t.addIncludePath(b.path(dir));
        t.addIncludePath(b.path("../libs/ra8_core/inc"));
        t.addIncludePath(b.path("../soc/ra8/inc"));
        t.addIncludePath(b.path("../libs/ra8_hal/inc"));
        t.addIncludePath(b.path("../tools/vela/generated"));

        const mod = b.createModule(.{
            .root_source_file = b.path("misc/tests/ra8_npu_loader_test.zig"),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("c", t.mod);
        for (paths.test_shared_include_dirs) |dir| mod.addIncludePath(b.path(dir));
        mod.addIncludePath(b.path("../libs/ra8_core/inc"));
        mod.addIncludePath(b.path("../soc/ra8/inc"));
        mod.addIncludePath(b.path("../libs/ra8_hal/inc"));
        mod.addIncludePath(b.path("../tools/vela/generated"));
        mod.addCSourceFile(.{ .file = b.path("../libs/ra8_hal/src/ra8_npu.c"), .flags = npu_flags });
        mod.addCSourceFile(.{ .file = b.path("../libs/ra8_hal/src/ra8_npu_loader.c"), .flags = npu_flags });
        const exe = b.addTest(.{ .name = "test_ra8_npu_loader", .root_module = mod, .use_llvm = true, .use_lld = true });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "npu", "test_ra8_npu_loader");
        count += 1;
    }

    return count;
}

fn makeLxTranslator(
    b: *std.Build,
    ctx: SpecialContext,
    translate_c_dep: *std.Build.Dependency,
    wf: *std.Build.Step.WriteFile,
    name: []const u8,
    headers: []const u8,
    levelx: ?*std.Build.Dependency,
    extra_incs: []const []const u8,
) *std.Build.Module {
    const Translator = @import("translate_c").Translator;
    const hdr = wf.add(b.fmt("{s}_c.h", .{name}), headers);
    const t: Translator = .init(translate_c_dep, .{
        .c_source_file = hdr,
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = true,
        .default_init = true,
    });
    t.defineCMacro("RA8_OFF_TARGET", "1");
    t.defineCMacro("UNIT_TEST", "1");
    if (levelx != null) t.defineCMacro("LX_STANDALONE_ENABLE", "1");
    t.defineCMacro("static_assert", "_Static_assert");
    t.defineCMacro("alignas", "_Alignas");
    t.defineCMacro("alignof", "_Alignof");
    t.defineCMacro("nullptr", "((void*)0)");
    for (paths.test_shared_include_dirs) |dir| t.addIncludePath(b.path(dir));
    for (paths.common_include_dirs) |dir| t.addIncludePath(b.path(dir));
    for (paths.esp_hosted_include_subdirs) |sub| t.addIncludePath(ctx.bundle.esp_hosted.path(sub));
    if (levelx) |lx| {
        t.addIncludePath(b.path("../port/levelx/inc"));
        t.addIncludePath(lx.path("common/inc"));
    }
    for (extra_incs) |dir| t.addIncludePath(b.path(dir));
    return t.mod;
}

fn wireStorageSpecialSuites(b: *std.Build, ctx: SpecialContext) usize {
    var count: usize = 0;
    const want_vfs = matchesAnySuite(ctx.suite, ctx.filter, "test_vfs_port_demo_consumer", &.{ "storage", "storage_special", "misc" });
    const want_cs = matchesAnySuite(ctx.suite, ctx.filter, "test_ra8_cache_store", &.{ "storage", "storage_special", "misc" });
    const want_lx = matchesAnySuite(ctx.suite, ctx.filter, "test_lx_fs_backend", &.{ "storage", "storage_special", "misc" });
    const want_e2e = matchesAnySuite(ctx.suite, ctx.filter, "test_lx_fs_vfs_e2e", &.{ "storage", "storage_special", "misc" });
    const want_demo = matchesAnySuite(ctx.suite, ctx.filter, "test_cache_store_demo", &.{ "storage", "storage_special", "misc" });

    if (!(want_vfs or want_cs or want_lx or want_e2e or want_demo)) return 0;

    const translate_c_dep = b.dependency("translate_c", .{});
    const wf = b.addWriteFiles();

    if (want_vfs) {
        const c_mod = makeLxTranslator(b, ctx, translate_c_dep, wf, "vfs_port_demo",
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include "fw_if_fs.h"
            \\#include "fw_if_fs_ra8_vfs.h"
            \\#include "ra8_err.h"
            \\#include "ra8_fs.h"
            \\#include "ra8_io_blockdev.h"
            \\#include "ra8_io_blockdev_ram.h"
            \\#include "ra8_io_vfs.h"
            \\
        , null, &.{});
        const mod = b.createModule(.{
            .root_source_file = b.path("misc/tests/vfs_port_demo_consumer_test.zig"),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("c", c_mod);
        paths.addCommonIncludes(b, mod, ctx.bundle.esp_hosted);
        const exe = b.addTest(.{ .name = "test_vfs_port_demo_consumer", .root_module = mod, .use_llvm = true, .use_lld = true });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "storage_special", "test_vfs_port_demo_consumer");
        count += 1;
    }

    if (!(want_cs or want_lx or want_e2e or want_demo)) return count;
    const levelx = b.lazyDependency("levelx", .{}) orelse return count;
    const lx_lib = buildLevelxNorLib(b, ctx.target, ctx.c_optimize, levelx);

    const lx_test_flags = &[_][]const u8{
        "-std=gnu23",
        "-DRA8_OFF_TARGET",
        "-DUNIT_TEST",
        "-DLX_STANDALONE_ENABLE",
        "-Wall",
        "-Wextra",
    };

    if (want_cs) {
        const cs_incs = &[_][]const u8{ "../libs/ra8_cache_store/inc", "../libs/ra8_cache_store/src" };
        const c_mod = makeLxTranslator(b, ctx, translate_c_dep, wf, "ra8_cache_store",
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include <string.h>
            \\#include "lx_api.h"
            \\#include "lx_nor_fake_ram.h"
            \\#include "ra8_attributes.h"
            \\#include "ra8_cache_store.h"
            \\#include "ra8_cache_store_fixture.h"
            \\#include "ra8_cache_store_internal.h"
            \\#include "ra8_err.h"
            \\#include "ra8_log.h"
            \\#include "ra8_vsource.h"
            \\
        , levelx, cs_incs);
        const mod = b.createModule(.{
            .root_source_file = b.path("misc/tests/ra8_cache_store_test.zig"),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("c", c_mod);
        paths.addCommonIncludes(b, mod, ctx.bundle.esp_hosted);
        mod.addIncludePath(b.path("../libs/ra8_cache_store/inc"));
        mod.addIncludePath(b.path("../libs/ra8_cache_store/src"));
        mod.addIncludePath(levelx.path("common/inc"));
        mod.addCSourceFile(.{ .file = b.path("mocks/src/lx_nor_fake_ram.c"), .flags = lx_test_flags });
        const exe = b.addTest(.{ .name = "test_ra8_cache_store", .root_module = mod, .use_llvm = true, .use_lld = true });
        exe.root_module.linkLibrary(lx_lib);
        exe.root_module.linkLibrary(ctx.bundle.zig_archives.cache_store);
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "storage_special", "test_ra8_cache_store");
        count += 1;
    }

    if (want_lx) {
        const c_mod = makeLxTranslator(b, ctx, translate_c_dep, wf, "lx_fs_backend",
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include <string.h>
            \\#include "lx_api.h"
            \\#include "lx_fs_backend.h"
            \\#include "lx_nor_fake_ram.h"
            \\#include "ra8_err.h"
            \\#include "ra8_fs.h"
            \\
        , levelx, &.{});
        const mod = b.createModule(.{
            .root_source_file = b.path("misc/tests/lx_fs_backend_test.zig"),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("c", c_mod);
        paths.addCommonIncludes(b, mod, ctx.bundle.esp_hosted);
        mod.addIncludePath(b.path("../port/levelx/inc"));
        mod.addIncludePath(levelx.path("common/inc"));
        mod.addCSourceFile(.{ .file = b.path("../port/levelx/src/lx_fs_backend.c"), .flags = lx_test_flags });
        mod.addCSourceFile(.{ .file = b.path("mocks/src/lx_nor_fake_ram.c"), .flags = lx_test_flags });
        const exe = b.addTest(.{ .name = "test_lx_fs_backend", .root_module = mod, .use_llvm = true, .use_lld = true });
        exe.root_module.linkLibrary(lx_lib);
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "storage_special", "test_lx_fs_backend");
        count += 1;
    }

    if (want_e2e) {
        const c_mod = makeLxTranslator(b, ctx, translate_c_dep, wf, "lx_fs_vfs_e2e",
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include <string.h>
            \\#include "fw_if_fs.h"
            \\#include "fw_if_fs_ra8_vfs.h"
            \\#include "lx_api.h"
            \\#include "lx_fs_backend.h"
            \\#include "lx_nor_fake_ram.h"
            \\#include "ra8_err.h"
            \\#include "ra8_fs.h"
            \\#include "ra8_io_vfs.h"
            \\
        , levelx, &.{});
        const mod = b.createModule(.{
            .root_source_file = b.path("misc/tests/lx_fs_vfs_e2e_test.zig"),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("c", c_mod);
        paths.addCommonIncludes(b, mod, ctx.bundle.esp_hosted);
        mod.addIncludePath(b.path("../port/levelx/inc"));
        mod.addIncludePath(levelx.path("common/inc"));
        mod.addCSourceFile(.{ .file = b.path("../port/levelx/src/lx_fs_backend.c"), .flags = lx_test_flags });
        mod.addCSourceFile(.{ .file = b.path("mocks/src/lx_nor_fake_ram.c"), .flags = lx_test_flags });
        const exe = b.addTest(.{ .name = "test_lx_fs_vfs_e2e", .root_module = mod, .use_llvm = true, .use_lld = true });
        exe.root_module.linkLibrary(lx_lib);
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "storage_special", "test_lx_fs_vfs_e2e");
        count += 1;
    }

    if (want_demo) {
        const demo_dir = "../examples/ek_ra8d2/hw_validated/hil/ra8_cache_store_demo";
        const demo_incs = &[_][]const u8{
            b.fmt("{s}/inc", .{demo_dir}),
            "../libs/ra8_cache_store/inc",
            "../libs/ra8_cache_store/src",
        };
        const c_mod = makeLxTranslator(b, ctx, translate_c_dep, wf, "cache_store_demo",
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include "cache_store_demo.h"
            \\#include "lx_api.h"
            \\#include "lx_nor_ram.h"
            \\#include "ra8_err.h"
            \\#include "ra8_log.h"
            \\
        , levelx, demo_incs);
        const mod = b.createModule(.{
            .root_source_file = b.path("misc/tests/cache_store_demo_test.zig"),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("c", c_mod);
        paths.addCommonIncludes(b, mod, ctx.bundle.esp_hosted);
        mod.addIncludePath(b.path(b.fmt("{s}/inc", .{demo_dir})));
        mod.addIncludePath(b.path("../libs/ra8_cache_store/inc"));
        mod.addIncludePath(b.path("../libs/ra8_cache_store/src"));
        mod.addIncludePath(levelx.path("common/inc"));
        mod.addCSourceFile(.{ .file = b.path(b.fmt("{s}/src/cache_store_demo.c", .{demo_dir})), .flags = lx_test_flags });
        mod.addCSourceFile(.{ .file = b.path(b.fmt("{s}/src/lx_nor_ram.c", .{demo_dir})), .flags = lx_test_flags });
        const exe = b.addTest(.{ .name = "test_cache_store_demo", .root_module = mod, .use_llvm = true, .use_lld = true });
        exe.root_module.linkLibrary(lx_lib);
        exe.root_module.linkLibrary(ctx.bundle.zig_archives.cache_store);
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "storage_special", "test_cache_store_demo");
        count += 1;
    }

    return count;
}

fn wireAlphabetSoup(b: *std.Build, ctx: SpecialContext) usize {
    const app_dir = "../apps/host/alphabet_soup";
    const mod = b.createModule(.{
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    const incs = [_][]const u8{
        b.fmt("{s}/inc", .{app_dir}),
        b.fmt("{s}/src", .{app_dir}),
        "../libs/if/inc",
        "../libs/ra8_core/inc",
        "../libs/ra8_io/inc",
        "../libs/ra8_mem/inc",
        "../port/posix/inc",
        "../port/posix/src",
        "support/inc",
    };
    for (incs) |inc| mod.addIncludePath(b.path(inc));

    const flags = &[_][]const u8{
        "-std=gnu23",
        "-DRA8_OFF_TARGET",
        "-Wall",
        "-Wextra",
        "-Werror",
        "-Wformat=2",
        "-Wconversion",
        "-Wsign-conversion",
        "-Wstrict-prototypes",
        "-Wmissing-prototypes",
    };
    const srcs = [_][]const u8{
        b.fmt("{s}/tests/src/test_alphabet_soup.c", .{app_dir}),
        b.fmt("{s}/src/alphabet_soup.c", .{app_dir}),
        b.fmt("{s}/src/alphabet_soup_cli.c", .{app_dir}),
        "../port/posix/src/fw_if_fs_posix.c",
        "../port/posix/src/fw_if_fs_posix_bind.c",
        "../port/posix/src/fw_if_fs_posix_common.c",
        "../port/posix/src/fw_if_fs_posix_stream.c",
        "../port/posix/src/ra8_host.c",
        "../port/posix/src/ra8_io_stream_posix.c",
    };
    for (srcs) |src| mod.addCSourceFile(.{ .file = b.path(src), .flags = flags });

    const exe = b.addExecutable(.{ .name = "test_alphabet_soup", .root_module = mod });
    exe.link_gc_sections = true;
    exe.root_module.linkLibrary(ctx.bundle.zig_archives.fw_if_fs);
    exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_io);
    exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_mem);
    exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_core_zig);
    exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_arch);
    ctx.build_step.dependOn(&exe.step);
    ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
    recordTest(b, ctx.manifest, "host", "test_alphabet_soup");
    return 1;
}

fn addTfPsaIncludes(mod: *std.Build.Module, tfpsa: *std.Build.Dependency) void {
    const dirs = [_][]const u8{
        "include",
        "drivers/builtin/include",
        "core",
        "dispatch",
        "drivers/builtin/src",
        "platform",
        "utilities",
        "extras",
    };
    for (dirs) |d| mod.addIncludePath(tfpsa.path(d));
}

fn buildTfPsaKatLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    tfpsa: *std.Build.Dependency,
) *std.Build.Step.Compile {
    const mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    addTfPsaIncludes(mod, tfpsa);
    const flags = &[_][]const u8{ "-std=gnu23", "-fno-strict-aliasing", "-w" };
    const subdirs = [_][]const u8{ "core", "drivers/builtin/src", "platform", "utilities", "extras" };
    for (subdirs) |sub| {
        const files = fs_glob.globDepBySuffix(b, tfpsa, sub, "", ".c", &.{});
        if (files.len == 0) continue;
        mod.addCSourceFiles(.{
            .root = tfpsa.path(sub),
            .files = files,
            .flags = flags,
        });
    }
    return b.addLibrary(.{ .name = "ra8_tfpsa_host_kat", .linkage = .static, .root_module = mod });
}

fn buildLevelxNorLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    levelx: *std.Build.Dependency,
) *std.Build.Step.Compile {
    const mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addIncludePath(levelx.path("common/inc"));
    const files = fs_glob.globDepBySuffix(
        b,
        levelx,
        "common/src",
        "lx_nor_",
        ".c",
        &.{"lx_nor_flash_simulator.c"},
    );
    mod.addCSourceFiles(.{
        .root = levelx.path("common/src"),
        .files = files,
        .flags = &.{ "-std=gnu23", "-DLX_STANDALONE_ENABLE", "-fno-strict-aliasing", "-w" },
    });
    return b.addLibrary(.{ .name = "ra8_levelx_nor", .linkage = .static, .root_module = mod });
}
