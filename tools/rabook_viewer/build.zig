//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! tools/rabook_viewer -- pure-Zig native reader viewer (direct-call, not an emulator).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

fn linkZigLibs(
    b: *std.Build,
    mod: *std.Build.Module,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) void {
    const book_lib = b.dependency("fw_book", .{ .target = target, .optimize = optimize }).artifact("fw_book");
    const comic_lib = b.dependency("fw_comic", .{ .target = target, .optimize = optimize }).artifact("fw_comic");
    const epub_dep = b.dependency("fw_epub", .{ .target = target, .optimize = optimize });
    const reflow_dep = b.dependency("fw_reflow", .{ .target = target, .optimize = optimize });
    const webp_lib = b.dependency("fw_webp", .{ .target = target, .optimize = optimize }).artifact("fw_webp");
    const imgdec_lib = b.dependency("fw_imgdec", .{ .target = target, .optimize = optimize }).artifact("fw_imgdec");
    const gfx_lib = b.dependency("fw_gfx", .{ .target = target, .optimize = optimize }).artifact("fw_gfx");
    const mem_lib = b.dependency("fw_mem", .{ .target = target, .optimize = optimize }).artifact("fw_mem");
    const core_lib = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).artifact("fw_core_zig");
    const arch_lib = b.dependency("fw_arch_armv8m", .{ .target = target, .optimize = optimize }).artifact("fw_arch_armv8m");
    const posix_lib = b.dependency("ra8_posix", .{ .target = target, .optimize = optimize }).artifact("ra8_posix");
    const if_lib = b.dependency("ra8_if", .{ .target = target, .optimize = optimize }).artifact("if");
    const io_lib = b.dependency("ra8_io", .{ .target = target, .optimize = optimize, .units = "stream" }).artifact("ra8_io");
    const compress_dep = b.dependency("fw_compress", .{ .target = target, .optimize = optimize });
    const jof_lib = b.dependency("fw_jof", .{ .target = target, .optimize = optimize }).artifact("fw_jof");
    const jpeg_lib = b.dependency("fw_jpeg", .{ .target = target, .optimize = optimize }).artifact("fw_jpeg");
    const longstrip_lib = b.dependency("fw_longstrip", .{ .target = target, .optimize = optimize }).artifact("fw_longstrip");
    const fonts_lib = b.dependency("fw_fonts", .{ .target = target, .optimize = optimize }).artifact("fw_fonts");
    const unarch_dep = b.dependency("fw_unarch", .{ .target = target, .optimize = optimize });
    const xml_lib = b.dependency("fw_xml", .{ .target = target, .optimize = optimize }).artifact("fw_xml");

    mod.linkLibrary(comic_lib);
    mod.linkLibrary(book_lib);
    mod.linkLibrary(epub_dep.artifact("fw_epub_open"));
    mod.linkLibrary(epub_dep.artifact("fw_epub_chapter"));
    mod.linkLibrary(epub_dep.artifact("fw_epub_toc"));
    mod.linkLibrary(epub_dep.artifact("fw_epub_xml"));
    mod.linkLibrary(epub_dep.artifact("fw_epub"));
    mod.linkLibrary(epub_dep.artifact("fw_epub_miniz"));
    mod.linkLibrary(xml_lib);
    mod.linkLibrary(reflow_dep.artifact("fw_reflow_parse"));
    mod.linkLibrary(fonts_lib);
    mod.linkLibrary(longstrip_lib);
    mod.linkLibrary(jof_lib);
    mod.linkLibrary(webp_lib);
    mod.linkLibrary(reflow_dep.artifact("stb_image"));
    mod.linkLibrary(reflow_dep.artifact("stb_truetype_arena"));
    mod.linkLibrary(imgdec_lib);
    mod.linkLibrary(gfx_lib);
    mod.linkLibrary(jpeg_lib);
    mod.linkLibrary(compress_dep.artifact("fw_compress"));
    mod.linkLibrary(compress_dep.artifact("miniz_archive"));
    mod.linkLibrary(posix_lib);
    mod.linkLibrary(if_lib);
    mod.linkLibrary(io_lib);
    mod.linkLibrary(unarch_dep.artifact("unarch_tar"));
    mod.linkLibrary(unarch_dep.artifact("unarch_io"));
    mod.linkLibrary(mem_lib);
    mod.linkLibrary(core_lib);
    mod.linkLibrary(arch_lib);
}

