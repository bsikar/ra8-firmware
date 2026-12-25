//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `rabook_compile`, exporting the pure-Zig `fw_rabook_compile`
//! module, the static C-ABI archives (`fw_rabook_compile` and
//! `rabook_compile_no_raster`), the host test fixture modules, and native Zig
//! unit tests.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

fn addMemberObject(
    b: *std.Build,
    name: []const u8,
    source_path: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    types_mod: *std.Build.Module,
    build_options: ?*std.Build.Step.Options,
    xml_mod: *std.Build.Module,
    fs_mod: *std.Build.Module,
    imgdec_mod: *std.Build.Module,
    jpeg_mod: *std.Build.Module,
    webp_mod: *std.Build.Module,
) *std.Build.Step.Compile {
    const mod = b.createModule(.{
        .root_source_file = b.path(source_path),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    mod.addImport("rabook_types", types_mod);
    mod.addImport("fw_xml", xml_mod);
    mod.addImport("fw_fs", fs_mod);
    mod.addImport("fw_imgdec", imgdec_mod);
    mod.addImport("fw_jpeg", jpeg_mod);
    mod.addImport("fw_webp", webp_mod);
    if (build_options) |opts| mod.addOptions("rabook_build_options", opts);
    const obj = b.addObject(.{ .name = name, .root_module = mod });
    obj.link_function_sections = true;
    obj.link_data_sections = true;
    return obj;
}

fn configureModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    include_raster: bool,
    types_mod: *std.Build.Module,
    xml_mod: *std.Build.Module,
    fs_mod: *std.Build.Module,
    imgdec_mod: *std.Build.Module,
    jpeg_mod: *std.Build.Module,
    webp_mod: *std.Build.Module,
) *std.Build.Module {
    const root_mod = b.createModule(.{
        .root_source_file = b.path("src/abi_compile.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    root_mod.addImport("rabook_types", types_mod);

    const opts = b.addOptions();
    opts.addOption(bool, "no_raster", !include_raster);

    const common_members = [_]struct { name: []const u8, path: []const u8 }{
        .{ .name = "fw_rabook_finalize", .path = "src/abi_finalize.zig" },
        .{ .name = "fw_rabook_container", .path = "src/abi_container.zig" },
        .{ .name = "fw_rabook_gray4", .path = "src/abi_gray4.zig" },
        .{ .name = "fw_rabook_xml_shim", .path = "src/abi_xml.zig" },
        .{ .name = "fw_rabook_pipeline_fs", .path = "src/abi_pipeline_fs.zig" },
    };
    for (common_members) |m| {
        root_mod.addObject(addMemberObject(b, m.name, m.path, target, optimize, types_mod, opts, xml_mod, fs_mod, imgdec_mod, jpeg_mod, webp_mod));
    }

    const pipeline_name = if (include_raster) "fw_rabook_pipeline" else "fw_rabook_pipeline_no_raster";
    root_mod.addObject(addMemberObject(b, pipeline_name, "src/abi_pipeline.zig", target, optimize, types_mod, opts, xml_mod, fs_mod, imgdec_mod, jpeg_mod, webp_mod));

    if (include_raster) {
        root_mod.addObject(addMemberObject(b, "fw_rabook_raster", "src/abi_raster.zig", target, optimize, types_mod, opts, xml_mod, fs_mod, imgdec_mod, jpeg_mod, webp_mod));
        root_mod.addObject(addMemberObject(b, "fw_rabook_comic", "src/abi_comic.zig", target, optimize, types_mod, opts, xml_mod, fs_mod, imgdec_mod, jpeg_mod, webp_mod));
    }

    return root_mod;
}

fn finalizeArchive(lib: *std.Build.Step.Compile, _: *std.Build) void {
    lib.bundle_compiler_rt = lib.root_module.resolved_target.?.result.os.tag != .freestanding;
    lib.link_function_sections = true;
    lib.link_data_sections = true;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const xml_mod = b.dependency("fw_xml", .{ .target = target, .optimize = optimize }).module("fw_xml");
    const fs_mod = b.dependency("fw_fs", .{ .target = target, .optimize = optimize }).module("fw_fs");
    const imgdec_mod = b.dependency("fw_imgdec", .{ .target = target, .optimize = optimize }).module("fw_imgdec");
    const jpeg_mod = b.dependency("fw_jpeg", .{ .target = target, .optimize = optimize }).module("fw_jpeg");
    const webp_mod = b.dependency("fw_webp", .{ .target = target, .optimize = optimize }).module("fw_webp");

    const types_mod = b.createModule(.{
        .root_source_file = b.path("src/rabook_types.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    types_mod.addImport("fw_core", core_mod);
    types_mod.addImport("fw_imgdec", imgdec_mod);
    types_mod.addImport("fw_xml", xml_mod);

    const api_opts = b.addOptions();
    api_opts.addOption(bool, "no_raster", false);

    const api_mod = b.addModule("fw_rabook_compile", .{
        .root_source_file = b.path("src/rabook_compile_api.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    api_mod.addImport("rabook_types", types_mod);
    api_mod.addImport("fw_core", core_mod);
    api_mod.addImport("fw_imgdec", imgdec_mod);
    api_mod.addImport("fw_xml", xml_mod);
    api_mod.addImport("fw_fs", fs_mod);
    api_mod.addImport("fw_jpeg", jpeg_mod);
    api_mod.addImport("fw_webp", webp_mod);
    api_mod.addOptions("rabook_build_options", api_opts);

    const library = b.addLibrary(.{
        .name = "fw_rabook_compile",
        .linkage = .static,
        .root_module = configureModule(b, target, optimize, true, types_mod, xml_mod, fs_mod, imgdec_mod, jpeg_mod, webp_mod),
    });
    finalizeArchive(library, b);
    const library_no_raster = b.addLibrary(.{
        .name = "rabook_compile_no_raster",
        .linkage = .static,
        .root_module = configureModule(b, target, optimize, false, types_mod, xml_mod, fs_mod, imgdec_mod, jpeg_mod, webp_mod),
    });
    finalizeArchive(library_no_raster, b);
    b.installArtifact(library);
    b.installArtifact(library_no_raster);

    const fixture_mod = b.addModule("rabook_compile_test_fixture", .{
        .root_source_file = b.path("tests/rabook_compile_test_fixture.zig"),
    });
    fixture_mod.addImport("fw_rabook_compile", api_mod);

    _ = b.addModule("rabook_parity_fixtures", .{
        .root_source_file = b.path("tests/rabook_parity_fixtures_data.zig"),
    });

    const fixture_check_mod = b.createModule(.{
        .root_source_file = b.path("tests/rabook_compile_test_fixture.zig"),
        .target = target,
        .optimize = optimize,
    });
    fixture_check_mod.addImport("fw_rabook_compile", api_mod);
    const fixture_check_obj = b.addObject(.{
        .name = "rabook_compile_test_fixture",
        .root_module = fixture_check_mod,
    });

    const parity_fixture_mod = b.createModule(.{
        .root_source_file = b.path("tests/rabook_parity_fixtures.zig"),
        .target = target,
        .optimize = optimize,
    });
    const parity_fixture_lib = b.addLibrary(.{
        .name = "rabook_parity_fixtures",
        .linkage = .static,
        .root_module = parity_fixture_mod,
    });

    if (target.result.os.tag != .freestanding) {
        b.installArtifact(parity_fixture_lib);
    }

    const zig_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/rabook_compile_zig_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    zig_test_mod.addImport("types", types_mod);
    zig_test_mod.addImport("compile", api_mod);
    zig_test_mod.addImport("finalize", api_mod);
    zig_test_mod.addImport("gray4", api_mod);
    zig_test_mod.addImport("container", api_mod);
    const zig_tests = b.addTest(.{ .root_module = zig_test_mod });

    const test_step = b.step("test", "Run rabook_compile Zig tests");
    test_step.dependOn(&library.step);
    test_step.dependOn(&library_no_raster.step);
    test_step.dependOn(&fixture_check_obj.step);
    test_step.dependOn(&b.addRunArtifact(zig_tests).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = types_mod })).step);
    const log_stub_wf = b.addWriteFiles();
    const log_stub_src = log_stub_wf.add("rabook_inline_log_stub.zig", "pub export fn ra8_log_emit_error(_: ?[*:0]const u8, _: ?[*:0]const u8) callconv(.c) void {}\n");
    const log_stub_obj = b.addObject(.{
        .name = "rabook_inline_log_stub",
        .root_module = b.createModule(.{
            .root_source_file = log_stub_src,
            .target = target,
            .optimize = optimize,
        }),
    });
    for ([_][]const u8{
        "src/fw_rabook_gray4.zig",
        "src/rabook_compile.zig",
        "src/fw_rabook_finalize.zig",
    }) |src_path| {
        const inline_mod = b.createModule(.{
            .root_source_file = b.path(src_path),
            .target = target,
            .optimize = optimize,
        });
        inline_mod.addImport("rabook_types", types_mod);
        inline_mod.addObject(log_stub_obj);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = inline_mod })).step);
    }

    if (target.result.os.tag != .freestanding) {
        const core_lib = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).artifact("fw_core_zig");
        const book_dep = b.dependency("fw_book", .{ .target = target, .optimize = optimize });
        const book_mod = book_dep.module("fw_book");
        const book_lib = book_dep.artifact("fw_book");
        const imgdec_dep = b.dependency("fw_imgdec", .{ .target = target, .optimize = optimize });
        const mem_lib = imgdec_dep.builder.dependency("fw_mem", .{ .target = target, .optimize = optimize }).artifact("fw_mem");
        const imgdec_lib = imgdec_dep.artifact("fw_imgdec");
        const jpeg_lib = b.dependency("fw_jpeg", .{ .target = target, .optimize = optimize }).artifact("fw_jpeg");
        const webp_lib = b.dependency("fw_webp", .{ .target = target, .optimize = optimize }).artifact("fw_webp");
        const xml_lib = b.dependency("fw_xml", .{ .target = target, .optimize = optimize }).artifact("fw_xml");

        const hal_wf = b.addWriteFiles();
        const hal_stub = hal_wf.add("hal_stubs.zig",
            \\pub export fn ra8_dwt_cyccnt_read() callconv(.c) u32 {
            \\    return 0;
            \\}
            \\pub export fn ra8_exception_set_persist_hook(_: ?*const anyopaque) callconv(.c) void {}
            \\pub export fn ra8_img_imgdec_bind(_: ?*anyopaque, _: ?*anyopaque) callconv(.c) c_int {
            \\    return 0x107;
            \\}
            \\
        );
        const hal_obj = b.addObject(.{
            .name = "rabook_compile_test_hal_stubs",
            .root_module = b.createModule(.{
                .root_source_file = hal_stub,
                .target = target,
                .optimize = optimize,
            }),
        });

        for ([_][]const u8{
            "tests/rabook_gray4_test.zig",
            "tests/fw_rabook_downscale_parity_test.zig",
            "tests/fw_rabook_color_parity_test.zig",
            "tests/rabook_compile_cov_test.zig",
            "tests/rabook_compile_stream_test.zig",
            "tests/rabook_compile_test.zig",
        }) |suite_path| {
            const smod = b.createModule(.{
                .root_source_file = b.path(suite_path),
                .target = target,
                .optimize = optimize,
                .link_libc = true,
            });
            smod.addImport("fw_rabook_compile", api_mod);
            smod.addImport("fw_core", core_mod);
            smod.addImport("fw_book", book_mod);
            smod.addImport("fw_imgdec", imgdec_mod);
            smod.addImport("fw_jpeg", jpeg_mod);
            smod.addImport("rabook_compile_test_fixture", fixture_mod);
            smod.addObject(hal_obj);
            smod.linkLibrary(core_lib);
            smod.linkLibrary(book_lib);
            smod.linkLibrary(imgdec_lib);
            smod.linkLibrary(mem_lib);
            smod.linkLibrary(jpeg_lib);
            smod.linkLibrary(webp_lib);
            smod.linkLibrary(xml_lib);

            test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = smod })).step);
        }
    }
}
