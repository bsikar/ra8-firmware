//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! tools/cache_bench -- host build of the eviction benchmark and the
//! block/frame-size sweep. The sweep drives the REAL ra8_vmem/ra8_vsource
//! page cache and the REAL book_chunked RBKC reader.
//!
//!   zig build --prefix build
//!   ./build/bin/cache_bench --sweep-block
//!
//! RA8FW-999: built through the Zig graph like every other host tool; the
//! C-era CMake build compiled the same source set with the same warning bar
//! (miniz, SOUP, kept its -fno-strict-aliasing optimizer contract, which
//! guards against strict-aliasing miscompilation of its inflate at -O2).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

fn linkBackendLibs(
    mod: *std.Build.Module,
    mem_lib: *std.Build.Step.Compile,
    book_lib: *std.Build.Step.Compile,
    miniz_lib: *std.Build.Step.Compile,
) void {
    mod.link_libc = true;
    mod.linkLibrary(mem_lib);
    mod.linkLibrary(book_lib);
    mod.linkLibrary(miniz_lib);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    // The benchmark measures, so the default build optimizes like the C-era
    // tool build did (-O2); an explicit -Doptimize still wins.
    const optimize = b.standardOptimizeOption(.{ .preferred_optimize_mode = .ReleaseFast });

    const core_include_dir = b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).artifact("ra8_core").getEmittedIncludeTree();
    const mem_dep = b.dependency("ra8_mem", .{ .target = target, .optimize = optimize });
    const mem_lib = mem_dep.artifact("ra8_mem");
    const book_lib = b.dependency("ra8_book", .{ .target = target, .optimize = optimize }).artifact("ra8_book");
    const miniz_lib = b.dependency("compress", .{ .target = target, .optimize = optimize }).artifact("miniz");

    const cb_hdr = b.addWriteFiles().add("cache_bench_c.h",
        \\#include <errno.h>
        \\#include <fcntl.h>
        \\#include <limits.h>
        \\#include <stdarg.h>
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include <sys/stat.h>
        \\#include <sys/types.h>
        \\#include <time.h>
        \\#include <unistd.h>
        \\#include "book_chunked.h"
        \\#include "miniz.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_vmem.h"
        \\#include "ra8_vsource.h"
        \\
    );
    const cb_translator: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = cb_hdr,
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .default_init = true,
    });
    cb_translator.defineCMacro("static_assert", "_Static_assert");
    cb_translator.defineCMacro("alignas", "_Alignas");
    cb_translator.defineCMacro("alignof", "_Alignof");
    cb_translator.defineCMacro("nullptr", "((void*)0)");
    cb_translator.defineCMacro("MINIZ_NO_ARCHIVE_APIS", "1");
    cb_translator.defineCMacro("MINIZ_NO_MALLOC", "1");
    cb_translator.defineCMacro("MINIZ_NO_STDIO", "1");
    cb_translator.defineCMacro("MINIZ_NO_TIME", "1");
    cb_translator.addIncludePath(core_include_dir);
    cb_translator.addIncludePath(mem_lib.getEmittedIncludeTree());
    cb_translator.addIncludePath(book_lib.getEmittedIncludeTree());
    cb_translator.addIncludePath(miniz_lib.getEmittedIncludeTree());

    // Pure-Zig engine object exposing all C ABI symbols declared in inc/*.h
    // (excludes cache_bench_report.zig, which defines main).
    const internal_types_mod = b.createModule(.{
        .root_source_file = b.path("src/internal_types.zig"),
        .target = target,
        .optimize = optimize,
    });
    internal_types_mod.addImport("c", cb_translator.mod);

    const engine_mod = b.createModule(.{
        .root_source_file = b.path("src/cache_bench.zig"),
        .target = target,
        .optimize = optimize,
    });
    engine_mod.addImport("c", cb_translator.mod);
    engine_mod.addImport("internal_types", internal_types_mod);
    linkBackendLibs(engine_mod, mem_lib, book_lib, miniz_lib);
    const engine_obj = b.addObject(.{
        .name = "cache_bench_engine",
        .root_module = engine_mod,
    });

    const mod = b.createModule(.{
        .root_source_file = b.path("src/cache_bench_report.zig"),
        .target = target,
        .optimize = optimize,
    });
    mod.addImport("c", cb_translator.mod);
    mod.addImport("internal_types", internal_types_mod);
    mod.addObject(engine_obj);
    linkBackendLibs(mod, mem_lib, book_lib, miniz_lib);
    const exe = b.addExecutable(.{ .name = "cache_bench", .root_module = mod });

    b.installArtifact(exe);

    const tmod = b.createModule(.{
        .root_source_file = b.path("tests/cache_bench_contract_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    tmod.addImport("c", cb_translator.mod);
    tmod.addImport("internal_types", internal_types_mod);
    tmod.addObject(engine_obj);
    linkBackendLibs(tmod, mem_lib, book_lib, miniz_lib);
    const contract_tests = b.addTest(.{ .name = "test_cache_bench", .root_module = tmod });
    const run_test = b.addRunArtifact(contract_tests);
    const test_step = b.step("test", "Run the cache_bench contract tests");
    ra8_build.configureHostTestRun(b, test_step, contract_tests, run_test);
    test_step.dependOn(&run_test.step);

    const test_options = b.addOptions();
    test_options.addOptionPath("tool_exe", exe.getEmittedBin());
    const ztest_mod = b.createModule(.{
        .root_source_file = b.path("tests/cache_bench_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    ztest_mod.addOptions("tool_options", test_options);
    const ztest = b.addTest(.{ .root_module = ztest_mod });
    const run_ztest = b.addRunArtifact(ztest);
    ra8_build.configureHostTestRun(b, test_step, ztest, run_ztest);
    test_step.dependOn(&run_ztest.step);
}
