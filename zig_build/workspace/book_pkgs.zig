//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Workspace package definitions for NPU, font/image codecs, book/shared_libs
//! packages, and `font_to_c`. Mirrors each package's `build.zig`.

const std = @import("std");
const ws = @import("workspace.zig");

const Import = std.Build.Module.Import;

pub const specs: []const ws.Spec = &.{
    .{ .name = "fw_npu", .root = "libs/fw_npu", .build_fn = buildFwNpu },
    .{ .name = "fw_ttf", .root = "libs/fw_ttf", .build_fn = buildFwTtf },
    .{ .name = "fw_imgdec", .root = "libs/fw_imgdec", .build_fn = buildFwImgdec },
    .{ .name = "fw_deflate", .root = "apps/shared_libs/fw_deflate", .build_fn = buildFwDeflate },
    .{ .name = "fw_unarch", .root = "apps/shared_libs/fw_unarch", .build_fn = buildFwUnarch },
    .{ .name = "fw_book", .root = "apps/shared_libs/fw_book", .build_fn = buildFwBook },
    .{ .name = "fw_rabook_import", .root = "apps/shared_libs/fw_rabook_import", .build_fn = buildFwRabookImport },
    .{ .name = "fw_rabook_compile", .root = "apps/shared_libs/fw_rabook_compile", .build_fn = buildFwRabookCompile },
    .{ .name = "fw_comic", .root = "apps/shared_libs/fw_comic", .build_fn = buildFwComic },
    .{ .name = "fw_compress", .root = "apps/shared_libs/fw_compress", .build_fn = buildFwCompress },
    .{ .name = "fw_epub", .root = "apps/shared_libs/fw_epub", .build_fn = buildFwEpub },
    .{ .name = "fw_jof", .root = "apps/shared_libs/fw_jof", .build_fn = buildFwJof },
    .{ .name = "fw_longstrip", .root = "apps/shared_libs/fw_longstrip", .build_fn = buildFwLongstrip },
    .{ .name = "fw_zoom", .root = "apps/shared_libs/fw_zoom", .build_fn = buildFwZoom },
    .{ .name = "fw_reflow", .root = "apps/shared_libs/fw_reflow", .build_fn = buildFwReflow },
    .{ .name = "fw_webp", .root = "apps/shared_libs/fw_webp", .build_fn = buildFwWebp },
    .{ .name = "font_to_c", .root = "tools/font_to_c", .build_fn = buildFontToC },
};

fn isFree(pb: *ws.PkgBuilder) bool {
    return pb.target.result.os.tag == .freestanding;
}

fn cm85Target(b: *std.Build) std.Build.ResolvedTarget {
    return b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
}

fn addLib(pb: *ws.PkgBuilder, name: []const u8, mod: *std.Build.Module, sections: bool, bundle_rt: bool) *std.Build.Step.Compile {
    const lib = pb.addLibrary(.{ .name = name, .linkage = .static, .root_module = mod });
    lib.bundle_compiler_rt = bundle_rt;
    if (sections) {
        lib.link_function_sections = true;
        lib.link_data_sections = true;
    }
    return lib;
}

fn addMod(pb: *ws.PkgBuilder, src: []const u8, imports: []const Import, pic: ?bool) *std.Build.Module {
    return pb.b.createModule(.{
        .root_source_file = pb.path(src),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = imports,
        .pic = pic,
    });
}

fn runModTest(pb: *ws.PkgBuilder, step: *std.Build.Step, mod: *std.Build.Module) void {
    step.dependOn(&pb.b.addRunArtifact(pb.b.addTest(.{ .root_module = mod })).step);
}

fn addImportTest(pb: *ws.PkgBuilder, step: *std.Build.Step, root: []const u8, imp_name: []const u8, imp_mod: *std.Build.Module) void {
    runModTest(pb, step, addMod(pb, root, &.{.{ .name = imp_name, .module = imp_mod }}, null));
}

