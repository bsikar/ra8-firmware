// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `storage` test suites ported from C (`RA8FW-1567`, part 1).

const std = @import("std");
const Translator = @import("translate_c").Translator;
const paths = @import("paths.zig");
const special = @import("special_tests.zig");

pub const SuiteSpec = struct {
    name: []const u8,
    root_source: []const u8,
    headers: []const u8,
    extra_include_dirs: []const []const u8 = &.{},
};

const specs = [_]SuiteSpec{
    .{
        .name = "test_ra8_fs",
        .root_source = "storage/tests/ra8_fs_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdlib.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_4kn",
        .root_source = "storage/tests/ra8_fs_4kn_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_check.h"
        \\#include "ra8_fs_meta.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_alloc_cov",
        .root_source = "storage/tests/ra8_fs_alloc_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdlib.h>
        \\#include "fs_fat_dir_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_alloc_perf",
        .root_source = "storage/tests/ra8_fs_alloc_perf_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdlib.h>
        \\#include "fs_fat_dir_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_alloc_state",
        .root_source = "storage/tests/ra8_fs_alloc_state_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_fat_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_attr",
        .root_source = "storage/tests/ra8_fs_attr_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_fs_meta.h"
        \\#include "test_ra8_fs_format_fixture.h"
        \\
        ,
        .extra_include_dirs = &.{"storage/inc"},
    },
    .{
        .name = "test_ra8_fs_check",
        .root_source = "storage/tests/ra8_fs_check_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_fs_fat_internal.h"
        \\#include "test_ra8_fs_check_util.h"
        \\
        ,
        .extra_include_dirs = &.{"storage/inc"},
    },
    .{
        .name = "test_ra8_fs_check_bounds",
        .root_source = "storage/tests/ra8_fs_check_bounds_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "test_ra8_fs_check_util.h"
        \\
        ,
        .extra_include_dirs = &.{"storage/inc"},
    },
    .{
        .name = "test_ra8_fs_check_mcdc",
        .root_source = "storage/tests/ra8_fs_check_mcdc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "test_ra8_fs_check_util.h"
        \\
        ,
        .extra_include_dirs = &.{"storage/inc"},
    },
    .{
        .name = "test_ra8_fs_exfat_blockdev_cov",
        .root_source = "storage/tests/ra8_fs_exfat_blockdev_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fs_fat_exfat_mutate_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_fat_internal.h"
        \\#include "ra8_fs_meta.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_exfat_dir_growth",
        .root_source = "storage/tests/ra8_fs_exfat_dir_growth_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fs_exfat_dir_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_exfat_dirs",
        .root_source = "storage/tests/ra8_fs_exfat_dirs_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fs_exfat_dir_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_exfat_dirs_cov",
        .root_source = "storage/tests/ra8_fs_exfat_dirs_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fs_exfat_dir_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_exfat_large_file",
        .root_source = "storage/tests/ra8_fs_exfat_large_file_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fs_sparse_backend_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_meta.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_exfat_rename_long",
        .root_source = "storage/tests/ra8_fs_exfat_rename_long_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include "fs_fat_exfat_mutate_test_util.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_exfat_stream",
        .root_source = "storage/tests/ra8_fs_exfat_stream_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fs_exfat_stream_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_exfat_stream_chain",
        .root_source = "storage/tests/ra8_fs_exfat_stream_chain_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fs_exfat_stream_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_exfat_stream_cov",
        .root_source = "storage/tests/ra8_fs_exfat_stream_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fs_exfat_stream_fault_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_exfat_stream_vdl",
        .root_source = "storage/tests/ra8_fs_exfat_stream_vdl_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fs_exfat_stream_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_meta.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_exfat_truncate",
        .root_source = "storage/tests/ra8_fs_exfat_truncate_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fs_exfat_stream_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_meta.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_exfat_write_file",
        .root_source = "storage/tests/ra8_fs_exfat_write_file_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fs_fat_exfat_mutate_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_fat",
        .root_source = "storage/tests/ra8_fs_fat_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_fat_dir_list_cov",
        .root_source = "storage/tests/ra8_fs_fat_dir_list_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fs_fat_dir_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_fat_dir_mutate_cov",
        .root_source = "storage/tests/ra8_fs_fat_dir_mutate_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fs_fat_dir_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_fat_exfat_mutate_cov",
        .root_source = "storage/tests/ra8_fs_fat_exfat_mutate_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fs_fat_exfat_mutate_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_fat_exfat_read_cov",
        .root_source = "storage/tests/ra8_fs_fat_exfat_read_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_fat_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_fat_exfat_write_bmp_cov",
        .root_source = "storage/tests/ra8_fs_fat_exfat_write_bmp_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fs_fat_exfat_write_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_fat_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_fat_exfat_write_dir_cov",
        .root_source = "storage/tests/ra8_fs_fat_exfat_write_dir_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fs_fat_exfat_write_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_fat_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_fat_file_err_cov",
        .root_source = "storage/tests/ra8_fs_fat_file_err_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fs_fat_file_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_fat_file_open_cov",
        .root_source = "storage/tests/ra8_fs_fat_file_open_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fs_fat_file_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
};

fn translateHeaders(
    b: *std.Build,
    ctx: special.SpecialContext,
    translate_c_dep: *std.Build.Dependency,
    spec: SuiteSpec,
    prefix: []const u8,
    idx: usize,
) *std.Build.Module {
    const wf = b.addWriteFiles();
    const hdr_file = wf.add(b.fmt("{s}_{d}_c_api.h", .{ prefix, idx }), spec.headers);
    const translator: Translator = .init(translate_c_dep, .{
        .c_source_file = hdr_file,
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = false,
        .default_init = true,
    });
    translator.defineCMacro("RA8_OFF_TARGET", "1");
    translator.defineCMacro("UNIT_TEST", "1");
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignas", "_Alignas");
    translator.defineCMacro("alignof", "_Alignof");
    translator.defineCMacro("nullptr", "((void*)0)");
    translator.addIncludePath(b.path("storage/inc"));
    for (spec.extra_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    for (paths.test_shared_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    for (paths.common_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    return translator.mod;
}

pub fn wireSpecList(
    b: *std.Build,
    ctx: special.SpecialContext,
    list: []const SuiteSpec,
    prefix: []const u8,
) usize {
    var wanted_any = false;
    for (list) |spec| {
        if (special.matchesAnySuite(ctx, spec.name, &.{"storage"})) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const translate_c_dep = b.dependency("translate_c", .{});
    var count: usize = 0;

    for (list, 0..) |spec, idx| {
        if (!special.matchesAnySuite(ctx, spec.name, &.{"storage"})) continue;

        const test_mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        test_mod.addImport("c", translateHeaders(b, ctx, translate_c_dep, spec, prefix, idx));
        test_mod.addImport("ra8_fs", ctx.bundle.zig_archives.ra8_fs.root_module);
        test_mod.addImport("ra8_io", ctx.bundle.zig_archives.ra8_io.root_module);

        const exe = b.addTest(.{
            .name = spec.name,
            .root_module = test_mod,
            .use_llvm = true,
            .use_lld = true,
        });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, "storage", spec.name);
        count += 1;
    }
    return count;
}

pub fn wireStorageSuites(b: *std.Build, ctx: special.SpecialContext) usize {
    return wireSpecList(b, ctx, &specs, "stor1");
}
