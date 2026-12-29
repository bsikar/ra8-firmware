//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Workspace package definitions for NPU, font/image/archive codecs, and
//! `font_to_c`. Package tests delegate to each package's own `build.zig`.

const std = @import("std");
const ws = @import("workspace.zig");

const Import = std.Build.Module.Import;

pub const specs: []const ws.Spec = &.{
    .{ .name = "fw_npu", .root = "libs/core/fw_npu", .build_fn = buildFwNpu },
    .{ .name = "fw_ttf", .root = "libs/codecs/fw_ttf", .build_fn = buildFwTtf },
    .{ .name = "fw_imgdec", .root = "libs/codecs/fw_imgdec", .build_fn = buildFwImgdec },
    .{ .name = "fw_deflate", .root = "libs/codecs/fw_deflate", .build_fn = buildFwDeflate },
    .{ .name = "fw_unarch", .root = "libs/codecs/fw_unarch", .build_fn = buildFwUnarch },
    .{ .name = "fw_compress", .root = "libs/codecs/fw_compress", .build_fn = buildFwCompress },
    .{ .name = "fw_webp", .root = "libs/codecs/fw_webp", .build_fn = buildFwWebp },
    .{ .name = "fw_xz", .root = "libs/codecs/fw_xz", .build_fn = buildFwXz },
    .{ .name = "font_to_c", .root = "tools/font_to_c", .build_fn = buildFontToC },
};

fn buildFwNpu(pb: *ws.PkgBuilder) void {
    const vela_mod = pb.addModule("npu_vela", .{
        .root_source_file = pb.path("src/vela.zig"),
    });
    const pkg_mod = pb.addModule("fw_npu", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{
            .{ .name = "npu_vela", .module = vela_mod },
        },
    });
    const abi_mod = pb.mod("src/fw_npu.zig", &.{.{ .name = "fw_npu", .module = pkg_mod }}, true);
    _ = pb.staticLib("fw_npu", abi_mod, .{});
}

fn buildFwTtf(pb: *ws.PkgBuilder) void {
    _ = pb.addModule("fw_ttf", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const root_mod = pb.mod("src/root.zig", &.{}, true);
    _ = pb.staticLib("fw_ttf", root_mod, .{ .sections = true });
    _ = pb.staticLib("fw_ttf_font_api", root_mod, .{ .sections = true });
    _ = pb.staticLib("fw_ttf_arena_api", root_mod, .{ .sections = true });
}

fn buildFwImgdec(pb: *ws.PkgBuilder) void {
    const mem_mod = pb.depMod("fw_mem", "fw_mem");
    _ = pb.addModule("codec", .{
        .root_source_file = pb.path("src/codec/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    _ = pb.addModule("fw_imgdec", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "fw_mem", .module = mem_mod }},
    });
    const lib_mod = pb.mod("src/root.zig", &.{.{ .name = "fw_mem", .module = mem_mod }}, true);
    _ = pb.staticLib("fw_imgdec", lib_mod, .{});
}

fn buildFwDeflate(pb: *ws.PkgBuilder) void {
    _ = pb.addModule("fw_deflate", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const root_mod = pb.mod("src/root.zig", &.{}, true);
    _ = pb.staticLib("fw_deflate", root_mod, .{});
    _ = pb.staticLib("fw_deflate_core_api", root_mod, .{ .sections = true });
    _ = pb.staticLib("fw_deflate_archive_api", root_mod, .{ .sections = true });
}

fn buildFwUnarch(pb: *ws.PkgBuilder) void {
    const core_mod = pb.depMod("fw_core", "fw_core");
    const imgdec_mod = pb.depMod("fw_imgdec", "fw_imgdec");
    const deflate_mod = pb.depMod("fw_deflate", "fw_deflate");
    const fw_xz_mod = pb.b.createModule(.{
        .root_source_file = pb.b.path("libs/codecs/fw_xz/src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const unarch_imps = [_]Import{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "fw_imgdec", .module = imgdec_mod },
        .{ .name = "fw_deflate", .module = deflate_mod },
        .{ .name = "fw_xz", .module = fw_xz_mod },
    };
    _ = pb.addModule("fw_unarch", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &unarch_imps,
    });
    _ = pb.staticLib("unarch_io", pb.mod("src/unarch_io.zig", &.{}, true), .{});
    _ = pb.staticLib("unarch_tar", pb.mod("src/unarch_tar.zig", &unarch_imps, true), .{});
    _ = pb.staticLib("unarch_gzip", pb.mod("src/unarch_gzip.zig", &unarch_imps, true), .{});
    _ = pb.staticLib("unarch_xz", pb.mod("src/unarch_xz.zig", &unarch_imps, true), .{});
    _ = pb.staticLib("unarch_xz_pool", pb.mod("src/unarch_xz_pool.zig", &unarch_imps, null), .{ .pic = false });
}

fn buildFwCompress(pb: *ws.PkgBuilder) void {
    const def_mod = pb.depMod("fw_deflate", "fw_deflate");
    _ = pb.staticLib("miniz", def_mod, .{ .sections = true });
    _ = pb.staticLib("miniz_archive", def_mod, .{ .sections = true });
    _ = pb.staticLib("miniz_host", def_mod, .{ .sections = true });
    _ = pb.addModule("fw_compress", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "fw_deflate", .module = def_mod }},
    });
    _ = pb.staticLib("fw_compress", pb.mod("src/fw_compress.zig", &.{.{ .name = "fw_deflate", .module = def_mod }}, true), .{});
}

fn buildFwWebp(pb: *ws.PkgBuilder) void {
    _ = pb.addModule("core", .{
        .root_source_file = pb.path("src/core/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const imgdec_mod = pb.depMod("fw_imgdec", "fw_imgdec");
    const core_mod = pb.depMod("fw_core", "fw_core");
    _ = pb.addModule("fw_webp", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_imgdec", .module = imgdec_mod },
        },
    });
    const lib_mod = pb.mod("src/root.zig", &.{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "fw_imgdec", .module = imgdec_mod },
    }, true);
    _ = pb.staticLib("fw_webp", lib_mod, .{});
}

fn buildFontToC(pb: *ws.PkgBuilder) void {
    const exe = pb.b.addExecutable(.{
        .name = "font_to_c",
        .root_module = pb.mod("src/main.zig", &.{}, null),
    });
    pb.exportArtifact("font_to_c", exe);
}

fn buildFwXz(pb: *ws.PkgBuilder) void {
    _ = pb.addModule("fw_xz", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
}