fn buildFwNpu(pb: *ws.PkgBuilder) void {
    const pkg_mod = pb.addModule("fw_npu", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const abi_mod = addMod(pb, "src/fw_npu.zig", &.{.{ .name = "fw_npu", .module = pkg_mod }}, true);
    _ = addLib(pb, "fw_npu", abi_mod, false, !isFree(pb));
    const m85 = cm85Target(pb.b);
    const m85_pkg = pb.b.createModule(.{ .root_source_file = pb.path("src/root.zig"), .target = m85, .optimize = .ReleaseSmall });
    const m85_abi = pb.b.createModule(.{
        .root_source_file = pb.path("src/fw_npu.zig"),
        .target = m85,
        .optimize = .ReleaseSmall,
        .imports = &.{.{ .name = "fw_npu", .module = m85_pkg }},
    });
    const m85_lib = pb.b.addLibrary(.{ .name = "fw_npu_m85", .linkage = .static, .root_module = m85_abi });
    m85_lib.bundle_compiler_rt = false;
    pb.addStep("check-freestanding", "Verify freestanding Cortex-M85 compilation").dependOn(&m85_lib.step);
    const vela_model = pb.b.createModule(.{
        .root_source_file = pb.b.path("tools/vela/generated/ra8_npu_model_conv_int8_vela.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const vela_golden = pb.b.createModule(.{
        .root_source_file = pb.b.path("tools/vela/generated/conv_int8_vela_golden.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const test_step = pb.addStep("test", "Run Zig fw_npu unit, bounds, and parity tests");
    runModTest(pb, test_step, addMod(pb, "src/mmio.zig", &.{}, null));
    const suites = [_]struct { root: []const u8, vela: bool, abi: bool }{
        .{ .root = "tests/flatbuffer_test.zig", .vela = false, .abi = false },
        .{ .root = "tests/vela_test.zig", .vela = true, .abi = false },
        .{ .root = "tests/ops_test.zig", .vela = false, .abi = false },
        .{ .root = "tests/parity_test.zig", .vela = true, .abi = true },
    };
    for (suites) |s| {
        const m = addMod(pb, s.root, &.{.{ .name = "fw_npu", .module = pkg_mod }}, null);
        if (s.vela) {
            m.addImport("conv_int8_vela_model", vela_model);
            m.addImport("conv_int8_vela_golden", vela_golden);
        }
        if (s.abi) m.addImport("abi", abi_mod);
        runModTest(pb, test_step, m);
    }
}

fn buildFwTtf(pb: *ws.PkgBuilder) void {
    const free = isFree(pb);
    const ttf_mod = pb.addModule("fw_ttf", .{ .root_source_file = pb.path("src/root.zig") });
    const lib_mod = addMod(pb, "src/root.zig", &.{}, true);
    _ = addLib(pb, "fw_ttf", lib_mod, true, !free);
    const specs_local = [_]struct { name: []const u8, arena: bool }{
        .{ .name = "fw_ttf_font_api", .arena = false },
        .{ .name = "fw_ttf_arena_api", .arena = true },
    };
    for (specs_local) |cs| {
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
        if (!cs.arena and !free) cmod.link_libc = true;
        _ = addLib(pb, cs.name, cmod, true, !free);
    }
}

fn buildFwImgdec(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const mem_mod = pb.dependency("fw_mem", dep_opts).module("fw_mem");
    _ = pb.addModule("stbtt_guard", .{ .root_source_file = pb.path("src/ra8_stbtt_guard.zig") });
    const codec_mod = pb.addModule("codec", .{
        .root_source_file = pb.path("src/codec/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const abi_mod = addMod(pb, "src/imgdec_codec.zig", &.{.{ .name = "codec", .module = codec_mod }}, true);
    const abi_obj = pb.b.addObject(.{ .name = "fw_imgdec_codec_abi", .root_module = abi_mod });
    _ = pb.addModule("fw_imgdec", .{
        .root_source_file = pb.path("src/fw_imgdec.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "fw_mem", .module = mem_mod }},
    });
    const lib_mod = addMod(pb, "src/imgdec.zig", &.{.{ .name = "fw_mem", .module = mem_mod }}, true);
    lib_mod.addObject(abi_obj);
    _ = addLib(pb, "fw_imgdec", lib_mod, false, !isFree(pb));
}

fn buildFwDeflate(pb: *ws.PkgBuilder) void {
    const free = isFree(pb);
    const def_mod = pb.addModule("fw_deflate", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    _ = addLib(pb, "fw_deflate", addMod(pb, "src/root.zig", &.{}, true), false, !free);
    const compat = [_]struct { name: []const u8, mod_name: []const u8, root: []const u8 }{
        .{ .name = "fw_deflate_core_api", .mod_name = "deflate_api", .root = "src/deflate_api.zig" },
        .{ .name = "fw_deflate_archive_api", .mod_name = "archive_api", .root = "src/archive_api.zig" },
    };
    for (compat) |cs| {
        const cmod = pb.addModule(cs.mod_name, .{
            .root_source_file = pb.path(cs.root),
            .target = pb.target,
            .optimize = pb.optimize,
            .pic = true,
            .imports = &.{.{ .name = "fw_deflate", .module = def_mod }},
        });
        if (!free) cmod.link_libc = true;
        _ = addLib(pb, cs.name, cmod, true, !free);
    }
}

fn buildFwUnarch(pb: *ws.PkgBuilder) void {
    const free = isFree(pb);
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const core_mod = pb.dependency("fw_core", dep_opts).module("fw_core");
    const imgdec_mod = pb.dependency("fw_imgdec", dep_opts).module("fw_imgdec");
    _ = pb.addModule("fw_unarch", .{
        .root_source_file = pb.path("src/unarch.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
    });
    _ = addLib(pb, "unarch_io", addMod(pb, "src/unarch_io.zig", &.{}, true), false, !free);
    _ = addLib(pb, "unarch_tar", addMod(pb, "src/unarch_tar.zig", &.{.{ .name = "fw_core", .module = core_mod }}, true), false, !free);
    _ = addLib(pb, "unarch_gzip", addMod(pb, "src/unarch_gzip.zig", &.{.{ .name = "fw_core", .module = core_mod }}, true), false, !free);
    const fw_xz_mod = pb.b.createModule(.{
        .root_source_file = pb.b.path("apps/shared_libs/fw_xz/src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    _ = addLib(pb, "unarch_xz", addMod(pb, "src/unarch_xz.zig", &.{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "fw_xz", .module = fw_xz_mod },
    }, true), false, !free);
    _ = addLib(pb, "unarch_xz_pool", addMod(pb, "src/unarch_xz_pool.zig", &.{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "fw_imgdec", .module = imgdec_mod },
    }, null), false, !free);
}

fn buildFwBook(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const imps = &[_]Import{
        .{ .name = "fw_core", .module = pb.dependency("fw_core", dep_opts).module("fw_core") },
        .{ .name = "fw_mem", .module = pb.dependency("fw_mem", dep_opts).module("fw_mem") },
    };
    _ = pb.addModule("fw_book_root", .{ .root_source_file = pb.path("src/book_root.zig"), .imports = imps });
    _ = pb.addModule("fw_book", .{
        .root_source_file = pb.path("src/book_api.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = imps,
    });
    _ = addLib(pb, "fw_book", addMod(pb, "src/book_root.zig", imps, true), true, !isFree(pb));
}

fn buildFwRabookImport(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const types_mod = addMod(pb, "src/rabook_import_types.zig", &.{
        .{ .name = "fw_core", .module = pb.dependency("fw_core", dep_opts).module("fw_core") },
        .{ .name = "fw_fs", .module = pb.dependency("fw_fs", dep_opts).module("fw_fs") },
        .{ .name = "fw_mem", .module = pb.dependency("fw_mem", dep_opts).module("fw_mem") },
        .{ .name = "fw_book", .module = pb.dependency("fw_book", dep_opts).module("fw_book") },
        .{ .name = "fw_epub", .module = pb.dependency("fw_epub", dep_opts).module("fw_epub") },
        .{ .name = "fw_rabook_compile", .module = pb.dependency("fw_rabook_compile", dep_opts).module("fw_rabook_compile") },
    }, true);
    const lib_mod = pb.b.createModule(.{ .target = pb.target, .optimize = pb.optimize, .pic = true });
    for ([_]struct { name: []const u8, src: []const u8 }{
        .{ .name = "rabook_import_core", .src = "src/rabook_import_exports.zig" },
        .{ .name = "rabook_import_compiler", .src = "src/rabook_import_compiler_exports.zig" },
    }) |spec| {
        const obj = pb.b.addObject(.{
            .name = spec.name,
            .root_module = addMod(pb, spec.src, &.{.{ .name = "rabook_import_types", .module = types_mod }}, true),
        });
        obj.link_function_sections = true;
        obj.link_data_sections = true;
        lib_mod.addObject(obj);
    }
    _ = pb.addModule("fw_rabook_import", .{
        .root_source_file = pb.path("src/rabook_import_api.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "rabook_import_types", .module = types_mod }},
    });
    const lib = pb.addLibrary(.{ .name = "fw_rabook_import", .linkage = .static, .root_module = lib_mod });
    lib.link_function_sections = true;
    lib.link_data_sections = true;
}

fn buildRabookCompileMod(
    pb: *ws.PkgBuilder,
    include_raster: bool,
    types_mod: *std.Build.Module,
    imps: []const Import,
) *std.Build.Module {
    const root_mod = addMod(pb, "src/abi_compile.zig", &.{.{ .name = "rabook_types", .module = types_mod }}, true);
    const opts = pb.b.addOptions();
    opts.addOption(bool, "no_raster", !include_raster);
    const members = [_]struct { name: []const u8, path: []const u8 }{
        .{ .name = "fw_rabook_finalize", .path = "src/abi_finalize.zig" },
        .{ .name = "fw_rabook_container", .path = "src/abi_container.zig" },
        .{ .name = "fw_rabook_gray4", .path = "src/abi_gray4.zig" },
        .{ .name = "fw_rabook_xml_shim", .path = "src/abi_xml.zig" },
        .{ .name = "fw_rabook_pipeline_fs", .path = "src/abi_pipeline_fs.zig" },
        .{ .name = if (include_raster) "fw_rabook_pipeline" else "fw_rabook_pipeline_no_raster", .path = "src/abi_pipeline.zig" },
    };
    for (members) |m| {
        const mod = addMod(pb, m.path, imps, true);
        mod.addImport("rabook_types", types_mod);
        mod.addOptions("rabook_build_options", opts);
        const obj = pb.b.addObject(.{ .name = m.name, .root_module = mod });
        obj.link_function_sections = true;
        obj.link_data_sections = true;
        root_mod.addObject(obj);
    }
    if (include_raster) {
        for ([_]struct { name: []const u8, path: []const u8 }{
            .{ .name = "fw_rabook_raster", .path = "src/abi_raster.zig" },
            .{ .name = "fw_rabook_comic", .path = "src/abi_comic.zig" },
        }) |m| {
            const mod = addMod(pb, m.path, imps, true);
            mod.addImport("rabook_types", types_mod);
            mod.addOptions("rabook_build_options", opts);
            const obj = pb.b.addObject(.{ .name = m.name, .root_module = mod });
            obj.link_function_sections = true;
            obj.link_data_sections = true;
            root_mod.addObject(obj);
        }
    }
    return root_mod;
}

fn buildFwRabookCompile(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const core_mod = pb.dependency("fw_core", dep_opts).module("fw_core");
    const xml_mod = pb.dependency("fw_xml", dep_opts).module("fw_xml");
    const fs_mod = pb.dependency("fw_fs", dep_opts).module("fw_fs");
    const imgdec_mod = pb.dependency("fw_imgdec", dep_opts).module("fw_imgdec");
    const jpeg_mod = pb.dependency("fw_jpeg", dep_opts).module("fw_jpeg");
    const webp_mod = pb.dependency("fw_webp", dep_opts).module("fw_webp");
    const imps = &[_]Import{
        .{ .name = "fw_xml", .module = xml_mod },
        .{ .name = "fw_fs", .module = fs_mod },
        .{ .name = "fw_imgdec", .module = imgdec_mod },
        .{ .name = "fw_jpeg", .module = jpeg_mod },
        .{ .name = "fw_webp", .module = webp_mod },
    };
    const types_mod = addMod(pb, "src/rabook_types.zig", &.{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "fw_imgdec", .module = imgdec_mod },
        .{ .name = "fw_xml", .module = xml_mod },
    }, true);
    const api_opts = pb.b.addOptions();
    api_opts.addOption(bool, "no_raster", false);
    const api_mod = pb.addModule("fw_rabook_compile", .{
        .root_source_file = pb.path("src/rabook_compile_api.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = true,
        .imports = imps,
    });
    api_mod.addImport("rabook_types", types_mod);
    api_mod.addImport("fw_core", core_mod);
    api_mod.addOptions("rabook_build_options", api_opts);
    _ = addLib(pb, "fw_rabook_compile", buildRabookCompileMod(pb, true, types_mod, imps), true, !isFree(pb));
    _ = addLib(pb, "rabook_compile_no_raster", buildRabookCompileMod(pb, false, types_mod, imps), true, !isFree(pb));
    const fix_mod = pb.addModule("rabook_compile_test_fixture", .{ .root_source_file = pb.path("tests/rabook_compile_test_fixture.zig") });
    fix_mod.addImport("fw_rabook_compile", api_mod);
    _ = pb.addModule("rabook_parity_fixtures", .{ .root_source_file = pb.path("tests/rabook_parity_fixtures_data.zig") });
    _ = pb.addLibrary(.{ .name = "rabook_parity_fixtures", .linkage = .static, .root_module = addMod(pb, "tests/rabook_parity_fixtures.zig", &.{}, null) });
}

fn buildFwComic(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const types_mod = addMod(pb, "src/comic_types.zig", &.{
        .{ .name = "fw_core", .module = pb.dependency("fw_core", dep_opts).module("fw_core") },
        .{ .name = "fw_mem", .module = pb.dependency("fw_mem", dep_opts).module("fw_mem") },
        .{ .name = "fw_imgdec", .module = pb.dependency("fw_imgdec", dep_opts).module("fw_imgdec") },
        .{ .name = "fw_unarch", .module = pb.dependency("fw_unarch", dep_opts).module("fw_unarch") },
        .{ .name = "fw_jof", .module = pb.dependency("fw_jof", dep_opts).module("fw_jof") },
    }, true);
    _ = pb.addModule("fw_comic", .{
        .root_source_file = pb.path("src/comic_api.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = true,
        .imports = &.{.{ .name = "comic_types", .module = types_mod }},
    });
    const lib_mod = pb.b.createModule(.{ .target = pb.target, .optimize = pb.optimize, .pic = true });
    for ([_]struct { name: []const u8, src: []const u8 }{
        .{ .name = "comic_abi", .src = "src/comic_exports.zig" },
        .{ .name = "comic_abi_wrapped", .src = "src/comic_abi_wrapped.zig" },
        .{ .name = "comic_abi_tiles", .src = "src/comic_abi_tiles.zig" },
    }) |spec| {
        const obj = pb.b.addObject(.{
            .name = spec.name,
            .root_module = addMod(pb, spec.src, &.{.{ .name = "comic_types", .module = types_mod }}, true),
        });
        obj.link_function_sections = true;
        obj.link_data_sections = true;
        lib_mod.addObject(obj);
    }
    _ = pb.addLibrary(.{ .name = "fw_comic", .linkage = .static, .root_module = lib_mod });
}

fn buildFwCompress(pb: *ws.PkgBuilder) void {
    const free = isFree(pb);
    const def_dep = pb.dependency("fw_deflate", .{ .target = pb.target, .optimize = pb.optimize });
    const def_mod = def_dep.module("fw_deflate");
    const miniz_lib = addLib(pb, "miniz", def_dep.module("deflate_api"), true, !free);
    const miniz_arch = addLib(pb, "miniz_archive", def_dep.module("archive_api"), true, !free);
    const miniz_host = addLib(pb, "miniz_host", def_dep.module("archive_api"), true, !free);
    _ = pb.addModule("fw_compress", .{ .root_source_file = pb.path("src/compress.zig") });
    _ = addLib(pb, "fw_compress", addMod(pb, "src/fw_compress.zig", &.{}, true), false, !free);
    const test_step = pb.addStep("test", "Run fw_compress package tests");
    const abi_test = addMod(pb, "src/fw_compress.zig", &.{}, null);
    const zig_test = addMod(pb, "tests/fw_compress_test.zig", &.{
        .{ .name = "fw_compress", .module = addMod(pb, "src/compress.zig", &.{}, null) },
        .{ .name = "fw_deflate", .module = def_mod },
    }, null);
    if (!free) {
        abi_test.linkLibrary(miniz_lib);
        abi_test.link_libc = true;
        zig_test.linkLibrary(miniz_lib);
        zig_test.link_libc = true;
    }
    runModTest(pb, test_step, abi_test);
    runModTest(pb, test_step, zig_test);
    test_step.dependOn(&miniz_lib.step);
    test_step.dependOn(&miniz_arch.step);
    test_step.dependOn(&miniz_host.step);
}

fn buildFwEpub(pb: *ws.PkgBuilder) void {
    const free = isFree(pb);
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const core_mod = pb.dependency("fw_core", dep_opts).module("fw_core");
    const mem_mod = pb.dependency("fw_mem", dep_opts).module("fw_mem");
    const fs_mod = pb.dependency("fw_fs", dep_opts).module("fw_fs");
    const jof_mod = pb.dependency("fw_jof", dep_opts).module("fw_jof");
    const xml_mod = pb.dependency("fw_xml", dep_opts).module("fw_xml");
    _ = pb.addModule("fw_epub", .{
        .root_source_file = pb.path("src/epub_api.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_xml", .module = xml_mod },
            .{ .name = "fw_mem", .module = mem_mod },
            .{ .name = "fw_jof", .module = jof_mod },
            .{ .name = "fw_fs", .module = fs_mod },
        },
    });
    const libs = [_]struct { name: []const u8, src: []const u8, imps: []const Import }{
        .{ .name = "fw_epub", .src = "src/epub.zig", .imps = &.{.{ .name = "fw_core", .module = core_mod }} },
        .{ .name = "fw_epub_fs", .src = "src/epub_fs.zig", .imps = &.{.{ .name = "fw_fs", .module = fs_mod }} },
        .{ .name = "fw_epub_open", .src = "src/epub_open.zig", .imps = &.{.{ .name = "fw_core", .module = core_mod }} },
        .{ .name = "fw_epub_chapter", .src = "src/epub_chapter.zig", .imps = &.{} },
        .{ .name = "fw_epub_entry", .src = "src/epub_entry.zig", .imps = &.{} },
        .{ .name = "fw_epub_xml", .src = "src/epub_xml.zig", .imps = &.{ .{ .name = "fw_core", .module = core_mod }, .{ .name = "fw_xml", .module = xml_mod } } },
        .{ .name = "fw_epub_toc", .src = "src/epub_xml_toc.zig", .imps = &.{.{ .name = "fw_xml", .module = xml_mod }} },
        .{ .name = "fw_epub_miniz", .src = "src/epub_miniz_alloc.zig", .imps = &.{} },
        .{ .name = "fw_epub_img_import", .src = "src/epub_img_import.zig", .imps = &.{ .{ .name = "fw_core", .module = core_mod }, .{ .name = "fw_jof", .module = jof_mod } } },
        .{ .name = "fw_epub_img_tiles", .src = "src/epub_img_tiles.zig", .imps = &.{ .{ .name = "fw_core", .module = core_mod }, .{ .name = "fw_mem", .module = mem_mod }, .{ .name = "fw_jof", .module = jof_mod } } },
    };
    for (libs) |l| _ = addLib(pb, l.name, addMod(pb, l.src, l.imps, true), true, !free);
}

fn buildFwJof(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const core_mod = pb.dependency("fw_core", dep_opts).module("fw_core");
    const imps = &[_]Import{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "fw_compress", .module = pb.dependency("fw_compress", dep_opts).module("fw_compress") },
        .{ .name = "fw_imgdec", .module = pb.dependency("fw_imgdec", dep_opts).module("fw_imgdec") },
        .{ .name = "fw_jpeg", .module = pb.dependency("fw_jpeg", dep_opts).module("fw_jpeg") },
        .{ .name = "fw_webp", .module = pb.dependency("fw_webp", dep_opts).module("fw_webp") },
    };
    _ = pb.addModule("fw_jof", .{
        .root_source_file = pb.path("src/jof.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
    });
    _ = addLib(pb, "fw_jof", addMod(pb, "src/jof_root.zig", imps, true), false, !isFree(pb));
}

fn buildFwLongstrip(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const ls_mod = pb.addModule("fw_longstrip", .{
        .root_source_file = pb.path("src/longstrip.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{
            .{ .name = "fw_core", .module = pb.dependency("fw_core", dep_opts).module("fw_core") },
            .{ .name = "fw_mem", .module = pb.dependency("fw_mem", dep_opts).module("fw_mem") },
            .{ .name = "fw_jof", .module = pb.dependency("fw_jof", dep_opts).module("fw_jof") },
        },
    });
    _ = addLib(pb, "fw_longstrip", addMod(pb, "src/longstrip_exports.zig", &.{.{ .name = "fw_longstrip", .module = ls_mod }}, true), false, !isFree(pb));
}

fn buildFwZoom(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const imps = &[_]Import{
        .{ .name = "fw_core", .module = pb.dependency("fw_core", dep_opts).module("fw_core") },
        .{ .name = "fw_mem", .module = pb.dependency("fw_mem", dep_opts).module("fw_mem") },
        .{ .name = "fw_gfx", .module = pb.dependency("fw_gfx", dep_opts).module("fw_gfx") },
        .{ .name = "fw_book", .module = pb.dependency("fw_book", dep_opts).module("fw_book") },
    };
    _ = addLib(pb, "fw_zoom", addMod(pb, "src/zoom_exports.zig", imps, true), true, !isFree(pb));
    _ = pb.addModule("fw_zoom", .{
        .root_source_file = pb.path("src/zoom_api.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = imps,
    });
}

fn buildFwReflow(pb: *ws.PkgBuilder) void {
    const free = isFree(pb);
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const layout_dep = pb.dependency("fw_layout", dep_opts);
    const layout_mod = layout_dep.module("fw_layout");
    _ = pb.addModule("fw_layout", .{
        .root_source_file = layout_dep.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = true,
    });
    const v2_engine = pb.opts.reflow_v2_engine orelse false;
    const imgdec_dep = pb.dependency("fw_imgdec", dep_opts);
    const imps = &[_]Import{
        .{ .name = "fw_layout", .module = layout_mod },
        .{ .name = "fw_imgdec_codec", .module = imgdec_dep.module("codec") },
    };
    const mkOpts = struct {
        fn make(b: *std.Build, v2: bool, abi: bool) *std.Build.Step.Options {
            const o = b.addOptions();
            o.addOption(bool, "reflow_v2_engine", v2);
            o.addOption(bool, "emit_c_abi", abi);
            return o;
        }
    }.make;
    const lib_mod = addMod(pb, "src/reflow_parse.zig", imps, true);
    lib_mod.addOptions("reflow_build_options", mkOpts(pb.b, v2_engine, true));
    const v2_mod = addMod(pb, "src/reflow_parse.zig", imps, true);
    v2_mod.addOptions("reflow_build_options", mkOpts(pb.b, true, true));
    const pure_mod = pb.addModule("fw_reflow", .{
        .root_source_file = pb.path("src/reflow_api.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = true,
        .imports = imps,
    });
    pure_mod.addOptions("reflow_build_options", mkOpts(pb.b, v2_engine, false));
    const pure_v2_mod = pb.addModule("fw_reflow_v2", .{
        .root_source_file = pb.path("src/reflow_api.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = true,
        .imports = imps,
    });
    pure_v2_mod.addOptions("reflow_build_options", mkOpts(pb.b, true, false));
    const ttf_dep = pb.dependency("fw_ttf", dep_opts);
    const stb_tt_opts = pb.b.addOptions();
    stb_tt_opts.addOption(bool, "use_arena", false);
    const stb_tt_mod = pb.b.createModule(.{
        .root_source_file = ttf_dep.path("src/font_api.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = true,
        .imports = &.{.{ .name = "fw_ttf", .module = ttf_dep.module("fw_ttf") }},
    });
    stb_tt_mod.addOptions("font_api_options", stb_tt_opts);
    if (!free) stb_tt_mod.link_libc = true;
    const stb_tt_lib = addLib(pb, "fw_ttf_font_api", stb_tt_mod, false, !free);
    const stb_arena_opts = pb.b.addOptions();
    stb_arena_opts.addOption(bool, "use_arena", true);
    const stb_arena_mod = pb.b.createModule(.{
        .root_source_file = ttf_dep.path("src/font_api.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = true,
        .imports = &.{.{ .name = "fw_ttf", .module = ttf_dep.module("fw_ttf") }},
    });
    stb_arena_mod.addOptions("font_api_options", stb_arena_opts);
    const stb_arena_lib = addLib(pb, "fw_ttf_arena_api", stb_arena_mod, false, !free);
    _ = addLib(pb, "fw_reflow_parse", lib_mod, true, !free);
    const v2_lib = addLib(pb, "fw_reflow_v2", v2_mod, true, !free);
    const test_step = pb.addStep("test", "Run Zig reflow parse and fw_layout tests");
    const tmod = addMod(pb, "tests/reflow_parse_test.zig", &.{
        .{ .name = "fw_reflow", .module = pure_mod },
        .{ .name = "fw_ttf", .module = ttf_dep.module("fw_ttf") },
        .{ .name = "ra8_stbtt_guard", .module = imgdec_dep.module("stbtt_guard") },
    }, null);
    tmod.link_libc = true;
    tmod.linkLibrary(stb_tt_lib);
    runModTest(pb, test_step, tmod);
    test_step.dependOn(&stb_arena_lib.step);
    if (layout_dep.findStep("test")) |ls| test_step.dependOn(ls);
    test_step.dependOn(&v2_lib.step);
}

fn buildFwWebp(pb: *ws.PkgBuilder) void {
    const free = isFree(pb);
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const webp_core = pb.addModule("core", .{
        .root_source_file = pb.path("src/core/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const imgdec_dep = pb.dependency("fw_imgdec", dep_opts);
    const imgdec_mod = imgdec_dep.module("fw_imgdec");
    const core_dep = pb.dependency("fw_core", dep_opts);
    const core_mod = core_dep.module("fw_core");
    _ = pb.addModule("fw_webp", .{
        .root_source_file = pb.path("src/webp.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "fw_imgdec", .module = imgdec_mod }},
    });
    const lib_mod = addMod(pb, "src/fw_webp.zig", &.{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "fw_imgdec", .module = imgdec_mod },
        .{ .name = "core", .module = webp_core },
    }, true);
    _ = addLib(pb, "fw_webp", lib_mod, false, !free);
    const test_step = pb.addStep("test", "Run Zig WebP facade tests");
    const sut_mod = addMod(pb, "src/fw_webp.zig", &.{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "fw_imgdec", .module = imgdec_mod },
        .{ .name = "core", .module = webp_core },
    }, null);
    sut_mod.link_libc = true;
    sut_mod.linkLibrary(imgdec_dep.artifact("fw_imgdec"));
    sut_mod.linkLibrary(core_dep.artifact(if (free) "fw_core" else "fw_core_zig"));
    sut_mod.linkLibrary(pb.dependency("fw_arch_armv8m", dep_opts).artifact("fw_arch_armv8m"));
    sut_mod.linkLibrary(pb.dependency("fw_mem", dep_opts).artifact("fw_mem"));
    runModTest(pb, test_step, sut_mod);
    for ([_][]const u8{
        "tests/unit_test.zig",
        "tests/golden_test.zig",
        "tests/fuzz_test.zig",
        "tests/adversarial_oom_test.zig",
    }) |tf| {
        addImportTest(pb, test_step, tf, "fw_webp", webp_core);
    }
}

fn buildFontToC(pb: *ws.PkgBuilder) void {
    const exe = pb.b.addExecutable(.{
        .name = "font_to_c",
        .root_module = addMod(pb, "src/main.zig", &.{}, null),
    });
    pb.exportArtifact("font_to_c", exe);
    const test_step = pb.addStep("test", "Run font_to_c tests");
    addImportTest(pb, test_step, "tests/internal_test.zig", "implementation", addMod(pb, "src/internal/root.zig", &.{}, null));
    addImportTest(pb, test_step, "tests/cli_test.zig", "cli", addMod(pb, "src/cli.zig", &.{}, null));
}
