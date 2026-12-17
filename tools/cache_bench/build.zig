//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! tools/cache_bench -- host build of the eviction benchmark and the
//! block/frame-size sweep. The sweep drives the REAL fw_vmem/ra8_vsource
//! page cache and the REAL book_chunked RBKC reader.
//!
//!   zig build --prefix build
//!   ./build/bin/cache_bench --sweep-block

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

const CommonDeps = struct {
    core_mod: *std.Build.Module,
    mem_mod: *std.Build.Module,
    internal_types_mod: *std.Build.Module,
    mem_lib: *std.Build.Step.Compile,
    book_lib: *std.Build.Step.Compile,
    miniz_lib: *std.Build.Step.Compile,
};

fn configureEngineConsumer(mod: *std.Build.Module, deps: CommonDeps) void {
    mod.addImport("fw_core", deps.core_mod);
    mod.addImport("fw_mem", deps.mem_mod);
    mod.addImport("internal_types", deps.internal_types_mod);
    mod.link_libc = true;
    mod.linkLibrary(deps.mem_lib);
    mod.linkLibrary(deps.book_lib);
    mod.linkLibrary(deps.miniz_lib);
}

fn addTests(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    deps: CommonDeps,
    engine_obj: *std.Build.Step.Compile,
    exe: *std.Build.Step.Compile,
) void {
    const tmod = b.createModule(.{
        .root_source_file = b.path("tests/cache_bench_contract_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    configureEngineConsumer(tmod, deps);
    tmod.addObject(engine_obj);
    const contract_tests = b.addTest(.{ .name = "test_cache_bench", .root_module = tmod });
    const run_test = b.addRunArtifact(contract_tests);
    const test_step = b.step("test", "Run the cache_bench contract tests");
    ra8_build.configureHostTestRun(b, test_step, contract_tests, run_test);
    test_step.dependOn(&run_test.step);

    const test_options = b.addOptions();
    test_options.addOptionPath("tool_exe", exe.getEmittedBin());
    const ztest_mod = b.createModule(.{
        .root_source_file = b.path("tests/cache_bench_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    ztest_mod.addOptions("tool_options", test_options);
    const ztest = b.addTest(.{ .root_module = ztest_mod });
    const run_ztest = b.addRunArtifact(ztest);
    ra8_build.configureHostTestRun(b, test_step, ztest, run_ztest);
    test_step.dependOn(&run_ztest.step);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{ .preferred_optimize_mode = .ReleaseFast });

    const core_dep = b.dependency("fw_core", .{ .target = target, .optimize = optimize });
    const mem_dep = b.dependency("fw_mem", .{ .target = target, .optimize = optimize });
    const internal_types_mod = b.createModule(.{
        .root_source_file = b.path("src/internal_types.zig"),
        .target = target,
        .optimize = optimize,
    });
    internal_types_mod.addImport("fw_core", core_dep.module("fw_core"));
    internal_types_mod.addImport("fw_mem", mem_dep.module("fw_mem"));

    const deps = CommonDeps{
        .core_mod = core_dep.module("fw_core"),
        .mem_mod = mem_dep.module("fw_mem"),
        .internal_types_mod = internal_types_mod,
        .mem_lib = mem_dep.artifact("fw_mem"),
        .book_lib = b.dependency("fw_book", .{ .target = target, .optimize = optimize }).artifact("fw_book"),
        .miniz_lib = b.dependency("fw_compress", .{ .target = target, .optimize = optimize }).artifact("miniz"),
    };

    const engine_mod = b.createModule(.{
        .root_source_file = b.path("src/cache_bench.zig"),
        .target = target,
        .optimize = optimize,
    });
    configureEngineConsumer(engine_mod, deps);
    const engine_obj = b.addObject(.{ .name = "cache_bench_engine", .root_module = engine_mod });

    const mod = b.createModule(.{
        .root_source_file = b.path("src/cache_bench_report.zig"),
        .target = target,
        .optimize = optimize,
    });
    configureEngineConsumer(mod, deps);
    mod.addObject(engine_obj);
    const exe = b.addExecutable(.{ .name = "cache_bench", .root_module = mod });
    b.installArtifact(exe);

    addTests(b, target, optimize, deps, engine_obj, exe);
}
