//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_fs`'s Zig half (RA8FW-724).
//!
//! ra8_fs is mid-port: the library lock is Zig, the rest of src/ is still C,
//! globbed into every app that names `ra8_fs` in LIBS. sources.cmake links this
//! archive beside that C because build.zig exists, so a unit joins the link by
//! moving here and deleting its .c. The headers in inc/ are unchanged.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

/// The headers fs_c.zig exposes, translated once so every Zig unit shares
/// their exact layouts. The build writes the include list, so no C is added.
const fs_header =
    \\#include <stdbool.h>
    \\#include "ra8_fs_fat_internal.h"
    \\#include "ra8_fs_meta.h"
    \\#include "ra8_fs_check.h"
    \\#include "ra8_fs_fat_check_internal.h"
    \\
;

fn translateHeaders(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    core_include_dir: std.Build.LazyPath,
) *std.Build.Module {
    const header = b.addWriteFiles().add("fs_c.h", fs_header);
    const translator: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = header,
        .target = target,
        .optimize = optimize,
        .link_libc = false,
    });
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignas", "_Alignas");
    translator.addIncludePath(b.path("inc"));
    translator.addIncludePath(b.path("src"));
    translator.addIncludePath(core_include_dir);
    return translator.mod;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    // No unwind tables in a freestanding archive, as in ra8_hal's (RA8FW-571).
    const unwind: ?std.lang.UnwindTables = if (target.result.os.tag == .freestanding) .none else null;

    _ = b.addModule("ra8_fs", .{
        .root_source_file = b.path("src/ra8_fs.zig"),
    });

    const core_dep = b.dependency("ra8_core", .{ .target = target, .optimize = optimize });
    const core_lib = core_dep.artifact("ra8_core");

    const root = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .unwind_tables = unwind,
    });
    root.addImport("fs_h", translateHeaders(b, target, optimize, core_lib.getEmittedIncludeTree()));
    const library = b.addLibrary(.{ .name = "ra8_fs", .linkage = .static, .root_module = root });
    library.link_function_sections = true;
    library.link_data_sections = true;
    library.bundle_compiler_rt = false;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig ra8_fs tests");
    const roots = [_][]const u8{
        "tests/lock_abi_test.zig",
        "tests/exfat_label_abi_test.zig",
        "tests/attr_abi_test.zig",
        "tests/utime_abi_test.zig",
        "tests/space_abi_test.zig",
        "tests/gpt_abi_test.zig",
        "tests/lfn_abi_test.zig",
        "tests/lfn_find_abi_test.zig",
        "tests/utf_abi_test.zig",
        "tests/upcase_abi_test.zig",
        "tests/exfat_openw_abi_test.zig",
        "tests/free_chain_abi_test.zig",
        "tests/exfat_read_abi_test.zig",
        "tests/alloc_abi_test.zig",
        "tests/dirmk_abi_test.zig",
        "tests/exfat_write_abi_test.zig",
        "tests/exfat_stream_abi_test.zig",
        "tests/exfat_fmt_abi_test.zig",
        "tests/exfat_mutate_abi_test.zig",
        "tests/exfat_dir_abi_test.zig",
        "tests/fat_dir_abi_test.zig",
        "tests/fat_state_abi_test.zig",
        "tests/fat_mount_abi_test.zig",
        "tests/fat_bytes_abi_test.zig",
        "tests/fat_fileio_abi_test.zig",
        "tests/stat_abi_test.zig",
        "tests/file_abi_test.zig",
        "tests/resolve_abi_test.zig",
        "tests/label_abi_test.zig",
        "tests/fat_core_abi_test.zig",
        "tests/fat_entry_abi_test.zig",
        "tests/dir_run_abi_test.zig",
        "tests/dir_erase_abi_test.zig",
        "tests/dir_write_abi_test.zig",
        "tests/prim_abi_test.zig",
        "tests/time_abi_test.zig",
        "tests/fmt_abi_test.zig",
        "tests/check_abi_test.zig",
    };
    for (roots) |path| {
        const test_module = b.createModule(.{
            .root_source_file = b.path(path),
            .target = target,
            .optimize = optimize,
        });
        test_module.addImport("ra8_fs", root);
        const tests = b.addTest(.{ .root_module = test_module });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }
}
