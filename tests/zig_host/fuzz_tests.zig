// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig fuzz test suites ported from `tests/fuzz/src/*.c`.
//!
//! Each suite runs as a `b.addTest(...)` artifact linked against `CoreHalBundle`
//! (`ra8_fake_mmap.o`, `libra8_core_hal.a`, and all migrated Zig archives) with
//! pure-Zig C-ABI bindings from `fuzz_bench_test_compat.zig`. Running
//! `zig build test -Dsuite=fuzz` executes all corpus regression tests; passing
//! `--fuzz` runs Zig's fuzzer.

const std = @import("std");
const special_tests = @import("special_tests.zig");

const FuzzTestSpec = struct {
    name: []const u8,
    root_source: []const u8,
};

const fuzz_specs = [_]FuzzTestSpec{
    .{ .name = "fuzz_ra8_jpeg_sw", .root_source = "fuzz/tests/fuzz_ra8_jpeg_sw_test.zig" },
    .{ .name = "fuzz_ra8_jpeg_sw_block", .root_source = "fuzz/tests/fuzz_ra8_jpeg_sw_block_test.zig" },
    .{ .name = "fuzz_ra8_modem_at", .root_source = "fuzz/tests/fuzz_ra8_modem_at_test.zig" },
    .{ .name = "fuzz_ra8_usb_pal", .root_source = "fuzz/tests/fuzz_ra8_usb_pal_test.zig" },
    .{ .name = "fuzz_ra8_tls", .root_source = "fuzz/tests/fuzz_ra8_tls_test.zig" },
    .{ .name = "fuzz_ra8_canfd", .root_source = "fuzz/tests/fuzz_ra8_canfd_test.zig" },
    .{ .name = "fuzz_ra8_etha", .root_source = "fuzz/tests/fuzz_ra8_etha_test.zig" },
    .{ .name = "fuzz_ra8_fs_fat", .root_source = "fuzz/tests/fuzz_ra8_fs_fat_test.zig" },
    .{ .name = "fuzz_ra8_stb_image", .root_source = "fuzz/tests/fuzz_ra8_stb_image_test.zig" },
    .{ .name = "fuzz_ra8_stbtt", .root_source = "fuzz/tests/fuzz_ra8_stbtt_test.zig" },
    .{ .name = "fuzz_ra8_rar", .root_source = "fuzz/tests/fuzz_ra8_rar_test.zig" },
    .{ .name = "fuzz_ra8_webp", .root_source = "fuzz/tests/fuzz_ra8_webp_test.zig" },
    .{ .name = "fuzz_ra8_decomp_limits", .root_source = "fuzz/tests/fuzz_ra8_decomp_limits_test.zig" },
    .{ .name = "fuzz_ra8_c6link_rpc", .root_source = "fuzz/tests/fuzz_ra8_c6link_rpc_test.zig" },
};

pub fn wireFuzzSuites(b: *std.Build, ctx: special_tests.SpecialContext) usize {
    var wanted_any = false;
    for (fuzz_specs) |spec| {
        if (special_tests.matchesAnySuite(ctx, spec.name, &.{"fuzz"})) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const soc_ra8_mod = b.dependency("soc_ra8", .{}).module("soc_ra8");
    const ui_common_compat_mod = b.createModule(.{
        .root_source_file = b.path("support/zig/ui_common_compat.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    ui_common_compat_mod.addImport("fw_core", ctx.bundle.zig_archives.fw_core_mod);
    ui_common_compat_mod.addImport("soc_ra8", soc_ra8_mod);

    const fuzz_bench_compat_mod = b.createModule(.{
        .root_source_file = b.path("support/zig/fuzz_bench_test_compat.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = true,
    });
    fuzz_bench_compat_mod.addImport("ui_common_compat", ui_common_compat_mod);

    var count: usize = 0;

    for (fuzz_specs) |spec| {
        if (!special_tests.matchesAnySuite(ctx, spec.name, &.{"fuzz"})) {
            continue;
        }
        const test_mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        test_mod.addImport("fuzz_bench_test_compat", fuzz_bench_compat_mod);
        test_mod.addImport("soc_ra8", soc_ra8_mod);
        if (std.mem.eql(u8, spec.name, "fuzz_ra8_stbtt")) {
            test_mod.addAnonymousImport("crash_glyf_oob", .{
                .root_source_file = b.path("fuzz/corpus/fuzz_ra8_stbtt/crash-3c1c53513113a34cbe60414887e1632540bade93"),
            });
            test_mod.addAnonymousImport("crash_arena_null", .{
                .root_source_file = b.path("fuzz/corpus/fuzz_ra8_stbtt/crash-88158f714d4c18ef9f1740da25c4e8413512ae3d"),
            });
        }

        const exe = b.addTest(.{
            .name = spec.name,
            .root_module = test_mod,
            .use_llvm = true,
            .use_lld = true,
        });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special_tests.recordTest(b, ctx.manifest, "fuzz", spec.name);
        count += 1;
    }

    return count;
}
