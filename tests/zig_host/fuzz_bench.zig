// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host fuzzing smoke runners and microbenchmark targets.
//!
//! Wires pure-Zig bench targets directly onto `bench_output`, `fw_core`,
//! `ra8_hal`, `fw_gfx`, and `fw_jpeg`.

const std = @import("std");
const repo = @import("repo.zig");
const special = @import("special_tests.zig");

pub const bench_targets = [_]struct {
    name: []const u8,
    src: []const u8,
}{
    .{ .name = "bench_ra8_crc", .src = "bench/src/bench_ra8_crc.zig" },
    .{ .name = "bench_ra8_jpeg_sw", .src = "bench/src/bench_ra8_jpeg_sw.zig" },
    .{ .name = "bench_ra8_gfx_text", .src = "bench/src/bench_ra8_gfx_text.zig" },
};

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
        const bench_output_mod = b.createModule(.{
            .root_source_file = repo.path(b, "bench/src/bench_output.zig"),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
        });
        const mod = b.createModule(.{
            .root_source_file = repo.path(b, "bench/tests/ra8_bench_output.zig"),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("bench_output", bench_output_mod);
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
    const bench_output_mod = b.createModule(.{
        .root_source_file = repo.path(b, "bench/src/bench_output.zig"),
        .target = ctx.target,
        .optimize = .ReleaseFast,
    });
    for (bench_targets) |bt| {
        const mod = b.createModule(.{
            .root_source_file = repo.path(b, bt.src),
            .target = ctx.target,
            .optimize = .ReleaseFast,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("bench_output", bench_output_mod);
        mod.addImport("fw_gfx", ctx.bundle.zig_archives.fw_gfx_mod);
        mod.addImport("fw_jpeg", ctx.bundle.zig_archives.fw_jpeg_mod);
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
