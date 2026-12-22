// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Special host unit-test targets outside the standard auto-glob:
//! - real TF-PSA-Crypto backend suite (`test_psa_real_kat`)
//! - RA8P1-gated NPU suites (`test_ra8_npu`, `test_ra8_npu_loader`)
//! - LevelX / VFS storage suites (`test_ra8_cache_store`, `test_lx_fs_backend`,
//!   `test_lx_fs_vfs_e2e`, `test_vfs_port_demo_consumer`, `test_cache_store_demo`)
//! - hosted Alphabet Soup unit suite (`test_alphabet_soup`)

const std = @import("std");
const repo = @import("repo.zig");
const workspace = @import("../zig_build_graph/workspace/all.zig");
const core_hal = @import("core_hal.zig");
const mocks_support = @import("mocks_support.zig");

pub const SpecialContext = struct {
    bundle: core_hal.CoreHalBundle,
    target: std.Build.ResolvedTarget,
    c_optimize: std.lang.Optimize,
    /// Optimize mode of every in-tree package instantiated through the workspace.
    zig_optimize: std.lang.Optimize,
    suite: []const u8,
    filter: ?[]const u8,
    build_step: *std.Build.Step,
    run_step: *std.Build.Step,
    manifest: *std.ArrayList(u8),
    selected_names: ?*const std.StringHashMap(void) = null,
    collect_names: ?*std.ArrayList([]const u8) = null,
    allocator: ?std.mem.Allocator = null,
};

pub fn matchesAnySuite(
    ctx: SpecialContext,
    name: []const u8,
    suites: []const []const u8,
) bool {
    if (ctx.filter) |needle| {
        if (needle.len > 0 and std.mem.indexOf(u8, name, needle) == null) return false;
    }
    var suite_ok = std.mem.eql(u8, ctx.suite, "all") or std.mem.eql(u8, ctx.suite, "special");
    if (!suite_ok) {
        for (suites) |s| {
            if (std.mem.eql(u8, ctx.suite, s)) {
                suite_ok = true;
                break;
            }
        }
    }
    if (!suite_ok) return false;

    if (ctx.collect_names) |list| {
        const alloc = ctx.allocator orelse @panic("SpecialContext.allocator required with collect_names");
        list.append(alloc, name) catch @panic("OOM");
        return false;
    }
    if (ctx.selected_names) |set| {
        if (!set.contains(name)) return false;
    }
    return true;
}

pub fn recordTest(b: *std.Build, manifest: *std.ArrayList(u8), suite_name: []const u8, name: []const u8) void {
    manifest.print(b.allocator, "{s}\tstandalone\t{s}\n", .{ suite_name, name }) catch @panic("OOM");
}

pub fn createSpecialHostApiModule(b: *std.Build, ctx: SpecialContext) *std.Build.Module {
    const ra8_regs_mod = workspace.dependency(b, "ra8_hal", .{}).module("ra8_regs");
    const host_common_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/host_common_api.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    host_common_mod.addImport("fw_core", ctx.bundle.zig_archives.fw_core_mod);
    host_common_mod.addImport("ra8_regs", ra8_regs_mod);

    const support_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/support_api.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    support_mod.addImport("host_common_api", host_common_mod);

    const compat_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/special_host_api.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = true,
    });
    compat_mod.addImport("host_common_api", host_common_mod);
    compat_mod.addImport("support_api", support_mod);
    compat_mod.addImport("ra8_regs", ra8_regs_mod);
    return compat_mod;
}

