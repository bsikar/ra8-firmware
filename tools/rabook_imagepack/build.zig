//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! tools/rabook_imagepack -- host build of the single-file converter /
//! inspector for the first-party content container formats.
//!
//!   zig build --prefix build
//!   ./build/bin/rabook_imagepack convert --format jof --in page.jpg --out page.jof
//!
//! RA8FW-999: built through the Zig graph like every other host tool; the
//! C-era CMake build linked the same Zig archives (ra8_imgdec, ra8_mem,
//! ra8_jpeg, ra8_core) instead of compiling those libraries by path, carried
//! the WebP decode stack through cmake/ra8_webp_vendor.cmake, and ran the
//! six unit targets plus the four integration scripts through CTest.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

// First-party sources carry the project warning bar (NASA Power of 10 Rule
// 10) exactly as they do in the ARM and host-test builds; only vendored SOUP
// is compiled quietly. The feature-macro contract (_GNU_SOURCE) and the
// miniz carve-down definitions come from the C-era target-wide definitions.
const first_party_flags = [_][]const u8{
    "-std=gnu23",              "-Wall",
    "-Wextra",                 "-Werror",
    "-DRA8_OFF_TARGET",        "-D_GNU_SOURCE",
    "-DMINIZ_NO_ARCHIVE_APIS", "-DMINIZ_NO_MALLOC",
    "-DMINIZ_NO_STDIO",        "-DMINIZ_NO_TIME",
};

fn addC(b: *std.Build, mod: *std.Build.Module, root: []const u8, files: []const []const u8, flags: []const []const u8) void {
    mod.addCSourceFiles(.{ .root = b.path(root), .files = files, .flags = flags });
}

const Deps = struct {
    fmt_lib: *std.Build.Step.Compile,
    webp_lib: *std.Build.Step.Compile,
    webp_vendor_lib: *std.Build.Step.Compile,
    imgdec_lib: *std.Build.Step.Compile,
    mem_lib: *std.Build.Step.Compile,
    jpeg_lib: *std.Build.Step.Compile,
    core_lib: *std.Build.Step.Compile,
    arch_lib: *std.Build.Step.Compile,
    jof_lib: *std.Build.Step.Compile,
    jof_c_tests: std.Build.LazyPath,
    compress_lib: *std.Build.Step.Compile,
    miniz_lib: *std.Build.Step.Compile,
    miniz_host_lib: *std.Build.Step.Compile,
    book_lib: *std.Build.Step.Compile,
    io_include_dir: std.Build.LazyPath,
    reflow_include_dir: std.Build.LazyPath,
    stb_image_lib: *std.Build.Step.Compile,
    rabook_compile_lib: *std.Build.Step.Compile,
    rabook_compile_fixture_lib: *std.Build.Step.Compile,
};

fn addEngineTranslatorIncludes(
    b: *std.Build,
    t: Translator,
    deps: Deps,
    with_stb_image: bool,
    with_rabook: bool,
) void {
    t.addIncludePath(b.path("inc"));
    t.addIncludePath(deps.io_include_dir);
    if (with_stb_image) {
        t.addIncludePath(deps.reflow_include_dir);
    }
    if (with_rabook) {
        t.addIncludePath(deps.rabook_compile_fixture_lib.getEmittedIncludeTree());
        t.addIncludePath(deps.rabook_compile_lib.getEmittedIncludeTree());
        t.addIncludePath(b.path("../../apps/shared_libs/jof/seam_shim"));
    }
    t.addIncludePath(deps.fmt_lib.getEmittedIncludeTree());
    t.addIncludePath(deps.webp_lib.getEmittedIncludeTree());
    t.addIncludePath(deps.imgdec_lib.getEmittedIncludeTree());
    t.addIncludePath(deps.jpeg_lib.getEmittedIncludeTree());
    t.addIncludePath(deps.jof_lib.getEmittedIncludeTree());
    t.addIncludePath(deps.compress_lib.getEmittedIncludeTree());
    t.addIncludePath(deps.miniz_lib.getEmittedIncludeTree());
    t.addIncludePath(deps.book_lib.getEmittedIncludeTree());
    t.addIncludePath(deps.mem_lib.getEmittedIncludeTree());
    t.addIncludePath(deps.core_lib.getEmittedIncludeTree());
}

