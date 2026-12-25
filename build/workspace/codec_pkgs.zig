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
    .{ .name = "font_to_c", .root = "tools/font_to_c", .build_fn = buildFontToC },
};

fn buildFwNpu(pb: *ws.PkgBuilder) void {
    const pkg_mod = pb.addModule("fw_npu", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const abi_mod = pb.mod("src/fw_npu.zig", &.{.{ .name = "fw_npu", .module = pkg_mod }}, true);
    _ = pb.staticLib("fw_npu", abi_mod, .{});
}

fn buildFwTtf(pb: *ws.PkgBuilder) void {
    const ttf_mod = pb.addModule("fw_ttf", .{ .root_source_file = pb.path("src/root.zig") });
    _ = pb.staticLib("fw_ttf", pb.mod("src/root.zig", &.{}, true), .{ .sections = true });
    for ([_]struct { name: []const u8, arena: bool }{
        .{ .name = "fw_ttf_font_api", .arena = false },
        .{ .name = "fw_ttf_arena_api", .arena = true },
    }) |cs| {
        const opts = pb.b.addOptions();
        opts.addOption(bool, "use_arena", cs.arena);
        const cmod = pb.addModule(cs.name, .{
            .root_source_file = pb.path("src/font_api.zig"),
            .target = pb.target,
            .optimize = pb.optimize,
            .pic = true,
            .imports = &.{.{ .name = "fw_ttf", .module = ttf_mod }},
        });
        cmod.addOptions("font_api_options", opts);
        if (!cs.arena and !pb.isFreestanding()) cmod.link_libc = true;
        _ = pb.staticLib(cs.name, cmod, .{ .sections = true });
    }
}

fn buildFwImgdec(pb: *ws.PkgBuilder) void {
    const mem_mod = pb.depMod("fw_mem", "fw_mem");
    _ = pb.addModule("stbtt_guard", .{ .root_source_file = pb.path("src/ra8_stbtt_guard.zig") });
    const codec_mod = pb.addModule("codec", .{
        .root_source_file = pb.path("src/codec/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const abi_mod = pb.mod("src/imgdec_codec.zig", &.{.{ .name = "codec", .module = codec_mod }}, true);
    const abi_obj = pb.b.addObject(.{ .name = "fw_imgdec_codec_abi", .root_module = abi_mod });
    _ = pb.addModule("fw_imgdec", .{
        .root_source_file = pb.path("src/fw_imgdec.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "fw_mem", .module = mem_mod }},
    });
    const lib_mod = pb.mod("src/imgdec.zig", &.{.{ .name = "fw_mem", .module = mem_mod }}, true);
    lib_mod.addObject(abi_obj);
    _ = pb.staticLib("fw_imgdec", lib_mod, .{});
}

fn buildFwDeflate(pb: *ws.PkgBuilder) void {
    const def_mod = pb.addModule("fw_deflate", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    _ = pb.staticLib("fw_deflate", pb.mod("src/root.zig", &.{}, true), .{});
    for ([_]struct { name: []const u8, mod_name: []const u8, root: []const u8 }{
        .{ .name = "fw_deflate_core_api", .mod_name = "deflate_api", .root = "src/deflate_api.zig" },
        .{ .name = "fw_deflate_archive_api", .mod_name = "archive_api", .root = "src/archive_api.zig" },
    }) |cs| {
        const cmod = pb.addModule(cs.mod_name, .{
            .root_source_file = pb.path(cs.root),
            .target = pb.target,
            .optimize = pb.optimize,
            .pic = true,
            .imports = &.{.{ .name = "fw_deflate", .module = def_mod }},
        });
        if (!pb.isFreestanding()) cmod.link_libc = true;
        _ = pb.staticLib(cs.name, cmod, .{ .sections = true });
    }
}

fn buildFwUnarch(pb: *ws.PkgBuilder) void {
    const core_mod = pb.depMod("fw_core", "fw_core");
    const imgdec_mod = pb.depMod("fw_imgdec", "fw_imgdec");
    _ = pb.addModule("fw_unarch", .{
        .root_source_file = pb.path("src/unarch.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
    });
    _ = pb.staticLib("unarch_io", pb.mod("src/unarch_io.zig", &.{}, true), .{});
    _ = pb.staticLib("unarch_tar", pb.mod("src/unarch_tar.zig", &.{.{ .name = "fw_core", .module = core_mod }}, true), .{});
    _ = pb.staticLib("unarch_gzip", pb.mod("src/unarch_gzip.zig", &.{.{ .name = "fw_core", .module = core_mod }}, true), .{});
    const fw_xz_mod = pb.b.createModule(.{
        .root_source_file = pb.b.path("libs/codecs/fw_xz/src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    _ = pb.staticLib("unarch_xz", pb.mod("src/unarch_xz.zig", &.{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "fw_xz", .module = fw_xz_mod },
    }, true), .{});
    _ = pb.staticLib("unarch_xz_pool", pb.mod("src/unarch_xz_pool.zig", &.{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "fw_imgdec", .module = imgdec_mod },
    }, null), .{ .pic = false });
}

fn buildFwCompress(pb: *ws.PkgBuilder) void {
    const def_dep = pb.dependency("fw_deflate", .{ .target = pb.target, .optimize = pb.optimize });
    _ = pb.staticLib("miniz", def_dep.module("deflate_api"), .{ .sections = true });
    _ = pb.staticLib("miniz_archive", def_dep.module("archive_api"), .{ .sections = true });
    _ = pb.staticLib("miniz_host", def_dep.module("archive_api"), .{ .sections = true });
    _ = pb.addModule("fw_compress", .{ .root_source_file = pb.path("src/compress.zig") });
    _ = pb.staticLib("fw_compress", pb.mod("src/fw_compress.zig", &.{}, true), .{});
}

fn buildFwWebp(pb: *ws.PkgBuilder) void {
    const webp_core = pb.addModule("core", .{
        .root_source_file = pb.path("src/core/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const imgdec_mod = pb.depMod("fw_imgdec", "fw_imgdec");
    const core_mod = pb.depMod("fw_core", "fw_core");
    _ = pb.addModule("fw_webp", .{
        .root_source_file = pb.path("src/webp.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "fw_imgdec", .module = imgdec_mod }},
    });
    const lib_mod = pb.mod("src/fw_webp.zig", &.{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "fw_imgdec", .module = imgdec_mod },
        .{ .name = "core", .module = webp_core },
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
