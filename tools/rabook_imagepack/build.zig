//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! tools/rabook_imagepack -- pure-Zig host build of the single-file converter /
//! inspector for the first-party content container formats.
//!
//!   zig build --prefix build
//!   ./build/bin/rabook_imagepack convert --format jof --in page.jpg --out page.jof

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

const Deps = struct {
    fmt_lib: *std.Build.Step.Compile,
    webp_lib: *std.Build.Step.Compile,
    imgdec_lib: *std.Build.Step.Compile,
    mem_lib: *std.Build.Step.Compile,
    mem_mod: *std.Build.Module,
    jpeg_lib: *std.Build.Step.Compile,
    core_lib: *std.Build.Step.Compile,
    core_mod: *std.Build.Module,
    arch_lib: *std.Build.Step.Compile,
    jof_lib: *std.Build.Step.Compile,
    compress_lib: *std.Build.Step.Compile,
    compress_mod: *std.Build.Module,
    miniz_lib: *std.Build.Step.Compile,
    book_lib: *std.Build.Step.Compile,
    book_mod: *std.Build.Module,
    rabook_compile_lib: *std.Build.Step.Compile,
    rabook_compile_mod: *std.Build.Module,
    rabook_compile_fixture_mod: *std.Build.Module,
};

fn linkEngineDeps(
    mod: *std.Build.Module,
    deps: Deps,
    with_webp: bool,
    with_rabook: bool,
) void {
    mod.addImport("fw_core", deps.core_mod);
    mod.addImport("fw_mem", deps.mem_mod);
    if (with_rabook) {
        mod.linkLibrary(deps.rabook_compile_lib);
        mod.addImport("fw_book", deps.book_mod);
        mod.addImport("fw_compress", deps.compress_mod);
        mod.addImport("fw_rabook_compile", deps.rabook_compile_mod);
        mod.addImport("rabook_compile_test_fixture", deps.rabook_compile_fixture_mod);
    }
    mod.linkLibrary(deps.fmt_lib);
    if (with_webp) mod.linkLibrary(deps.webp_lib);
    mod.linkLibrary(deps.imgdec_lib);
    mod.linkLibrary(deps.jpeg_lib);
    mod.linkLibrary(deps.jof_lib);
    mod.linkLibrary(deps.compress_lib);
    mod.linkLibrary(deps.miniz_lib);
    mod.linkLibrary(deps.book_lib);
    mod.linkLibrary(deps.mem_lib);
    mod.linkLibrary(deps.core_lib);
    mod.linkLibrary(deps.arch_lib);
}

fn buildDeps(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) Deps {
    const core_dep = b.dependency("fw_core", .{ .target = target, .optimize = optimize });
    const mem_dep = b.dependency("fw_mem", .{ .target = target, .optimize = optimize });
    const compress_dep = b.dependency("fw_compress", .{ .target = target, .optimize = optimize });
    const book_dep = b.dependency("fw_book", .{ .target = target, .optimize = optimize });
    const rabook_dep = b.dependency("fw_rabook_compile", .{ .target = target, .optimize = optimize });
    return .{
        .fmt_lib = b.dependency("fw_fmt", .{ .target = target, .optimize = optimize }).artifact("fw_fmt"),
        .webp_lib = b.dependency("fw_webp", .{ .target = target, .optimize = optimize }).artifact("fw_webp"),
        .imgdec_lib = b.dependency("fw_imgdec", .{ .target = target, .optimize = optimize }).artifact("fw_imgdec"),
        .mem_lib = mem_dep.artifact("fw_mem"),
        .mem_mod = mem_dep.module("fw_mem"),
        .jpeg_lib = b.dependency("fw_jpeg", .{ .target = target, .optimize = optimize }).artifact("fw_jpeg"),
        .core_lib = core_dep.artifact("fw_core_zig"),
        .core_mod = core_dep.module("fw_core"),
        .arch_lib = b.dependency("fw_arch_armv8m", .{ .target = target, .optimize = optimize }).artifact("fw_arch_armv8m"),
        .jof_lib = b.dependency("fw_jof", .{ .target = target, .optimize = optimize }).artifact("fw_jof"),
        .compress_lib = compress_dep.artifact("fw_compress"),
        .compress_mod = compress_dep.module("fw_compress"),
        .miniz_lib = compress_dep.artifact("miniz"),
        .book_lib = book_dep.artifact("fw_book"),
        .book_mod = book_dep.module("fw_book"),
        .rabook_compile_lib = rabook_dep.artifact("fw_rabook_compile"),
        .rabook_compile_mod = rabook_dep.module("fw_rabook_compile"),
        .rabook_compile_fixture_mod = rabook_dep.module("rabook_compile_test_fixture"),
    };
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{ .preferred_optimize_mode = .ReleaseFast });
    const deps = buildDeps(b, target, optimize);

    const fmt_stream_mod = b.createModule(.{
        .root_source_file = b.path("src/fmt_stream.zig"),
        .target = target,
        .optimize = optimize,
    });
    fmt_stream_mod.addImport("fw_core", deps.core_mod);
    fmt_stream_mod.addImport("fw_mem", deps.mem_mod);

    const internal_types_mod = b.createModule(.{
        .root_source_file = b.path("src/internal_types.zig"),
        .target = target,
        .optimize = optimize,
    });
    internal_types_mod.addImport("fw_core", deps.core_mod);
    internal_types_mod.addImport("fmt_stream", fmt_stream_mod);

    const mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .sanitize_c = .off,
    });
    mod.link_libc = true;
    mod.addImport("fmt_stream", fmt_stream_mod);
    mod.addImport("internal_types", internal_types_mod);
    linkEngineDeps(mod, deps, true, false);
    const exe = b.addExecutable(.{ .name = "rabook_imagepack", .root_module = mod });
    b.installArtifact(exe);

    const host_fd_mod = b.createModule(.{
        .root_source_file = b.path("src/ra8_fmt_host_fd.zig"),
        .target = target,
        .optimize = optimize,
        .sanitize_c = .off,
    });
    host_fd_mod.link_libc = true;
    host_fd_mod.addImport("fw_core", deps.core_mod);
    host_fd_mod.addImport("fmt_stream", fmt_stream_mod);
    host_fd_mod.addImport("internal_types", internal_types_mod);
    const rabook_fixture_exe = addImagepackTests(b, target, optimize, deps, fmt_stream_mod, internal_types_mod, host_fd_mod);
    addImagepackIntegrations(b, exe, rabook_fixture_exe);
}

