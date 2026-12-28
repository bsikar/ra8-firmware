// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Fuzz harness delegator and native Zig microbenchmark targets (`bench_ra8_*`).
//!
//! All registered pure-Zig fuzz suites live as native Zig `b.addTest` artifacts in `fuzz_tests.zig`
//! (run via `zig build test -Dsuite=fuzz` or `zig build fuzz`). The benchmarks
//! compile `bench/src/*.zig` directly against `CoreHalBundle` and
//! `fuzz_bench_api.zig`.

const std = @import("std");
const repo = @import("repo.zig");
const workspace = @import("../../build/workspace/all.zig");
const special = @import("special_tests.zig");

pub const bench_targets = [_]struct {
    name: []const u8,
    src: []const u8,
}{
    .{ .name = "bench_ra8_crc", .src = "bench/src/bench_ra8_crc.zig" },
    .{ .name = "bench_ra8_jpeg_sw", .src = "bench/src/bench_ra8_jpeg_sw.zig" },
    .{ .name = "bench_ra8_gfx_text", .src = "bench/src/bench_ra8_gfx_text.zig" },
};

fn createFuzzBenchCompatModule(
    b: *std.Build,
    ctx: special.SpecialContext,
) *std.Build.Module {
    const ra8_regs_mod = ctx.bundle.zig_archives.ra8_regs_mod;
    const host_common_api_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/host_common_api.zig"),
        .target = ctx.target,
        .optimize = ctx.host_optimize,
    });
    host_common_api_mod.addImport("fw_core", ctx.bundle.zig_archives.fw_core_mod);
    host_common_api_mod.addImport("ra8_regs", ra8_regs_mod);

    const compat_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/fuzz_bench_api.zig"),
        .target = ctx.target,
        .optimize = ctx.host_optimize,
        .link_libc = true,
    });
    compat_mod.addImport("host_common_api", host_common_api_mod);
    compat_mod.addImport("ra8_usb_pal", ctx.bundle.zig_archives.ra8_usb_pal_mod);
    compat_mod.addImport("fw_jpeg", ctx.bundle.zig_archives.fw_jpeg_mod);
    compat_mod.addImport("fw_gfx", ctx.bundle.zig_archives.fw_gfx_mod);
    compat_mod.addImport("fw_modem_at", workspace.dependency(b, "fw_modem_at", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_modem_at"));
    compat_mod.addImport("fw_tls", workspace.dependency(b, "fw_tls", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_tls"));
    compat_mod.addImport("fw_c6link", workspace.dependency(b, "fw_c6link", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_c6link"));
    return compat_mod;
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
        const compat_mod = createFuzzBenchCompatModule(b, ctx);
        const mod = b.createModule(.{
            .root_source_file = repo.path(b, "bench/tests/ra8_bench_output.zig"),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("fuzz_bench_api", compat_mod);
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
    const compat_mod = createFuzzBenchCompatModule(b, ctx);
    for (bench_targets) |bt| {
        const mod = b.createModule(.{
            .root_source_file = repo.path(b, bt.src),
            .target = ctx.target,
            .optimize = .ReleaseFast,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("fuzz_bench_api", compat_mod);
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
