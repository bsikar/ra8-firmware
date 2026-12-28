// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Special host unit-test targets outside the standard auto-glob:
//! - real TF-PSA-Crypto backend suite (`test_psa_real_kat`)
//! - RA8P1-gated NPU suites (`test_ra8_npu`, `test_ra8_npu_loader`)
//! - LevelX / VFS storage suites (`test_ra8_cache_store`, `test_lx_fs_backend`,
//!   `test_lx_fs_vfs_e2e`, `test_vfs_port_demo_consumer`, `test_cache_store_demo`)

const std = @import("std");
const repo = @import("repo.zig");
const workspace = @import("../../build/workspace/all.zig");
const core_hal = @import("core_hal.zig");
const mocks_support = @import("mocks_support.zig");

pub const SpecialContext = struct {
    bundle: core_hal.CoreHalBundle,
    target: std.Build.ResolvedTarget,
    host_optimize: std.lang.Optimize,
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

pub fn wireCoreCryptoNpuStorage(b: *std.Build, ctx: SpecialContext) usize {
    var count: usize = 0;

    // 3. Real TF-PSA-Crypto KAT suite
    const want_kat = matchesAnySuite(ctx, "test_psa_real_kat", &.{ "misc", "security", "crypto" });
    if (want_kat) {
        const fw_tls = workspace.dependency(b, "fw_tls", .{ .target = ctx.target, .optimize = ctx.zig_optimize });
        const mod = b.createModule(.{
            .root_source_file = repo.path(b, "misc/tests/psa_real_kat.zig"),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("fw_tls", fw_tls.module("fw_tls"));
        mod.addImport("fw_core", ctx.bundle.zig_archives.fw_core_mod);
        const exe = b.addTest(.{ .name = "test_psa_real_kat", .root_module = mod, .use_llvm = true, .use_lld = true });
        exe.root_module.linkLibrary(fw_tls.artifact("fw_tls_crypto"));
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "crypto", "test_psa_real_kat");
        count += 1;
    }

    // 4. RA8P1-gated NPU suites
    count += wireNpuSuites(b, ctx);

    // 5. LevelX & VFS storage suites
    count += wireStorageSpecialSuites(b, ctx);

    return count;
}

fn wireNpuSuites(
    b: *std.Build,
    ctx: SpecialContext,
) usize {
    var count: usize = 0;

    if (matchesAnySuite(ctx, "test_ra8_npu", &.{ "misc", "npu" })) {
        const mod = b.createModule(.{
            .root_source_file = repo.path(b, "misc/tests/ra8_npu.zig"),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("ra8_regs", ctx.bundle.zig_archives.ra8_regs_mod);
        const exe = b.addTest(.{ .name = "test_ra8_npu", .root_module = mod, .use_llvm = true, .use_lld = true });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "npu", "test_ra8_npu");
        count += 1;
    }

    if (matchesAnySuite(ctx, "test_ra8_npu_loader", &.{ "misc", "npu" })) {
        const mod = b.createModule(.{
            .root_source_file = repo.path(b, "misc/tests/ra8_npu_loader.zig"),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("ra8_regs", ctx.bundle.zig_archives.ra8_regs_mod);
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
) usize {
    var count: usize = 0;
    const want_vfs = matchesAnySuite(ctx, "test_vfs_port_demo_consumer", &.{ "misc", "storage", "storage_special" });
    const want_cache = matchesAnySuite(ctx, "test_ra8_cache_store", &.{ "misc", "storage", "storage_special" });
    const want_lx = matchesAnySuite(ctx, "test_lx_fs_backend", &.{ "misc", "storage", "storage_special" });
    const want_e2e = matchesAnySuite(ctx, "test_lx_fs_vfs_e2e", &.{ "misc", "storage", "storage_special" });
    const want_demo = matchesAnySuite(ctx, "test_cache_store_demo", &.{ "misc", "storage", "storage_special" });

    if (!want_vfs and !want_cache and !want_lx and !want_e2e and !want_demo) return 0;

    const fw_if_api_mod = workspace.dependency(b, "if", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_if_api");
    const if_ra8_vfs_mod = workspace.dependency(b, "if_ra8_vfs", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("if_ra8_vfs");
    const ra8_wear_level = workspace.dependency(b, "ra8_wear_level", .{ .target = ctx.target, .optimize = ctx.zig_optimize });
    const fw_cache_store_mod = workspace.dependency(b, "fw_cache_store", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_cache_store");
    const lx_nor_fake_ram_mod = mocks_support.createLxNorFakeRamModule(b, ctx.target, ctx.host_optimize, ra8_wear_level);
    const lx_lib = ra8_wear_level.artifact("ra8_wear_level_nor");
    const lx_fs_be_lib = ra8_wear_level.artifact("ra8_lx_fs_backend");

    const addStorageImports = struct {
        fn add(
            mod: *std.Build.Module,
            c: SpecialContext,
            if_api: *std.Build.Module,
            vfs: *std.Build.Module,
            wl: workspace.Package,
            cache_store: *std.Build.Module,
            lx_fake: *std.Build.Module,
        ) void {
            mod.addImport("fw_if_api", if_api);
            mod.addImport("if_ra8_vfs", vfs);
            mod.addImport("fw_fs", c.bundle.zig_archives.fw_fs_mod);
            mod.addImport("ra8_io", c.bundle.zig_archives.ra8_io_mod);
            mod.addImport("fw_mem", c.bundle.zig_archives.fw_mem_mod);
            mod.addImport("ra8_wear_level_nor", wl.module("ra8_wear_level_nor"));
            mod.addImport("ra8_lx_fs_backend", wl.module("ra8_lx_fs_backend"));
            mod.addImport("fw_cache_store", cache_store);
            mod.addImport("lx_nor_fake_ram", lx_fake);
        }
    }.add;

    if (want_vfs) {
        const mod = b.createModule(.{
            .root_source_file = repo.path(b, "misc/tests/vfs_port_demo_consumer.zig"),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        addStorageImports(mod, ctx, fw_if_api_mod, if_ra8_vfs_mod, ra8_wear_level, fw_cache_store_mod, lx_nor_fake_ram_mod);
        const exe = b.addTest(.{ .name = "test_vfs_port_demo_consumer", .root_module = mod, .use_llvm = true, .use_lld = true });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "storage_special", "test_vfs_port_demo_consumer");
        count += 1;
    }

    if (want_cache) {
        const mod = b.createModule(.{
            .root_source_file = repo.path(b, "misc/tests/ra8_cache_store.zig"),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        addStorageImports(mod, ctx, fw_if_api_mod, if_ra8_vfs_mod, ra8_wear_level, fw_cache_store_mod, lx_nor_fake_ram_mod);
        const exe = b.addTest(.{ .name = "test_ra8_cache_store", .root_module = mod, .use_llvm = true, .use_lld = true });
        exe.root_module.linkLibrary(lx_fs_be_lib);
        exe.root_module.linkLibrary(lx_lib);
        exe.root_module.linkLibrary(ctx.bundle.zig_archives.cache_store);
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "storage_special", "test_ra8_cache_store");
        count += 1;
    }

    if (want_lx) {
        const mod = b.createModule(.{
            .root_source_file = repo.path(b, "misc/tests/lx_fs_backend.zig"),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        addStorageImports(mod, ctx, fw_if_api_mod, if_ra8_vfs_mod, ra8_wear_level, fw_cache_store_mod, lx_nor_fake_ram_mod);
        const exe = b.addTest(.{ .name = "test_lx_fs_backend", .root_module = mod, .use_llvm = true, .use_lld = true });
        exe.root_module.linkLibrary(lx_fs_be_lib);
        exe.root_module.linkLibrary(lx_lib);
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "storage_special", "test_lx_fs_backend");
        count += 1;
    }

    if (want_e2e) {
        const mod = b.createModule(.{
            .root_source_file = repo.path(b, "misc/tests/lx_fs_vfs_e2e.zig"),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        addStorageImports(mod, ctx, fw_if_api_mod, if_ra8_vfs_mod, ra8_wear_level, fw_cache_store_mod, lx_nor_fake_ram_mod);
        const exe = b.addTest(.{ .name = "test_lx_fs_vfs_e2e", .root_module = mod, .use_llvm = true, .use_lld = true });
        exe.root_module.linkLibrary(lx_fs_be_lib);
        exe.root_module.linkLibrary(lx_lib);
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        recordTest(b, ctx.manifest, "storage_special", "test_lx_fs_vfs_e2e");
        count += 1;
    }

    if (want_demo) {
        const demo_dir = "../examples/ek_ra8d2/ra8_cache_store_demo";
        const mod = b.createModule(.{
            .root_source_file = repo.path(b, "misc/tests/cache_store_demo.zig"),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        addStorageImports(mod, ctx, fw_if_api_mod, if_ra8_vfs_mod, ra8_wear_level, fw_cache_store_mod, lx_nor_fake_ram_mod);
        const demo_zig_mod = b.createModule(.{
            .root_source_file = repo.path(b, b.fmt("{s}/src/cache_store_demo.zig", .{demo_dir})),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
        });
        demo_zig_mod.addImport("fw_cache_store", fw_cache_store_mod);
        mod.addImport("cache_store_demo", demo_zig_mod);
        const exe = b.addTest(.{ .name = "test_cache_store_demo", .root_module = mod, .use_llvm = true, .use_lld = true });
        exe.root_module.linkLibrary(lx_fs_be_lib);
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