fn addImagepackTests(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    deps: anytype,
    fmt_stream_mod: *std.Build.Module,
    internal_types_mod: *std.Build.Module,
    host_fd_mod: *std.Build.Module,
) ?*std.Build.Step.Compile {
    const test_step = b.step("test", "Run the rabook_imagepack unit tests");
    {
        const zig_test_mod = b.createModule(.{ .root_source_file = b.path("tests/rabook_imagepack_test.zig"), .target = target, .optimize = optimize });
        const zig_tests = b.addTest(.{ .root_module = zig_test_mod });
        const run_zig_tests = b.addRunArtifact(zig_tests);
        run_zig_tests.setCwd(b.path("."));
        ra8_build.configureHostTestRun(b, test_step, zig_tests, run_zig_tests);
        test_step.dependOn(&run_zig_tests.step);
        const report_inline_mod = b.createModule(.{
            .root_source_file = b.path("src/ra8_fmt_portable_report.zig"),
            .target = target,
            .optimize = optimize,
        });
        report_inline_mod.addImport("fmt_stream", fmt_stream_mod);
        const report_inline_test = b.addTest(.{ .root_module = report_inline_mod });
        const run_report_inline = b.addRunArtifact(report_inline_test);
        ra8_build.configureHostTestRun(b, test_step, report_inline_test, run_report_inline);
        test_step.dependOn(&run_report_inline.step);
    }

    const ZigUnit = struct { name: []const u8, root_source_file: []const u8, with_host_fd: bool = false, webp: bool, rabook: bool = false, is_exe: bool = false };
    const zig_units = [_]ZigUnit{
        .{ .name = "test_ra8_fmt_stream_inspect", .root_source_file = "tests/ra8_fmt_stream_inspect_test.zig", .webp = true },
        .{ .name = "test_ra8_fmt_host_fd", .root_source_file = "tests/ra8_fmt_host_fd_test.zig", .with_host_fd = true, .webp = false },
        .{ .name = "test_ra8_fmt_stream_convert", .root_source_file = "tests/ra8_fmt_stream_convert_test.zig", .with_host_fd = true, .webp = true },
        .{ .name = "test_ra8_fmt_stream_verify", .root_source_file = "tests/ra8_fmt_stream_verify_test.zig", .webp = true },
        .{ .name = "test_ra8_fmt_stream_rabook", .root_source_file = "tests/ra8_fmt_stream_rabook_test.zig", .webp = true, .rabook = true, .is_exe = true },
    };

    var rabook_fixture_exe: ?*std.Build.Step.Compile = null;
    for (zig_units) |zunit| {
        const tmod = b.createModule(.{ .root_source_file = b.path(zunit.root_source_file), .target = target, .optimize = optimize, .link_libc = true });
        tmod.addImport("fmt_stream", fmt_stream_mod);
        if (zunit.with_host_fd) {
            tmod.addImport("internal_types", internal_types_mod);
            tmod.addImport("host_fd", host_fd_mod);
        }
        linkEngineDeps(tmod, deps, zunit.webp, zunit.rabook);
        const artifact = if (zunit.is_exe) b.addExecutable(.{ .name = zunit.name, .root_module = tmod }) else b.addTest(.{ .name = zunit.name, .root_module = tmod });
        if (std.mem.eql(u8, zunit.name, "test_ra8_fmt_stream_rabook")) rabook_fixture_exe = artifact;
        b.installArtifact(artifact);
        const run_z = b.addRunArtifact(artifact);
        run_z.setCwd(b.path("."));
        if (!zunit.is_exe) ra8_build.configureHostTestRun(b, test_step, artifact, run_z);
        test_step.dependOn(&run_z.step);
    }
    return rabook_fixture_exe;
}

fn addImagepackIntegrations(b: *std.Build, exe: *std.Build.Step.Compile, rabook_fixture_exe: ?*std.Build.Step.Compile) void {
    const integration_step = b.step("integration", "Run the rabook_imagepack integration suites");
    const integration_specs = [_]struct { script: []const u8, arg2_is_fixture: bool }{
        .{ .script = "tests/rabook_inspect_integration.sh", .arg2_is_fixture = true },
        .{ .script = "tests/convert_integration.sh", .arg2_is_fixture = false },
        .{ .script = "tests/verify_integration.sh", .arg2_is_fixture = false },
    };
    for (integration_specs) |spec| {
        const cmd = b.addSystemCommand(&.{ "sh", spec.script });
        cmd.setCwd(b.path("."));
        cmd.addArtifactArg(exe);
        if (spec.arg2_is_fixture) cmd.addArtifactArg(rabook_fixture_exe.?) else cmd.addArg("../..");
        integration_step.dependOn(&cmd.step);
    }
    const surf = b.addSystemCommand(&.{ "sh", "tests/check_production_surface.sh" });
    surf.setCwd(b.path("."));
    surf.addArg(".");
    surf.addArtifactArg(exe);
    integration_step.dependOn(&surf.step);
}
