// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! LibFuzzer smoke/regression harnesses (`tests/fuzz/`) and host performance
//! benchmarks (`tests/bench/`) wired into `tests/build.zig` (RA8FW-1486).

const std = @import("std");
const fs_glob = @import("fs_glob.zig");
const paths = @import("paths.zig");
const special = @import("special_tests.zig");

pub const FuzzTarget = struct {
    name: []const u8,
    src: []const u8,
    needs_mmap: bool = false,
    is_c6link: bool = false,
};

pub const fuzz_targets = [_]FuzzTarget{
    .{ .name = "fuzz_ra8_jpeg_sw", .src = "fuzz/src/fuzz_ra8_jpeg_sw.c" },
    .{ .name = "fuzz_ra8_jpeg_sw_block", .src = "fuzz/src/fuzz_ra8_jpeg_sw_block.c" },
    .{ .name = "fuzz_epub", .src = "../apps/shared_libs/epub/tests/src/fuzz_epub.c" },
    .{ .name = "fuzz_ra8_modem_at", .src = "fuzz/src/fuzz_ra8_modem_at.c" },
    .{ .name = "fuzz_ra8_usb_pal", .src = "fuzz/src/fuzz_ra8_usb_pal.c", .needs_mmap = true },
    .{ .name = "fuzz_ra8_tls", .src = "fuzz/src/fuzz_ra8_tls.c" },
    .{ .name = "fuzz_ra8_canfd", .src = "fuzz/src/fuzz_ra8_canfd.c", .needs_mmap = true },
    .{ .name = "fuzz_ra8_etha", .src = "fuzz/src/fuzz_ra8_etha.c" },
    .{ .name = "fuzz_ra8_fs_fat", .src = "fuzz/src/fuzz_ra8_fs_fat.c" },
    .{ .name = "fuzz_ra8_stb_image", .src = "fuzz/src/fuzz_ra8_stb_image.c" },
    .{ .name = "fuzz_reflow_xml", .src = "../apps/shared_libs/reflow/tests/src/fuzz_reflow_xml.c" },
    .{ .name = "fuzz_ra8_stbtt", .src = "fuzz/src/fuzz_ra8_stbtt.c" },
    .{ .name = "fuzz_ra8_rar", .src = "fuzz/src/fuzz_ra8_rar.c" },
    .{ .name = "fuzz_ra8_webp", .src = "fuzz/src/fuzz_ra8_webp.c" },
    .{ .name = "fuzz_jof", .src = "../apps/shared_libs/jof/tests/src/fuzz_jof.c" },
    .{ .name = "fuzz_jof_produce", .src = "../apps/shared_libs/jof/tests/src/fuzz_jof_produce.c" },
    .{ .name = "fuzz_unarch_xz", .src = "../apps/shared_libs/unarch/tests/src/fuzz_unarch_xz.c" },
    .{ .name = "fuzz_unarch_tar", .src = "../apps/shared_libs/unarch/tests/src/fuzz_unarch_tar.c" },
    .{ .name = "fuzz_unarch_gzip", .src = "../apps/shared_libs/unarch/tests/src/fuzz_unarch_gzip.c" },
    .{ .name = "fuzz_ra8_decomp_limits", .src = "fuzz/src/fuzz_ra8_decomp_limits.c" },
    .{ .name = "fuzz_ra8_c6link_rpc", .src = "fuzz/src/fuzz_ra8_c6link_rpc.c", .is_c6link = true },
};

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
    var count: usize = 0;
    const fuzz_flags = &paths.special_test_c_flags;

    for (fuzz_targets) |t| {
        const want_suite = special.matchesAnySuite(ctx, t.name, &.{"fuzz"});
        if (!want_suite and !force_all_fuzz) continue;

        const mod = b.createModule(.{
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        paths.addCommonIncludes(b, mod, ctx.bundle.esp_hosted);
        mod.addIncludePath(b.path("fuzz/inc"));

        if (t.is_c6link) {
            mod.addIncludePath(b.path("../libs/ra8_c6link/inc"));
            mod.addIncludePath(b.path("../libs/ra8_c6link/src"));
            mod.addIncludePath(ctx.bundle.protobuf_c.path("."));
            const c6_files = fs_glob.globBySuffix(b, "../libs/ra8_c6link/src", ".c", false, &.{});
            if (c6_files.len > 0) {
                mod.addCSourceFiles(.{
                    .root = b.path("../libs/ra8_c6link/src"),
                    .files = c6_files,
                    .flags = fuzz_flags,
                });
            }
        }

        mod.addCSourceFiles(.{
            .root = b.path("."),
            .files = &.{
                t.src,
                "fuzz/src/fuzz_log_sink.c",
                "fuzz/src/fuzz_smoke_driver.c",
            },
            .flags = fuzz_flags,
        });

        const exe = b.addExecutable(.{
            .name = t.name,
            .root_module = mod,
        });
        if (t.needs_mmap) {
            ctx.bundle.attach(exe, ctx.target);
        } else {
            exe.root_module.linkLibrary(ctx.bundle.lib);
            ctx.bundle.zig_archives.linkAll(exe.root_module);
            exe.root_module.linkSystemLibrary("m", .{});
        }
        if (t.is_c6link) {
            exe.root_module.linkLibrary(ctx.bundle.zig_archives.c6link_soup);
        }

        const run = b.addRunArtifact(exe);
        const corpus_dir = b.fmt("fuzz/corpus/{s}", .{t.name});
        const corpus_files = fs_glob.globBySuffix(b, corpus_dir, "", false, &.{});
        for (corpus_files) |fname| {
            run.addFileArg(b.path(b.fmt("{s}/{s}", .{ corpus_dir, fname })));
        }
        run.expectExitCode(0);

        fuzz_step.dependOn(&run.step);
        if (want_suite) {
            ctx.build_step.dependOn(&exe.step);
            ctx.run_step.dependOn(&run.step);
            special.recordTest(b, ctx.manifest, "fuzz", t.name);
            count += 1;
        }
    }

    return count;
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