pub fn wireCoreCryptoNpuStorage(b: *std.Build, ctx: SpecialContext) usize {
    var count: usize = 0;
    var compat_mod_cache: ?*std.Build.Module = null;

    // 3. Real TF-PSA-Crypto KAT suite
    const want_kat = matchesAnySuite(ctx, "test_psa_real_kat", &.{ "misc", "security", "crypto" });
    if (want_kat) {
        {
            const fw_tls = workspace.dependency(b, "fw_tls", .{ .target = ctx.target, .optimize = ctx.zig_optimize });
            const compat_mod = compat_mod_cache orelse blk: {
                const m = createSpecialHostApiModule(b, ctx);
                compat_mod_cache = m;
                break :blk m;
            };
            const mod = b.createModule(.{
                .root_source_file = repo.path(b, "misc/tests/psa_real_kat_test.zig"),
                .target = ctx.target,
                .optimize = ctx.c_optimize,
                .link_libc = true,
                .sanitize_c = .off,
            });
            mod.addImport("special_host_api", compat_mod);
            const exe = b.addTest(.{ .name = "test_psa_real_kat", .root_module = mod, .use_llvm = true, .use_lld = true });
            exe.root_module.linkLibrary(fw_tls.artifact("fw_tls_crypto"));
            ctx.build_step.dependOn(&exe.step);
            ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
            recordTest(b, ctx.manifest, "crypto", "test_psa_real_kat");
            count += 1;
        }
    }

    // 4. RA8P1-gated NPU suites
    count += wireNpuSuites(b, ctx, &compat_mod_cache);

    // 5. LevelX & VFS storage suites
    count += wireStorageSpecialSuites(b, ctx, &compat_mod_cache);

    // 6. Hosted Alphabet Soup unit suite
    if (matchesAnySuite(ctx, "test_alphabet_soup", &.{ "host", "apps", "host_alphabet_soup" })) {
        count += wireAlphabetSoup(b, ctx);
    }

    return count;
}

