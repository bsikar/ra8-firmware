// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig native fuzzing suite registry and build wiring (RA8FW-1709..1717).
//!
//! Single source of truth for all fuzz suites under `tests/fuzz/tests/`:
//!   - 14 CoreHal-linked facade/peripheral fuzz suites (`fuzz_ra8_*`)
//!   - 15 native pure-Zig module fuzz suites covering `fw_tls`, `ra8_tcpip`,
//!     `ra8_usb_core`, `ra8_ble_host`, `fw_deflate`, `fw_xz`, `fw_webp`,
//!     `fw_imgdec`, `fw_ttf`, `fw_reflow`, `fw_epub`, `ra8_wear_level`, `fw_fs`,
//!     `ra8_c6proto`, and `fw_npu`
//!
//! Running `zig build test -Dsuite=fuzz` replays every committed seed corpus
//! and deterministic mutation suite. Passing `--fuzz` (or `--fuzz=10K`) drives
//! Zig's native in-process coverage-guided fuzzer (`std.testing.fuzz`).

const std = @import("std");
const repo = @import("repo.zig");
const workspace = @import("../../build/workspace/all.zig");
const special_tests = @import("special_tests.zig");

const FuzzKind = enum {
    core_hal_api,
    fw_tls_native,
    ra8_tcpip_native,
    ra8_usb_core_native,
    ra8_ble_host_native,
    fw_deflate_native,
    fw_xz_native,
    fw_webp_core_native,
    fw_imgdec_codec_native,
    fw_ttf_native,
    ra8_wear_level_native,
    fw_fs_native,
    ra8_c6proto_native,
    fw_npu_native,
};

const FuzzTestSpec = struct {
    name: []const u8,
    root_source: []const u8,
    kind: FuzzKind = .core_hal_api,
};

pub const fuzz_specs = [_]FuzzTestSpec{
    // Legacy HAL / peripheral / C-ABI facade suites (all pure-Zig harnesses)
    .{ .name = "fuzz_ra8_jpeg_sw", .root_source = "fuzz/tests/fuzz_ra8_jpeg_sw.zig" },
    .{ .name = "fuzz_ra8_jpeg_sw_block", .root_source = "fuzz/tests/fuzz_ra8_jpeg_sw_block.zig" },
    .{ .name = "fuzz_ra8_modem_at", .root_source = "fuzz/tests/fuzz_ra8_modem_at.zig" },
    .{ .name = "fuzz_ra8_usb_pal", .root_source = "fuzz/tests/fuzz_ra8_usb_pal.zig" },
    .{ .name = "fuzz_ra8_tls", .root_source = "fuzz/tests/fuzz_ra8_tls.zig" },
    .{ .name = "fuzz_ra8_canfd", .root_source = "fuzz/tests/fuzz_ra8_canfd.zig" },
    .{ .name = "fuzz_ra8_etha", .root_source = "fuzz/tests/fuzz_ra8_etha.zig" },
    .{ .name = "fuzz_ra8_fs_fat", .root_source = "fuzz/tests/fuzz_ra8_fs_fat.zig" },
    .{ .name = "fuzz_ra8_stb_image", .root_source = "fuzz/tests/fuzz_ra8_stb_image.zig", .kind = .fw_imgdec_codec_native },
    .{ .name = "fuzz_ra8_stbtt", .root_source = "fuzz/tests/fuzz_ra8_stbtt.zig", .kind = .fw_ttf_native },
    .{ .name = "fuzz_ra8_webp", .root_source = "fuzz/tests/fuzz_ra8_webp.zig", .kind = .fw_webp_core_native },
    .{ .name = "fuzz_ra8_decomp_limits", .root_source = "fuzz/tests/fuzz_ra8_decomp_limits.zig" },
    .{ .name = "fuzz_ra8_c6link_rpc", .root_source = "fuzz/tests/fuzz_ra8_c6link_rpc.zig" },
    // Native pure-Zig library parser suites (RA8FW-1711..1716)
    .{ .name = "fuzz_fw_tls", .root_source = "fuzz/tests/fuzz_fw_tls.zig", .kind = .fw_tls_native },
    .{ .name = "fuzz_ra8_tcpip", .root_source = "fuzz/tests/fuzz_ra8_tcpip.zig", .kind = .ra8_tcpip_native },
    .{ .name = "fuzz_ra8_usb_core", .root_source = "fuzz/tests/fuzz_ra8_usb_core.zig", .kind = .ra8_usb_core_native },
    .{ .name = "fuzz_ra8_ble_host", .root_source = "fuzz/tests/fuzz_ra8_ble_host.zig", .kind = .ra8_ble_host_native },
    .{ .name = "fuzz_fw_deflate", .root_source = "fuzz/tests/fuzz_fw_deflate.zig", .kind = .fw_deflate_native },
    .{ .name = "fuzz_fw_xz", .root_source = "fuzz/tests/fuzz_fw_xz.zig", .kind = .fw_xz_native },
    .{ .name = "fuzz_fw_webp_core", .root_source = "fuzz/tests/fuzz_fw_webp_core.zig", .kind = .fw_webp_core_native },
    .{ .name = "fuzz_fw_imgdec_codec", .root_source = "fuzz/tests/fuzz_fw_imgdec_codec.zig", .kind = .fw_imgdec_codec_native },
    .{ .name = "fuzz_fw_ttf", .root_source = "fuzz/tests/fuzz_fw_ttf.zig", .kind = .fw_ttf_native },
    .{ .name = "fuzz_ra8_wear_level", .root_source = "fuzz/tests/fuzz_ra8_wear_level.zig", .kind = .ra8_wear_level_native },
    .{ .name = "fuzz_fw_fs", .root_source = "fuzz/tests/fuzz_fw_fs.zig", .kind = .fw_fs_native },
    .{ .name = "fuzz_ra8_c6proto", .root_source = "fuzz/tests/fuzz_ra8_c6proto.zig", .kind = .ra8_c6proto_native },
    .{ .name = "fuzz_fw_npu", .root_source = "fuzz/tests/fuzz_fw_npu.zig", .kind = .fw_npu_native },
};

