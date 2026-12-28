// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Core + HAL + mocks host build bundle.
//!
//! Collects `ra8_fake_mmap.o`, pure-Zig mock/support modules, and all standard
//! host Zig archives into a single `CoreHalBundle` that every host test target
//! attaches to.

const std = @import("std");
const repo = @import("repo.zig");
const workspace = @import("../../build/workspace/all.zig");
const mocks_support = @import("mocks_support.zig");
const zig_libs = @import("zig_libs.zig");

pub const CoreHalBundle = struct {
    ra8_test_mocks_mod: *std.Build.Module,
    mocks_lib: *std.Build.Step.Compile,
    fake_mmap_obj: *std.Build.Step.Compile,
    fixture_objs: [2]*std.Build.Step.Compile,
    fw_os_host_mod: *std.Build.Module,
    fw_if_fs_root_mod: *std.Build.Module,
    c6_model_mod: *std.Build.Module,
    c6link_model_mod: *std.Build.Module,
    zig_archives: zig_libs.ZigArchives,
    c6proto: workspace.Package,

    /// Build `ra8_fake_mmap.o`, pure-Zig mock/support modules, and all Zig archives once.
    pub fn init(
        b: *std.Build,
        target: std.Build.ResolvedTarget,
        zig_optimize: std.lang.Optimize,
    ) CoreHalBundle {
        const c6proto = workspace.dependency(b, "ra8_c6proto", .{ .target = target, .optimize = zig_optimize });
        const archives = zig_libs.ZigArchives.init(b, target, zig_optimize, c6proto);

        const ra8_test_mocks_mod = mocks_support.createTestMocksModule(
            b,
            target,
            zig_optimize,
            archives.fw_core_mod,
            archives.ra8_hal_mod,
            archives.ra8_regs_mod,
        );
        const mocks_lib = mocks_support.buildTestMocksLib(b, ra8_test_mocks_mod);
        const fake_mmap_obj = mocks_support.buildFakeMmapObj(b, target, zig_optimize, false);

        const fw_c6link_mod = workspace.dependency(b, "fw_c6link", .{ .target = target, .optimize = zig_optimize }).module("fw_c6link");
        const fw_if_api_mod = workspace.dependency(b, "if", .{ .target = target, .optimize = zig_optimize }).module("fw_if_api");
        const if_ra8_vfs_mod = workspace.dependency(b, "if_ra8_vfs", .{ .target = target, .optimize = zig_optimize }).module("if_ra8_vfs");

        const fw_os_host_mod = mocks_support.createFwOsHostModule(b, target, zig_optimize, archives.fw_core_mod);
        const fw_if_fs_root_mod = mocks_support.createFwIfFsRootModule(b, target, zig_optimize, archives.fw_core_mod, fw_if_api_mod, if_ra8_vfs_mod);
        const c6_model_mod = mocks_support.createC6ModelModule(b, target, zig_optimize, archives.fw_core_mod, fw_c6link_mod);
        const c6link_model_mod = mocks_support.createC6linkModelModule(b, target, zig_optimize, archives.fw_core_mod, fw_c6link_mod, c6_model_mod);

        const fixture_specs = [_]struct { name: []const u8, path: []const u8 }{
            .{ .name = "ahem_fixture", .path = "fixtures/ahem_fixture.zig" },
            .{ .name = "unarch_xz_fixture", .path = "../libs/codecs/fw_unarch/tests/unarch_xz_fixture.zig" },
        };
        var fixture_objs: [2]*std.Build.Step.Compile = undefined;
        for (fixture_specs, 0..) |spec, idx| {
            const fmod = b.createModule(.{
                .root_source_file = repo.path(b, spec.path),
                .target = target,
                .optimize = .ReleaseSafe,
            });
            fixture_objs[idx] = b.addObject(.{
                .name = spec.name,
                .root_module = fmod,
            });
        }

        return .{
            .ra8_test_mocks_mod = ra8_test_mocks_mod,
            .mocks_lib = mocks_lib,
            .fake_mmap_obj = fake_mmap_obj,
            .fixture_objs = fixture_objs,
            .fw_os_host_mod = fw_os_host_mod,
            .fw_if_fs_root_mod = fw_if_fs_root_mod,
            .c6_model_mod = c6_model_mod,
            .c6link_model_mod = c6link_model_mod,
            .zig_archives = archives,
            .c6proto = c6proto,
        };
    }

    /// Attach `ra8_fake_mmap.o`, pure-Zig mock module, all standard Zig archives,
    /// libc/libm, and the Linux host image base pin to a test executable.
    pub fn attach(
        self: CoreHalBundle,
        exe: *std.Build.Step.Compile,
        target: std.Build.ResolvedTarget,
    ) void {
        self.attachFiltered(exe, target, null);
    }

    pub fn attachWithout(
        self: CoreHalBundle,
        exe: *std.Build.Step.Compile,
        target: std.Build.ResolvedTarget,
        skip_archive: []const u8,
    ) void {
        self.attachFiltered(exe, target, skip_archive);
    }

    fn attachFiltered(
        self: CoreHalBundle,
        exe: *std.Build.Step.Compile,
        target: std.Build.ResolvedTarget,
        skip_archive: ?[]const u8,
    ) void {
        exe.root_module.addObject(self.fake_mmap_obj);
        for (self.fixture_objs) |fobj| exe.root_module.addObject(fobj);
        exe.root_module.linkLibrary(self.mocks_lib);
        for (self.zig_archives.standard) |lib| {
            if (skip_archive) |skip| {
                if (std.mem.eql(u8, lib.name, skip)) continue;
            }
            exe.root_module.linkLibrary(lib);
        }
        if (exe.root_module.root_source_file != null) {
            exe.root_module.addImport("fw_core", self.zig_archives.fw_core_mod);
            exe.root_module.addImport("ra8_board_ek_ra8d2", self.zig_archives.ra8_board_ek_ra8d2_mod);
            exe.root_module.addImport("ra8_hal", self.zig_archives.ra8_hal_mod);
            exe.root_module.addImport("ra8_test_mocks", self.ra8_test_mocks_mod);
        }
        exe.root_module.linkSystemLibrary("m", .{});
        applyHostImagePin(exe, target);
    }

    pub fn attachWithReflowV2(
        self: CoreHalBundle,
        exe: *std.Build.Step.Compile,
        target: std.Build.ResolvedTarget,
    ) void {
        exe.root_module.addObject(self.fake_mmap_obj);
        for (self.fixture_objs) |fobj| exe.root_module.addObject(fobj);
        exe.root_module.linkLibrary(self.mocks_lib);
        self.zig_archives.linkAllReflowV2(exe.root_module);
        if (exe.root_module.root_source_file != null) {
            exe.root_module.addImport("fw_core", self.zig_archives.fw_core_mod);
            exe.root_module.addImport("ra8_board_ek_ra8d2", self.zig_archives.ra8_board_ek_ra8d2_mod);
            exe.root_module.addImport("ra8_hal", self.zig_archives.ra8_hal_mod);
            exe.root_module.addImport("ra8_test_mocks", self.ra8_test_mocks_mod);
        }
        exe.root_module.linkSystemLibrary("m", .{});
        applyHostImagePin(exe, target);
    }
};

/// Apply the Linux non-PIE image base pin above the host fake-MMIO peripheral
/// windows `[0x02000000, 0x68100000)` when linking executables that map them.
pub fn applyHostImagePin(exe: *std.Build.Step.Compile, target: std.Build.ResolvedTarget) void {
    if (target.result.os.tag == .linux) {
        exe.pie = false;
        exe.image_base = 0x70000000;
    }
}
