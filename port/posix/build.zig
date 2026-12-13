//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `port/posix` (`ra8_posix`): confined POSIX filesystem,
//! raw-descriptor byte stream backend, and host runtime composition.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

fn translatePosixHeaders(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    posix_test: bool,
    inc_trees: []const std.Build.LazyPath,
) *std.Build.Module {
    const header = b.addWriteFiles().add("ra8_posix_c.h",
        \\#define RA8_OFF_TARGET 1
        \\#include <errno.h>
        \\#include <fcntl.h>
        \\#include <limits.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include <sys/stat.h>
        \\#include <sys/statvfs.h>
        \\#include <sys/types.h>
        \\#include <time.h>
        \\#include <unistd.h>
        \\#ifdef __linux__
        \\#include <sys/syscall.h>
        \\#endif
        \\#include "fw_if_fs_backend.h"
        \\#include "ra8_io_stream_backend.h"
        \\#include "fw_if_fs_posix.h"
        \\#include "fw_if_fs_posix_internal.h"
        \\#include "fw_if_fs_posix_contracts_internal.h"
        \\#include "fw_if_fs_posix_stream_contracts_internal.h"
        \\#include "ra8_io_stream_posix.h"
        \\#include "ra8_io_stream_posix_internal.h"
        \\#include "ra8_host.h"
        \\
    );
    const translator: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = header,
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("RA8_OFF_TARGET", "1");
    if (target.result.os.tag == .linux) {
        translator.defineCMacro("_GNU_SOURCE", "1");
    } else if (target.result.os.tag.isDarwin()) {
        translator.defineCMacro("_DARWIN_C_SOURCE", "1");
    }
    if (posix_test) {
        translator.defineCMacro("RA8_POSIX_TEST", "1");
    }
    translator.addIncludePath(b.path("inc"));
    translator.addIncludePath(b.path("src"));
    for (inc_trees) |inc| {
        translator.addIncludePath(inc);
    }
    return translator.mod;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const posix_test = b.option(bool, "posix_test", "Enable raw POSIX white-box directory-reader seam") orelse false;

    const options = b.addOptions();
    options.addOption(bool, "posix_test", posix_test);
    const options_mod = options.createModule();

    const if_lib = b.dependency("ra8_if", .{ .target = target, .optimize = optimize }).artifact("if");
    const io_lib = b.dependency("ra8_io", .{ .target = target, .optimize = optimize }).artifact("ra8_io");
    const mem_lib = b.dependency("ra8_mem", .{ .target = target, .optimize = optimize }).artifact("ra8_mem");
    const core_lib = b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).artifact("ra8_core");

    const inc_trees = [_]std.Build.LazyPath{
        if_lib.getEmittedIncludeTree(),
        io_lib.getEmittedIncludeTree(),
        mem_lib.getEmittedIncludeTree(),
        core_lib.getEmittedIncludeTree(),
    };
    const c_mod = translatePosixHeaders(b, target, optimize, posix_test, &inc_trees);

    const root_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const library = b.addLibrary(.{
        .name = "ra8_posix",
        .linkage = .static,
        .root_module = root_mod,
    });
    library.bundle_compiler_rt = false;
    library.link_function_sections = true;
    library.link_data_sections = true;
    library.installHeadersDirectory(b.path("inc"), "", .{});

    const units = [_]struct { name: []const u8, path: []const u8 }{
        .{ .name = "ra8_posix_io_stream", .path = "src/io_stream_posix.zig" },
        .{ .name = "ra8_posix_fs", .path = "src/fs_posix_entry.zig" },
        .{ .name = "ra8_posix_host", .path = "src/host.zig" },
    };
    for (units) |unit| {
        const mod = b.createModule(.{
            .root_source_file = b.path(unit.path),
            .target = target,
            .optimize = optimize,
            .pic = true,
            .link_libc = true,
        });
        mod.addImport("c", c_mod);
        mod.addImport("build_options", options_mod);
        const object = b.addObject(.{
            .name = unit.name,
            .root_module = mod,
        });
        object.bundle_compiler_rt = false;
        object.link_function_sections = true;
        object.link_data_sections = true;
        library.root_module.addObject(object);
    }
    b.installArtifact(library);

    const test_mod = b.createModule(.{
        .root_source_file = b.path("tests/posix_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    test_mod.addImport("c", c_mod);
    test_mod.addImport("build_options", options_mod);
    const posix_tests = b.addTest(.{ .root_module = test_mod });
    test_mod.linkLibrary(library);
    test_mod.linkLibrary(if_lib);
    test_mod.linkLibrary(mem_lib);
    test_mod.linkLibrary(core_lib);

    const run_tests = b.addRunArtifact(posix_tests);
    const test_step = b.step("test", "Run Zig port/posix tests");
    test_step.dependOn(&run_tests.step);
}