fn createViewerApiModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Module {
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const mem_mod = b.dependency("fw_mem", .{ .target = target, .optimize = optimize }).module("fw_mem");
    const imgdec_mod = b.dependency("fw_imgdec", .{ .target = target, .optimize = optimize }).module("fw_imgdec");
    const jof_mod = b.dependency("fw_jof", .{ .target = target, .optimize = optimize }).module("fw_jof");
    const book_mod = b.dependency("fw_book", .{ .target = target, .optimize = optimize }).module("fw_book");
    const epub_mod = b.dependency("fw_epub", .{ .target = target, .optimize = optimize }).module("fw_epub");
    const unarch_mod = b.dependency("fw_unarch", .{ .target = target, .optimize = optimize }).module("fw_unarch");

    const api_mod = b.createModule(.{
        .root_source_file = b.path("src/viewer_api.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    api_mod.addImport("fw_core", core_mod);
    api_mod.addImport("fw_mem", mem_mod);
    api_mod.addImport("fw_imgdec", imgdec_mod);
    api_mod.addImport("fw_jof", jof_mod);
    api_mod.addImport("fw_book", book_mod);
    api_mod.addImport("fw_epub", epub_mod);
    api_mod.addImport("fw_unarch", unarch_mod);
    return api_mod;
}

fn addZigObject(
    b: *std.Build,
    name: []const u8,
    src: []const u8,
    api_mod: *std.Build.Module,
    posix_mod: ?*std.Build.Module,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Step.Compile {
    const mod = b.createModule(.{
        .root_source_file = b.path(src),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .sanitize_c = .off,
    });
    if (posix_mod != null) mod.link_libc = true;
    mod.addImport("viewer_api", api_mod);
    if (posix_mod) |p| mod.addImport("ra8_posix", p);
    return b.addObject(.{ .name = name, .root_module = mod });
}

const ViewerObjects = struct {
    output: *std.Build.Step.Compile,
    reader: *std.Build.Step.Compile,
    comic: *std.Build.Step.Compile,
    jof: *std.Build.Step.Compile,
    reflow: *std.Build.Step.Compile,
    view_stub: *std.Build.Step.Compile,
    host_fd: *std.Build.Step.Compile,
    ppm: *std.Build.Step.Compile,
    main: *std.Build.Step.Compile,
};

fn buildViewerObjects(
    b: *std.Build,
    api_mod: *std.Build.Module,
    posix_mod: *std.Build.Module,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) ViewerObjects {
    return .{
        .output = addZigObject(b, "ra8_viewer_output", "src/ra8_viewer_output.zig", api_mod, null, target, optimize),
        .reader = addZigObject(b, "ra8_viewer_reader", "src/ra8_viewer_reader.zig", api_mod, null, target, optimize),
        .comic = addZigObject(b, "ra8_viewer_comic", "src/ra8_viewer_comic.zig", api_mod, null, target, optimize),
        .jof = addZigObject(b, "ra8_viewer_jof", "src/ra8_viewer_jof.zig", api_mod, null, target, optimize),
        .reflow = addZigObject(b, "ra8_viewer_reflow", "src/ra8_viewer_reflow.zig", api_mod, null, target, optimize),
        .view_stub = addZigObject(b, "ra8_viewer_view_stub", "src/ra8_viewer_view_stub.zig", api_mod, null, target, optimize),
        .host_fd = addZigObject(b, "ra8_viewer_host_fd", "src/ra8_viewer_host_fd.zig", api_mod, posix_mod, target, optimize),
        .ppm = addZigObject(b, "ra8_viewer_ppm", "src/ra8_viewer_ppm.zig", api_mod, posix_mod, target, optimize),
        .main = addZigObject(b, "ra8_viewer_main", "src/main.zig", api_mod, posix_mod, target, optimize),
    };
}

fn addViewerTests(
    b: *std.Build,
    exe: *std.Build.Step.Compile,
    objs: ViewerObjects,
    api_mod: *std.Build.Module,
    posix_mod: *std.Build.Module,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) [5]*std.Build.Step.Compile {
    const host_reader_objs = [_]*std.Build.Step.Compile{ objs.reader, objs.host_fd, objs.comic, objs.jof, objs.reflow, objs.ppm };
    const portable_objs = [_]*std.Build.Step.Compile{ objs.reader, objs.comic, objs.jof, objs.reflow, objs.output };
    const output_objs = [_]*std.Build.Step.Compile{objs.output};

    const Unit = struct { name: []const u8, root_source_file: []const u8, objs: []const *std.Build.Step.Compile, sanitize_c: bool = true, is_exe: bool = false, with_posix: bool = false };
    const units = [_]Unit{
        .{ .name = "test_viewer_workspace", .root_source_file = "tests/viewer_workspace_test.zig", .objs = &host_reader_objs, .is_exe = true },
        .{ .name = "test_viewer_comic_workspace", .root_source_file = "tests/viewer_comic_workspace_test.zig", .objs = &host_reader_objs, .is_exe = true },
        .{ .name = "test_viewer_output", .root_source_file = "tests/viewer_output_test.zig", .objs = &output_objs, .with_posix = true },
        .{ .name = "test_viewer_reflow_workspace", .root_source_file = "tests/viewer_reflow_workspace_test.zig", .objs = &host_reader_objs, .sanitize_c = false },
        .{ .name = "test_viewer_portable_arena", .root_source_file = "tests/viewer_portable_arena_test.zig", .objs = &portable_objs, .sanitize_c = false },
    };

    const test_step = b.step("test", "Build and run rabook_viewer unit tests");
    var test_exes: [units.len]*std.Build.Step.Compile = undefined;
    for (units, 0..) |unit, i| {
        const test_exe = buildViewerUnit(b, unit.name, unit.root_source_file, unit.objs, unit.sanitize_c, unit.is_exe, unit.with_posix, api_mod, posix_mod, target, optimize);
        test_exes[i] = test_exe;
        b.installArtifact(test_exe);
    }
    test_step.dependOn(&b.addRunArtifact(test_exes[2]).step);
    test_step.dependOn(&b.addRunArtifact(test_exes[3]).step);
    test_step.dependOn(&b.addRunArtifact(test_exes[4]).step);
    const comic_test_run = b.addRunArtifact(test_exes[1]);
    comic_test_run.setCwd(b.path("."));
    comic_test_run.addArg("fixtures/sample.cbz");
    test_step.dependOn(&comic_test_run.step);

    const test_options = b.addOptions();
    test_options.addOptionPath("tool_exe", exe.getEmittedBin());
    test_options.addOptionPath("sample_cbz", b.path("fixtures/sample.cbz"));
    const ztest_mod = b.createModule(.{ .root_source_file = b.path("tests/rabook_viewer_test.zig"), .target = target, .optimize = optimize });
    ztest_mod.addOptions("tool_options", test_options);
    const ztest = b.addTest(.{ .root_module = ztest_mod });
    const run_ztest = b.addRunArtifact(ztest);
    ra8_build.configureHostTestRun(b, test_step, ztest, run_ztest);
    test_step.dependOn(&run_ztest.step);
    return test_exes;
}

fn buildViewerUnit(
    b: *std.Build,
    name: []const u8,
    root_source_file: []const u8,
    objs: []const *std.Build.Step.Compile,
    sanitize_c: bool,
    is_exe: bool,
    with_posix: bool,
    api_mod: *std.Build.Module,
    posix_mod: *std.Build.Module,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Step.Compile {
    if (std.mem.eql(u8, name, "test_viewer_portable_arena")) {
        const test_obj = addZigObject(b, "viewer_portable_arena_obj", root_source_file, api_mod, posix_mod, target, optimize);
        const tmod = b.createModule(.{ .target = target, .optimize = optimize, .sanitize_c = .off });
        tmod.link_libc = true;
        tmod.addObject(test_obj);
        for (objs) |obj| tmod.addObject(obj);
        linkZigLibs(b, tmod, target, optimize);
        return b.addExecutable(.{ .name = name, .root_module = tmod });
    }
    const tmod = b.createModule(.{
        .root_source_file = b.path(root_source_file),
        .target = target,
        .optimize = optimize,
        .sanitize_c = if (sanitize_c) null else .off,
    });
    tmod.link_libc = true;
    tmod.addImport("viewer_api", api_mod);
    if (with_posix) tmod.addImport("ra8_posix", posix_mod);
    for (objs) |obj| tmod.addObject(obj);
    linkZigLibs(b, tmod, target, optimize);
    return if (is_exe) b.addExecutable(.{ .name = name, .root_module = tmod }) else b.addTest(.{ .name = name, .root_module = tmod });
}

fn addViewerIntegrations(
    b: *std.Build,
    exe: *std.Build.Step.Compile,
    test_exes: [5]*std.Build.Step.Compile,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) void {
    const integration_step = b.step("integration", "Run the rabook_viewer integration suites");
    const ws_cmd = b.addSystemCommand(&.{ "bash", "tests/run_workspace_test.sh" });
    ws_cmd.setCwd(b.path("."));
    ws_cmd.addArtifactArg(test_exes[0]);
    ws_cmd.addArg("workspace_test");
    integration_step.dependOn(&ws_cmd.step);

    const corpus_cmd = b.addSystemCommand(&.{ "bash", "tests/run_corpus.sh" });
    corpus_cmd.setCwd(b.path("."));
    corpus_cmd.addArtifactArg(exe);
    integration_step.dependOn(&corpus_cmd.step);

    const surf_cmd = b.addSystemCommand(&.{ "sh", "tests/check_production_surface.sh" });
    surf_cmd.setCwd(b.path("."));
    surf_cmd.addArg(".");
    surf_cmd.addArtifactArg(exe);
    surf_cmd.addArtifactArg(b.dependency("fw_fonts", .{ .target = target, .optimize = optimize }).artifact("fw_fonts"));
    surf_cmd.addArtifactArg(test_exes[4]);
    integration_step.dependOn(&surf_cmd.step);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{ .preferred_optimize_mode = .ReleaseFast });
    const api_mod = createViewerApiModule(b, target, optimize);
    const posix_mod = b.dependency("ra8_posix", .{ .target = target, .optimize = optimize }).module("ra8_posix");
    const objs = buildViewerObjects(b, api_mod, posix_mod, target, optimize);

    const exe_mod = b.createModule(.{ .target = target, .optimize = optimize, .sanitize_c = .off });
    exe_mod.link_libc = true;
    linkZigLibs(b, exe_mod, target, optimize);
    inline for (.{ objs.main, objs.output, objs.reader, objs.host_fd, objs.comic, objs.jof, objs.reflow, objs.ppm, objs.view_stub }) |obj| {
        exe_mod.addObject(obj);
    }
    const exe = b.addExecutable(.{ .name = "rabook_viewer", .root_module = exe_mod });
    b.installArtifact(exe);

    const test_exes = addViewerTests(b, exe, objs, api_mod, posix_mod, target, optimize);
    addViewerIntegrations(b, exe, test_exes, target, optimize);
}