fn wireNpuSuites(
    b: *std.Build,
    ctx: SpecialContext,
    compat_mod_cache: *?*std.Build.Module,
) usize {
    var count: usize = 0;

    if (matchesAnySuite(ctx, "test_ra8_npu", &.{ "misc", "npu" })) {
        const compat_mod = compat_mod_cache.* orelse blk: {
            const m = createSpecialHostApiModule(b, ctx);
            compat_mod_cache.* = m;
            break :blk m;
        };
        const mod = b.createModule(.{
            .root_source_file = repo.path(b, "misc/tests/ra8_npu_test.zig"),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("special_host_api", compat_mod);
        const exe = b.addTest(.{ .name = "test_ra8_npu", .root_module = mod, .use_llvm = true, .use_lld = true });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "npu", "test_ra8_npu");
        count += 1;
    }

    if (matchesAnySuite(ctx, "test_ra8_npu_loader", &.{ "misc", "npu" })) {
        const compat_mod = compat_mod_cache.* orelse blk: {
            const m = createSpecialHostApiModule(b, ctx);
            compat_mod_cache.* = m;
            break :blk m;
        };
        const mod = b.createModule(.{
            .root_source_file = repo.path(b, "misc/tests/ra8_npu_loader_test.zig"),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("special_host_api", compat_mod);
        const exe = b.addTest(.{ .name = "test_ra8_npu_loader", .root_module = mod, .use_llvm = true, .use_lld = true });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "npu", "test_ra8_npu_loader");
        count += 1;
    }

    return count;
}

fn wireStorageSpecialSuites(
    b: *std.Build,
    ctx: SpecialContext,
    compat_mod_cache: *?*std.Build.Module,
) usize {
    var count: usize = 0;
    const want_vfs = matchesAnySuite(ctx, "test_vfs_port_demo_consumer", &.{ "storage", "storage_special", "misc" });
    const want_cs = matchesAnySuite(ctx, "test_ra8_cache_store", &.{ "storage", "storage_special", "misc" });
    const want_lx = matchesAnySuite(ctx, "test_lx_fs_backend", &.{ "storage", "storage_special", "misc" });
    const want_e2e = matchesAnySuite(ctx, "test_lx_fs_vfs_e2e", &.{ "storage", "storage_special", "misc" });
    const want_demo = matchesAnySuite(ctx, "test_cache_store_demo", &.{ "storage", "storage_special", "misc" });

    if (!(want_vfs or want_cs or want_lx or want_e2e or want_demo)) return 0;

    const compat_mod = compat_mod_cache.* orelse blk: {
        const m = createSpecialHostApiModule(b, ctx);
        compat_mod_cache.* = m;
        break :blk m;
    };

    if (want_vfs) {
        const mod = b.createModule(.{
            .root_source_file = repo.path(b, "misc/tests/vfs_port_demo_consumer_test.zig"),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("special_host_api", compat_mod);
        const exe = b.addTest(.{ .name = "test_vfs_port_demo_consumer", .root_module = mod, .use_llvm = true, .use_lld = true });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "storage_special", "test_vfs_port_demo_consumer");
        count += 1;
    }

    if (!(want_cs or want_lx or want_e2e or want_demo)) return count;
    const ra8_wear_level = workspace.dependency(b, "ra8_wear_level", .{ .target = ctx.target, .optimize = ctx.zig_optimize });
    const lx_lib = ra8_wear_level.artifact("ra8_wear_level_nor");
    const lx_fs_be_lib = ra8_wear_level.artifact("ra8_lx_fs_backend");
    const lx_fake_ram = mocks_support.buildLxNorFakeRamLib(b, ctx.target, ctx.c_optimize, ctx.bundle.c6proto, ra8_wear_level);

    if (want_cs) {
        const mod = b.createModule(.{
            .root_source_file = repo.path(b, "misc/tests/ra8_cache_store_test.zig"),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("special_host_api", compat_mod);
        const exe = b.addTest(.{ .name = "test_ra8_cache_store", .root_module = mod, .use_llvm = true, .use_lld = true });
        exe.root_module.linkLibrary(lx_fs_be_lib);
        exe.root_module.linkLibrary(lx_lib);
        exe.root_module.linkLibrary(lx_fake_ram);
        exe.root_module.linkLibrary(ctx.bundle.zig_archives.cache_store);
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "storage_special", "test_ra8_cache_store");
        count += 1;
    }

    if (want_lx) {
        const mod = b.createModule(.{
            .root_source_file = repo.path(b, "misc/tests/lx_fs_backend_test.zig"),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("special_host_api", compat_mod);
        const exe = b.addTest(.{ .name = "test_lx_fs_backend", .root_module = mod, .use_llvm = true, .use_lld = true });
        exe.root_module.linkLibrary(lx_fs_be_lib);
        exe.root_module.linkLibrary(lx_lib);
        exe.root_module.linkLibrary(lx_fake_ram);
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "storage_special", "test_lx_fs_backend");
        count += 1;
    }

    if (want_e2e) {
        const mod = b.createModule(.{
            .root_source_file = repo.path(b, "misc/tests/lx_fs_vfs_e2e_test.zig"),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("special_host_api", compat_mod);
        const exe = b.addTest(.{ .name = "test_lx_fs_vfs_e2e", .root_module = mod, .use_llvm = true, .use_lld = true });
        exe.root_module.linkLibrary(lx_fs_be_lib);
        exe.root_module.linkLibrary(lx_lib);
        exe.root_module.linkLibrary(lx_fake_ram);
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "storage_special", "test_lx_fs_vfs_e2e");
        count += 1;
    }

    if (want_demo) {
        const demo_dir = "../examples/ek_ra8d2/hw_validated/hil/ra8_cache_store_demo";
        const mod = b.createModule(.{
            .root_source_file = repo.path(b, "misc/tests/cache_store_demo_test.zig"),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("special_host_api", compat_mod);
        const demo_zig_mod = b.createModule(.{
            .root_source_file = repo.path(b, b.fmt("{s}/src/cache_store_demo.zig", .{demo_dir})),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
        });
        mod.addImport("cache_store_demo", demo_zig_mod);
        const exe = b.addTest(.{ .name = "test_cache_store_demo", .root_module = mod, .use_llvm = true, .use_lld = true });
        exe.root_module.linkLibrary(lx_fs_be_lib);
        exe.root_module.linkLibrary(lx_lib);
        exe.root_module.linkLibrary(lx_fake_ram);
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
        .root_source_file = repo.path(b, "../apps/host/alphabet_soup/tests/alphabet_soup_test.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    const soup_mod = b.createModule(.{
        .root_source_file = repo.path(b, b.fmt("{s}/src/soup_root.zig", .{app_dir})),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    soup_mod.addImport("ra8_posix", ctx.bundle.zig_archives.ra8_posix_mod);
    mod.addImport("ra8_posix", ctx.bundle.zig_archives.ra8_posix_mod);
    mod.addImport("soup", soup_mod);

    const exe = b.addTest(.{ .name = "test_alphabet_soup", .root_module = mod });
    exe.link_gc_sections = true;
    exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_posix);
    exe.root_module.linkLibrary(ctx.bundle.zig_archives.fw_if_fs);
    exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_io);
    exe.root_module.linkLibrary(ctx.bundle.zig_archives.fw_mem);
    exe.root_module.linkLibrary(ctx.bundle.zig_archives.fw_core_zig);
    exe.root_module.linkLibrary(ctx.bundle.zig_archives.fw_arch_armv8m);
    ctx.build_step.dependOn(&exe.step);
    ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
    recordTest(b, ctx.manifest, "host", "test_alphabet_soup");
    return 1;
}