fn linkEngineDeps(
    b: *std.Build,
    mod: *std.Build.Module,
    deps: Deps,
    with_webp: bool,
    with_malloc_miniz: bool,
    with_stb_image: bool,
    with_rabook: bool,
) void {
    mod.addIncludePath(b.path("inc"));
    mod.addIncludePath(deps.io_include_dir);
    if (with_stb_image) {
        mod.addIncludePath(deps.reflow_include_dir);
        mod.linkLibrary(deps.stb_image_lib);
    }
    if (with_rabook) {
        mod.linkLibrary(deps.rabook_compile_fixture_lib);
        mod.linkLibrary(deps.rabook_compile_lib);
    }
    mod.linkLibrary(deps.fmt_lib);
    if (with_webp) {
        mod.linkLibrary(deps.webp_lib);
        mod.linkLibrary(deps.webp_vendor_lib);
    } else {
        mod.addIncludePath(deps.webp_lib.getEmittedIncludeTree());
    }
    mod.linkLibrary(deps.imgdec_lib);
    mod.linkLibrary(deps.jpeg_lib);
    mod.linkLibrary(deps.jof_lib);
    mod.linkLibrary(deps.compress_lib);
    mod.linkLibrary(if (with_malloc_miniz) deps.miniz_host_lib else deps.miniz_lib);
    mod.linkLibrary(deps.book_lib);
    mod.linkLibrary(deps.mem_lib);
    mod.linkLibrary(deps.core_lib);
    mod.linkLibrary(deps.arch_lib);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    // The converter transcodes real images, so the default build optimizes
    // like the C-era tool build did; an explicit -Doptimize still wins.
    const optimize = b.standardOptimizeOption(.{ .preferred_optimize_mode = .ReleaseFast });

    const webp_dep = b.dependency("webp", .{ .target = target, .optimize = optimize });
    const jof_dep = b.dependency("jof", .{ .target = target, .optimize = optimize });
    const compress_dep = b.dependency("compress", .{ .target = target, .optimize = optimize });
    const reflow_dep = b.dependency("reflow", .{ .target = target, .optimize = optimize });
    const rabook_dep = b.dependency("rabook_compile", .{ .target = target, .optimize = optimize });
    const deps = Deps{
        .fmt_lib = b.dependency("ra8_fmt", .{ .target = target, .optimize = optimize }).artifact("ra8_fmt"),
        .webp_lib = webp_dep.artifact("webp"),
        .webp_vendor_lib = webp_dep.artifact("webp_vendor"),
        .imgdec_lib = b.dependency("ra8_imgdec", .{ .target = target, .optimize = optimize }).artifact("ra8_imgdec"),
        .mem_lib = b.dependency("ra8_mem", .{ .target = target, .optimize = optimize }).artifact("ra8_mem"),
        .jpeg_lib = b.dependency("ra8_jpeg", .{ .target = target, .optimize = optimize }).artifact("ra8_jpeg"),
        .core_lib = b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).artifact("ra8_core_zig"),
        .arch_lib = b.dependency("ra8_arch", .{ .target = target, .optimize = optimize }).artifact("ra8_arch"),
        .jof_lib = jof_dep.artifact("jof"),
        .jof_c_tests = jof_dep.namedWriteFiles("c_tests").getDirectory(),
        .compress_lib = compress_dep.artifact("compress"),
        .miniz_lib = compress_dep.artifact("miniz"),
        .miniz_host_lib = compress_dep.artifact("miniz_host"),
        .book_lib = b.dependency("book", .{ .target = target, .optimize = optimize }).artifact("ra8_book"),
        .io_include_dir = b.dependency("ra8_io", .{ .target = target, .optimize = optimize }).artifact("ra8_io").getEmittedIncludeTree(),
        .reflow_include_dir = reflow_dep.artifact("ra8_reflow_parse").getEmittedIncludeTree(),
        .stb_image_lib = reflow_dep.artifact("stb_image"),
        .rabook_compile_lib = rabook_dep.artifact("rabook_compile"),
        .rabook_compile_fixture_lib = rabook_dep.artifact("rabook_compile_fixture"),
    };

    const wf_tool = b.addWriteFiles();
    const tool_hdr = wf_tool.add("rabook_imagepack_c.h",
        \\#include <errno.h>
        \\#include <fcntl.h>
        \\#include <limits.h>
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include <sys/stat.h>
        \\#include <sys/types.h>
        \\#include <unistd.h>
        \\#include "ra8_arena.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_fmt_host_fd_internal.h"
        \\#include "ra8_fmt_host_spool_internal.h"
        \\#include "ra8_fmt_portable_main_internal.h"
        \\#include "ra8_fmt_stream.h"
        \\#include "ra8_log.h"
        \\
    );
    const t_tool: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = tool_hdr,
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .default_init = true,
    });
    t_tool.defineCMacro("RA8_OFF_TARGET", "1");
    t_tool.defineCMacro("_POSIX_C_SOURCE", "200809L");
    t_tool.defineCMacro("static_assert", "_Static_assert");
    t_tool.defineCMacro("alignas", "_Alignas");
    t_tool.defineCMacro("alignof", "_Alignof");
    t_tool.defineCMacro("nullptr", "((void*)0)");
    addEngineTranslatorIncludes(b, t_tool, deps, false, false);

    // Production CLI binary enforces zero allocator/mmap symbols via
    // check_production_surface.sh, so disable C-UBSan on `mod` alone (avoiding
    // libubsan_rt's malloc/free/munmap in debug builds) while test_exes keep
    // default C sanitization.
    const mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .sanitize_c = .off,
    });
    mod.link_libc = true;
    mod.addImport("c", t_tool.mod);
    linkEngineDeps(b, mod, deps, true, false, false, false);
    const exe = b.addExecutable(.{ .name = "rabook_imagepack", .root_module = mod });
    b.installArtifact(exe);

    const host_fd_mod = b.createModule(.{
        .root_source_file = b.path("src/ra8_fmt_host_fd.zig"),
        .target = target,
        .optimize = optimize,
        .sanitize_c = .off,
    });
    host_fd_mod.link_libc = true;
    host_fd_mod.addImport("c", t_tool.mod);
    const host_fd_obj = b.addObject(.{ .name = "ra8_fmt_host_fd", .root_module = host_fd_mod });

    // ---- unit targets (the C-era add_test set) ----
    const Unit = struct {
        name: []const u8,
        files: []const []const u8 = &.{},
        jof_c_file: ?[]const u8 = null,
        webp: bool,
        with_support_inc: bool = false,
        with_jof_internal: bool = false,
        extra_defs: []const []const u8 = &.{},
        no_malloc_miniz: bool = false,
        stb_image: bool = false,
        rabook: bool = false,
    };

    const support_inc = "../../tests/support/inc";
    const units = [_]Unit{
        .{
            .name = "test_jof_audit_portable",
            .jof_c_file = "test_jof_audit.c",
            .webp = true,
            .with_support_inc = true,
        },
        .{
            .name = "test_jof_portable",
            .jof_c_file = "test_jof.c",
            .webp = true,
            .with_support_inc = true,
            .no_malloc_miniz = true,
        },
        .{
            .name = "test_jof_edges_portable",
            .jof_c_file = "test_jof_edges.c",
            .webp = true,
            .with_support_inc = true,
            .no_malloc_miniz = true,
        },
        .{
            .name = "test_jof_png_hostile_portable",
            .jof_c_file = "test_jof_png_hostile.c",
            .webp = true,
            .with_support_inc = true,
            .with_jof_internal = true,
            .no_malloc_miniz = true,
        },
        .{
            .name = "test_jof_probe_dims_portable",
            .jof_c_file = "test_jof_probe_dims.c",
            .webp = true,
            .with_support_inc = true,
            .no_malloc_miniz = true,
        },
        .{
            .name = "test_jof_produce_portable",
            .jof_c_file = "test_jof_produce.c",
            .webp = true,
            .with_support_inc = true,
            .no_malloc_miniz = true,
            .stb_image = true,
        },
        .{
            .name = "test_jof_produce_guards_portable",
            .jof_c_file = "test_jof_produce_guards.c",
            .webp = true,
            .with_support_inc = true,
            .with_jof_internal = true,
            .no_malloc_miniz = true,
        },
        .{
            .name = "test_jof_produce_reject_portable",
            .jof_c_file = "test_jof_produce_reject.c",
            .webp = true,
            .with_support_inc = true,
            .no_malloc_miniz = true,
        },
        .{
            .name = "test_jof_produce_webp_portable",
            .jof_c_file = "test_jof_produce_webp.c",
            .webp = true,
            .with_support_inc = true,
            .no_malloc_miniz = true,
        },
    };

    const ZigUnit = struct {
        name: []const u8,
        root_source_file: []const u8,
        header_source: []const u8,
        with_host_fd: bool = false,
        webp: bool,
        with_support_inc: bool = false,
        rabook: bool = false,
        is_exe: bool = false,
        posix_2008: bool = false,
        with_test_png: bool = false,
        with_miniz_macros: bool = false,
    };

    const zig_units = [_]ZigUnit{
        .{
            .name = "test_ra8_fmt_stream_inspect",
            .root_source_file = "tests/ra8_fmt_stream_inspect_test.zig",
            .header_source =
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include <string.h>
            \\#include "ra8_attributes.h"
            \\#include "ra8_fmt_stream.h"
            \\
            ,
            .webp = true,
        },
        .{
            .name = "test_ra8_fmt_host_fd",
            .root_source_file = "tests/ra8_fmt_host_fd_test.zig",
            .header_source =
            \\#include <fcntl.h>
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include <stdlib.h>
            \\#include <string.h>
            \\#include <sys/stat.h>
            \\#include <unistd.h>
            \\#include "ra8_attributes.h"
            \\#include "ra8_fmt_host_fd_internal.h"
            \\
            ,
            .with_host_fd = true,
            .webp = false,
            .posix_2008 = true,
        },
        .{
            .name = "test_ra8_fmt_stream_convert",
            .root_source_file = "tests/ra8_fmt_stream_convert_test.zig",
            .header_source =
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include <string.h>
            \\#include "ra8_attributes.h"
            \\#include "ra8_fmt_host_fd_internal.h"
            \\#include "ra8_fmt_stream.h"
            \\
            ,
            .with_host_fd = true,
            .webp = true,
            .with_test_png = true,
        },
        .{
            .name = "test_ra8_fmt_stream_verify",
            .root_source_file = "tests/ra8_fmt_stream_verify_test.zig",
            .header_source =
            \\#include <fcntl.h>
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include <string.h>
            \\#include <unistd.h>
            \\#include "ra8_attributes.h"
            \\#include "ra8_fmt_stream.h"
            \\#include "ra8_log.h"
            \\
            ,
            .webp = true,
            .with_test_png = true,
        },
        .{
            .name = "test_ra8_fmt_stream_rabook",
            .root_source_file = "tests/ra8_fmt_stream_rabook_test.zig",
            .header_source =
            \\#include <fcntl.h>
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include <stdio.h>
            \\#include <string.h>
            \\#include <unistd.h>
            \\#include "ra8_attributes.h"
            \\#include "ra8_compress.h"
            \\#include "ra8_err.h"
            \\#include "ra8_fmt_stream.h"
            \\#include "ra8_log.h"
            \\#include "ra8_rabook_container.h"
            \\#include "rabook_compile.h"
            \\#include "rabook_compile_test_fixture.h"
            \\
            ,
            .webp = true,
            .with_support_inc = true,
            .rabook = true,
            .is_exe = true,
            .with_miniz_macros = true,
        },
    };

    const test_step = b.step("test", "Run the rabook_imagepack unit tests");
    {
        const zig_test_mod = b.createModule(.{
            .root_source_file = b.path("tests/rabook_imagepack_test.zig"),
            .target = target,
            .optimize = optimize,
        });
        const zig_tests = b.addTest(.{ .root_module = zig_test_mod });
        const run_zig_tests = b.addRunArtifact(zig_tests);
        run_zig_tests.setCwd(b.path("."));
        ra8_build.configureHostTestRun(b, test_step, zig_tests, run_zig_tests);
        test_step.dependOn(&run_zig_tests.step);
    }

    var rabook_fixture_exe: ?*std.Build.Step.Compile = null;
    for (units) |unit| {
        const tmod = b.createModule(.{ .target = target, .optimize = optimize });
        tmod.link_libc = true;
        linkEngineDeps(b, tmod, deps, unit.webp, unit.no_malloc_miniz, unit.stb_image, unit.rabook);
        if (unit.with_support_inc) tmod.addIncludePath(b.path(support_inc));
        if (unit.with_jof_internal) tmod.addIncludePath(deps.jof_c_tests);

        var unit_flags: std.ArrayList([]const u8) = .empty;
        unit_flags.appendSlice(b.allocator, &first_party_flags) catch @panic("oom");
        unit_flags.appendSlice(b.allocator, unit.extra_defs) catch @panic("oom");
        if (unit.files.len > 0) addC(b, tmod, ".", unit.files, unit_flags.items);
        if (unit.jof_c_file) |c_file| {
            tmod.addCSourceFile(.{
                .file = deps.jof_c_tests.path(b, c_file),
                .flags = unit_flags.items,
            });
        }
        const test_exe = b.addExecutable(.{ .name = unit.name, .root_module = tmod });
        b.installArtifact(test_exe);
        const run_test = b.addRunArtifact(test_exe);
        run_test.setCwd(b.path("."));
        test_step.dependOn(&run_test.step);
    }

    const wf_zig = b.addWriteFiles();
    for (zig_units) |zunit| {
        const hdr = wf_zig.add(b.fmt("{s}_c.h", .{zunit.name}), zunit.header_source);
        const t: Translator = .init(b.dependency("translate_c", .{}), .{
            .c_source_file = hdr,
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .default_init = true,
        });
        t.defineCMacro("RA8_OFF_TARGET", "1");
        t.defineCMacro("static_assert", "_Static_assert");
        t.defineCMacro("alignas", "_Alignas");
        t.defineCMacro("alignof", "_Alignof");
        t.defineCMacro("nullptr", "((void*)0)");
        if (zunit.posix_2008) t.defineCMacro("_POSIX_C_SOURCE", "200809L");
        if (zunit.with_test_png) {
            t.defineCMacro("RA8_FMT_TEST_PNG", "\"../../tests/fixtures/rabook_fixed_layout/OEBPS/images/page1.png\"");
        }
        if (zunit.with_miniz_macros) {
            t.defineCMacro("MINIZ_NO_ARCHIVE_APIS", "1");
            t.defineCMacro("MINIZ_NO_MALLOC", "1");
            t.defineCMacro("MINIZ_NO_STDIO", "1");
            t.defineCMacro("MINIZ_NO_TIME", "1");
        }
        addEngineTranslatorIncludes(b, t, deps, false, zunit.rabook);
        if (zunit.with_support_inc) t.addIncludePath(b.path(support_inc));

        const tmod = b.createModule(.{
            .root_source_file = b.path(zunit.root_source_file),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        tmod.addImport("c", t.mod);
        linkEngineDeps(b, tmod, deps, zunit.webp, false, false, zunit.rabook);
        if (zunit.with_support_inc) tmod.addIncludePath(b.path(support_inc));
        if (zunit.with_host_fd) tmod.addObject(host_fd_obj);

        const artifact = if (zunit.is_exe)
            b.addExecutable(.{ .name = zunit.name, .root_module = tmod })
        else
            b.addTest(.{ .name = zunit.name, .root_module = tmod });
        if (std.mem.eql(u8, zunit.name, "test_ra8_fmt_stream_rabook")) {
            rabook_fixture_exe = artifact;
        }
        b.installArtifact(artifact);
        const run_z = b.addRunArtifact(artifact);
        run_z.setCwd(b.path("."));
        if (!zunit.is_exe) {
            ra8_build.configureHostTestRun(b, test_step, artifact, run_z);
        }
        test_step.dependOn(&run_z.step);
    }

    // ---- the four C-era integration scripts, driven against the built exes ----
    const integration_step = b.step("integration", "Run the rabook_imagepack integration suites");
    {
        const cmd = b.addSystemCommand(&.{ "sh", "tests/rabook_inspect_integration.sh" });
        cmd.setCwd(b.path("."));
        cmd.addArtifactArg(exe);
        cmd.addArtifactArg(rabook_fixture_exe.?);
        integration_step.dependOn(&cmd.step);
    }
    {
        const cmd = b.addSystemCommand(&.{ "sh", "tests/convert_integration.sh" });
        cmd.setCwd(b.path("."));
        cmd.addArtifactArg(exe);
        cmd.addArg("../..");
        integration_step.dependOn(&cmd.step);
    }
    {
        const cmd = b.addSystemCommand(&.{ "sh", "tests/verify_integration.sh" });
        cmd.setCwd(b.path("."));
        cmd.addArtifactArg(exe);
        cmd.addArg("../..");
        integration_step.dependOn(&cmd.step);
    }
    {
        const cmd = b.addSystemCommand(&.{ "sh", "tests/check_production_surface.sh" });
        cmd.setCwd(b.path("."));
        cmd.addArg(".");
        cmd.addArtifactArg(exe);
        integration_step.dependOn(&cmd.step);
    }
}
