// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! LibFuzzer step forwarding and host performance benchmarks (`tests/bench/`)
//! wired into `tests/build.zig` (RA8FW-1486).
//!
//! All 21 libFuzzer smoke/regression harnesses were migrated from C to Zig
//! (`fuzz_tests.zig` and `shared_libs_*_tests.zig` under `-Dsuite=fuzz`).

const std = @import("std");
const paths = @import("paths.zig");
const special = @import("special_tests.zig");

pub const bench_targets = [_]struct { name: []const u8, src: []const u8 }{
    .{ .name = "bench_ra8_crc", .src = "bench/src/bench_ra8_crc.c" },
    .{ .name = "bench_ra8_jpeg_sw", .src = "bench/src/bench_ra8_jpeg_sw.c" },
    .{ .name = "bench_ra8_gfx_text", .src = "bench/src/bench_ra8_gfx_text.c" },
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

pub fn wireBench(
    b: *std.Build,
    ctx: special.SpecialContext,
    bench_step: *std.Build.Step,
) void {
    const bench_flags = &[_][]const u8{
        "-std=gnu23",
        "-DRA8_OFF_TARGET",
        "-DNDEBUG",
        "-O2",
        "-Wall",
        "-Wextra",
    };

    const want_bench_build = std.mem.eql(u8, ctx.suite, "bench");
    for (bench_targets) |bt| {
        const mod = b.createModule(.{
            .target = ctx.target,
            .optimize = .ReleaseFast,
            .link_libc = true,
            .sanitize_c = .off,
        });
        paths.addCommonIncludes(b, mod, ctx.bundle.esp_hosted);
        mod.addIncludePath(b.path("bench/inc"));
        mod.addCSourceFile(.{
            .file = b.path(bt.src),
            .flags = bench_flags,
        });
        const exe = b.addExecutable(.{
            .name = bt.name,
            .root_module = mod,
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