const SharedMods = struct {
    ra8_regs: *std.Build.Module,
    fuzz_bench_api: *std.Build.Module,
    fuzz_corpus: *std.Build.Module,
};

fn buildSharedMods(b: *std.Build, ctx: special_tests.SpecialContext) SharedMods {
    const ra8_regs_mod = ctx.bundle.zig_archives.ra8_regs_mod;
    const host_common_api_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/host_common_api.zig"),
        .target = ctx.target,
        .optimize = ctx.host_optimize,
    });
    host_common_api_mod.addImport("fw_core", ctx.bundle.zig_archives.fw_core_mod);
    host_common_api_mod.addImport("ra8_regs", ra8_regs_mod);

    const fuzz_bench_api_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/fuzz_bench_api.zig"),
        .target = ctx.target,
        .optimize = ctx.host_optimize,
        .link_libc = true,
    });
    fuzz_bench_api_mod.addImport("host_common_api", host_common_api_mod);
    fuzz_bench_api_mod.addImport("ra8_usb_pal", ctx.bundle.zig_archives.ra8_usb_pal_mod);
    fuzz_bench_api_mod.addImport("fw_jpeg", ctx.bundle.zig_archives.fw_jpeg_mod);
    fuzz_bench_api_mod.addImport("fw_gfx", ctx.bundle.zig_archives.fw_gfx_mod);
    fuzz_bench_api_mod.addImport("fw_modem_at", workspace.dependency(b, "fw_modem_at", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_modem_at"));
    fuzz_bench_api_mod.addImport("fw_tls", workspace.dependency(b, "fw_tls", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_tls"));
    fuzz_bench_api_mod.addImport("fw_c6link", workspace.dependency(b, "fw_c6link", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_c6link"));

    const fuzz_corpus_mod = b.createModule(.{
        .root_source_file = repo.path(b, "fuzz/corpus_seeds.zig"),
        .target = ctx.target,
        .optimize = ctx.host_optimize,
    });

    return .{
        .ra8_regs = ra8_regs_mod,
        .fuzz_bench_api = fuzz_bench_api_mod,
        .fuzz_corpus = fuzz_corpus_mod,
    };
}

fn attachNativeImports(
    b: *std.Build,
    ctx: special_tests.SpecialContext,
    shared: SharedMods,
    spec: FuzzTestSpec,
    test_mod: *std.Build.Module,
) bool {
    test_mod.addImport("fuzz_corpus", shared.fuzz_corpus);
    return switch (spec.kind) {
        .core_hal_api => unreachable,
        .fw_tls_native => blk: {
            test_mod.addImport("fw_tls", workspace.dependency(b, "fw_tls", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_tls"));
            break :blk false;
        },
        .ra8_tcpip_native => blk: {
            test_mod.addImport("ra8_tcpip", workspace.dependency(b, "ra8_tcpip", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("ra8_tcpip"));
            break :blk false;
        },
        .ra8_usb_core_native => blk: {
            test_mod.addImport("ra8_usb_core", b.createModule(.{
                .root_source_file = repo.path(b, "../libs/drivers/ra8_usb_core/src/root.zig"),
                .target = ctx.target,
                .optimize = ctx.host_optimize,
            }));
            break :blk false;
        },
        .ra8_ble_host_native => blk: {
            test_mod.addImport("ra8_ble_host", ctx.bundle.zig_archives.ra8_ble_host_dep.module("ra8_ble_host"));
            break :blk false;
        },
        .fw_deflate_native => blk: {
            test_mod.addImport("fw_deflate", ctx.bundle.zig_archives.fw_deflate_mod);
            break :blk false;
        },
        .fw_xz_native => blk: {
            test_mod.addImport("fw_xz", b.createModule(.{
                .root_source_file = repo.path(b, "../libs/codecs/fw_xz/src/root.zig"),
                .target = ctx.target,
                .optimize = ctx.host_optimize,
            }));
            break :blk false;
        },
        .fw_webp_core_native => blk: {
            test_mod.addImport("fw_webp_core", b.createModule(.{
                .root_source_file = repo.path(b, "../libs/codecs/fw_webp/src/core/root.zig"),
                .target = ctx.target,
                .optimize = ctx.host_optimize,
            }));
            break :blk false;
        },
        .fw_imgdec_codec_native => blk: {
            test_mod.addImport("fw_imgdec_codec", b.createModule(.{
                .root_source_file = repo.path(b, "../libs/codecs/fw_imgdec/src/codec/root.zig"),
                .target = ctx.target,
                .optimize = ctx.host_optimize,
            }));
            break :blk false;
        },
        .fw_ttf_native => blk: {
            test_mod.addImport("fw_ttf", workspace.dependency(b, "fw_ttf", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_ttf"));
            if (std.mem.eql(u8, spec.name, "fuzz_ra8_stbtt")) {
                test_mod.addAnonymousImport("crash_glyf_oob", .{
                    .root_source_file = repo.path(b, "fuzz/corpus/fuzz_ra8_stbtt/crash-3c1c53513113a34cbe60414887e1632540bade93"),
                });
                test_mod.addAnonymousImport("crash_arena_null", .{
                    .root_source_file = repo.path(b, "fuzz/corpus/fuzz_ra8_stbtt/crash-88158f714d4c18ef9f1740da25c4e8413512ae3d"),
                });
            }
            break :blk false;
        },
        .ra8_wear_level_native => blk: {
            test_mod.addImport("ra8_wear_level", workspace.dependency(b, "ra8_wear_level", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("ra8_wear_level"));
            break :blk false;
        },
        .fw_fs_native => blk: {
            test_mod.addImport("fw_fs", ctx.bundle.zig_archives.fw_fs_mod);
            break :blk true;
        },
        .ra8_c6proto_native => blk: {
            test_mod.addImport("ra8_c6proto", ctx.bundle.c6proto.module("ra8_c6proto"));
            break :blk false;
        },
        .fw_npu_native => blk: {
            test_mod.addImport("fw_npu", workspace.dependency(b, "fw_npu", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_npu"));
            break :blk false;
        },
    };
}

fn wireOneSpec(
    b: *std.Build,
    ctx: special_tests.SpecialContext,
    shared: SharedMods,
    spec: FuzzTestSpec,
) void {
    const needs_core_hal = if (spec.kind == .core_hal_api) true else blk: {
        const tm = b.createModule(.{
            .root_source_file = repo.path(b, spec.root_source),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        const attach_hal = attachNativeImports(b, ctx, shared, spec, tm);
        const exe = b.addTest(.{
            .name = spec.name,
            .root_module = tm,
            .use_llvm = true,
            .use_lld = true,
        });
        if (attach_hal) ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special_tests.recordTest(b, ctx.manifest, "fuzz", spec.name);
        break :blk false;
    };
    if (!needs_core_hal) return;

    const test_mod = b.createModule(.{
        .root_source_file = repo.path(b, spec.root_source),
        .target = ctx.target,
        .optimize = ctx.host_optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    test_mod.addImport("fuzz_bench_api", shared.fuzz_bench_api);
    test_mod.addImport("ra8_regs", shared.ra8_regs);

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
}

pub fn wireFuzzSuites(b: *std.Build, ctx: special_tests.SpecialContext) usize {
    var wanted_any = false;
    for (fuzz_specs) |spec| {
        if (special_tests.matchesAnySuite(ctx, spec.name, &.{"fuzz"})) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const shared = buildSharedMods(b, ctx);
    var count: usize = 0;

    for (fuzz_specs) |spec| {
        if (!special_tests.matchesAnySuite(ctx, spec.name, &.{"fuzz"})) {
            continue;
        }
        wireOneSpec(b, ctx, shared, spec);
        count += 1;
    }

    if (special_tests.matchesAnySuite(ctx, "fuzz_corpus_integrity", &.{"fuzz"})) {
        const exe = b.addTest(.{
            .name = "fuzz_corpus_integrity",
            .root_module = shared.fuzz_corpus,
            .use_llvm = true,
            .use_lld = true,
        });
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special_tests.recordTest(b, ctx.manifest, "fuzz", "fuzz_corpus_integrity");
        count += 1;
    }

    return count;
}

test "fuzz_specs names are unique and point to tests/fuzz/tests" {
    for (fuzz_specs, 0..) |spec, i| {
        try std.testing.expect(std.mem.startsWith(u8, spec.name, "fuzz_"));
        try std.testing.expect(std.mem.startsWith(u8, spec.root_source, "fuzz/tests/"));
        try std.testing.expect(std.mem.endsWith(u8, spec.root_source, ".zig") and !std.mem.endsWith(u8, spec.root_source, "_test.zig"));
        for (fuzz_specs[i + 1 ..]) |other| {
            try std.testing.expect(!std.mem.eql(u8, spec.name, other.name));
        }
    }
}
