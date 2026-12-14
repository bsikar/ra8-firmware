// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! LibFuzzer step forwarding and pure-Zig host performance benchmarks +
//! benchmark output test (`tests/bench/`) wired into `tests/build.zig`.

const std = @import("std");
const Translator = @import("translate_c").Translator;
const paths = @import("paths.zig");
const special = @import("special_tests.zig");

pub const bench_targets = [_]struct {
    name: []const u8,
    src: []const u8,
    headers: []const u8,
}{
    .{
        .name = "bench_ra8_crc",
        .src = "bench/src/bench_ra8_crc.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include <unistd.h>
        \\#include "ra8_bench.h"
        \\#include "ra8_crc.h"
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "bench_ra8_jpeg_sw",
        .src = "bench/src/bench_ra8_jpeg_sw.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include <unistd.h>
        \\#include "ra8_bench.h"
        \\#include "ra8_err.h"
        \\#include "ra8_jpeg_sw.h"
        \\
        ,
    },
    .{
        .name = "bench_ra8_gfx_text",
        .src = "bench/src/bench_ra8_gfx_text.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include <unistd.h>
        \\#include "ra8_bench.h"
        \\#include "ra8_err.h"
        \\#include "ra8_gfx.h"
        \\
        ,
    },
};

fn addBenchTranslator(
    b: *std.Build,
    ctx: special.SpecialContext,
    name: []const u8,
    headers: []const u8,
) *std.Build.Module {
    const wf = b.addWriteFiles();
    const hdr_file = wf.add(b.fmt("{s}_c_api.h", .{name}), headers);
    const translator: Translator = .init(b.dependency("translate_c", .{}), .{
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
    translator.addIncludePath(b.path("bench/inc"));
    for (paths.test_shared_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    for (paths.common_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    return translator.mod;
}

pub fn wireFuzz(
    b: *std.Build,
    ctx: special.SpecialContext,
    fuzz_step: *std.Build.Step,
    force_all_fuzz: bool,
) usize {
    _ = ctx;
    if (force_all_fuzz) {
        const run = b.addSystemCommand(&.{ b.graph.zig_exe, "build", "test", "-Dsuite=fuzz" });
        fuzz_step.dependOn(&run.step);
    }
    return 0;
}

pub fn wireBenchTests(b: *std.Build, ctx: special.SpecialContext) usize {
    var count: usize = 0;
    if (special.matchesAnySuite(ctx, "test_ra8_bench_output", &.{"bench"})) {
        const c_mod = addBenchTranslator(
            b,
            ctx,
            "test_ra8_bench_output",
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdbool.h>
            \\#include <stdint.h>
            \\#include "ra8_attributes.h"
            \\#include "ra8_bench.h"
            \\
            ,
        );
        const mod = b.createModule(.{
            .root_source_file = b.path("bench/tests/ra8_bench_output_test.zig"),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("c", c_mod);
        const exe = b.addTest(.{ .name = "test_ra8_bench_output", .root_module = mod, .use_llvm = true, .use_lld = true });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, "bench", "test_ra8_bench_output");
        count += 1;
    }
    return count;
}

pub fn wireBench(
    b: *std.Build,
    ctx: special.SpecialContext,
    bench_step: *std.Build.Step,
) void {
    const want_bench_build = std.mem.eql(u8, ctx.suite, "bench");
    for (bench_targets) |bt| {
        const c_mod = addBenchTranslator(b, ctx, bt.name, bt.headers);
        const mod = b.createModule(.{
            .root_source_file = b.path(bt.src),
            .target = ctx.target,
            .optimize = .ReleaseFast,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("c", c_mod);
        const exe = b.addExecutable(.{
            .name = bt.name,
            .root_module = mod,
            .use_llvm = true,
            .use_lld = true,
        });
        ctx.bundle.attach(exe, ctx.target);
        const run = b.addRunArtifact(exe);
        run.expectExitCode(0);
        bench_step.dependOn(&run.step);
        if (want_bench_build) {
            ctx.build_step.dependOn(&exe.step);
        }
    }
}
