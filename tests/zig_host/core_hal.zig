// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared host static library (`libra8_core_hal.a`) and fake-MMIO constructor
//! object (`ra8_fake_mmap.o`).
//!
//! Compiles every first-party C library source, host mock, and vendored SOUP
//! decoder once, matching `tests/cmake/library_sources.cmake` and
//! `tests/cmake/core_hal.cmake`. `ra8_fake_mmap.c` is compiled as a standalone
//! object so its `[[gnu::constructor]]` is unconditionally linked into every
//! host test binary even when the test does not directly reference a symbol
//! from it.

const std = @import("std");
const repo = @import("repo.zig");
const workspace = @import("../zig_build_graph/workspace/all.zig");
const mocks_support = @import("mocks_support.zig");
const zig_libs = @import("zig_libs.zig");

pub const CoreHalBundle = struct {
    lib: ?*std.Build.Step.Compile,
    mocks_lib: *std.Build.Step.Compile,
    fake_mmap_obj: *std.Build.Step.Compile,
    fixture_objs: [4]*std.Build.Step.Compile,
    support_fw_os: *std.Build.Step.Compile,
    support_fw_if_fs: *std.Build.Step.Compile,
    c6_model: *std.Build.Step.Compile,
    support_c6link_model: *std.Build.Step.Compile,
    zig_archives: zig_libs.ZigArchives,
    c6proto: workspace.Package,

    /// Build `libra8_core_hal.a`, `ra8_fake_mmap.o`, and all migrated Zig archives once.
    pub fn init(
        b: *std.Build,
        target: std.Build.ResolvedTarget,
        c_optimize: std.lang.Optimize,
        zig_optimize: std.lang.Optimize,
    ) CoreHalBundle {
        const c6proto = workspace.dependency(b, "ra8_c6proto", .{ .target = target, .optimize = zig_optimize });
        const archives = zig_libs.ZigArchives.init(b, target, zig_optimize, c6proto);

        _ = c_optimize;
        const lib: ?*std.Build.Step.Compile = null;

        const mocks_lib = mocks_support.buildTestMocksLib(b, target, zig_optimize, c6proto);
        const fake_mmap_obj = mocks_support.buildFakeMmapObj(b, target, zig_optimize, c6proto, false);
        const support_fw_os = mocks_support.buildSupportFwOsLib(b, target, zig_optimize, c6proto);
        const support_fw_if_fs = mocks_support.buildSupportFwIfFsLib(b, target, zig_optimize, c6proto);
        const c6_model = mocks_support.buildC6ModelLib(b, target, zig_optimize, c6proto);
        const support_c6link_model = mocks_support.buildSupportC6linkModelLib(b, target, zig_optimize, c6proto);

        const fixture_specs = [_]struct { name: []const u8, path: []const u8 }{
            .{ .name = "ahem_fixture", .path = "fixtures/ahem_fixture.zig" },
            .{ .name = "unarch_xz_fixture", .path = "../apps/shared_libs/fw_unarch/tests/unarch_xz_fixture.zig" },
            .{ .name = "rabook_parity_fixtures", .path = "../apps/shared_libs/fw_rabook_compile/tests/rabook_parity_fixtures.zig" },
            .{ .name = "mg_page_fixture", .path = "../examples/ek_ra8d2/hw_pending/ereader_manga/fixtures/mg_page_fixture.zig" },
        };
        var fixture_objs: [4]*std.Build.Step.Compile = undefined;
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
            .lib = lib,
            .mocks_lib = mocks_lib,
            .fake_mmap_obj = fake_mmap_obj,
            .fixture_objs = fixture_objs,
            .support_fw_os = support_fw_os,
            .support_fw_if_fs = support_fw_if_fs,
            .c6_model = c6_model,
            .support_c6link_model = support_c6link_model,
            .zig_archives = archives,
            .c6proto = c6proto,
        };
    }

    /// Attach `ra8_fake_mmap.o`, `libra8_core_hal.a`, all standard Zig archives,
    /// libc/libm, and the Linux host image base pin to a test executable.
    pub fn attach(
        self: CoreHalBundle,
        exe: *std.Build.Step.Compile,
        target: std.Build.ResolvedTarget,
    ) void {
        exe.root_module.addObject(self.fake_mmap_obj);
        for (self.fixture_objs) |fobj| exe.root_module.addObject(fobj);
        if (self.lib) |lib_step| exe.root_module.linkLibrary(lib_step);
        exe.root_module.linkLibrary(self.mocks_lib);
        self.zig_archives.linkAll(exe.root_module);
        if (exe.root_module.root_source_file != null) {
            exe.root_module.addImport("fw_core", self.zig_archives.fw_core_mod);
            exe.root_module.addImport("ra8_board_ek_ra8d2", self.zig_archives.ra8_board_ek_ra8d2_mod);
            exe.root_module.addImport("ra8_hal", self.zig_archives.ra8_hal_mod);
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
        if (self.lib) |lib_step| exe.root_module.linkLibrary(lib_step);
        exe.root_module.linkLibrary(self.mocks_lib);
        self.zig_archives.linkAllReflowV2(exe.root_module);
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
