//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig build graph for `libs/core/ra8_posix` (`ra8_posix`): confined POSIX filesystem,
//! raw-descriptor byte stream backend, and host runtime composition.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

fn wireZigDeps(
    mod: *std.Build.Module,
    if_dep: *std.Build.Dependency,
    io_dep: *std.Build.Dependency,
    mem_dep: *std.Build.Dependency,
    core_dep: *std.Build.Dependency,
) void {
    mod.addImport("fw_if_api", if_dep.module("fw_if_api"));
    mod.addImport("ra8_io", io_dep.module("ra8_io"));
    mod.addImport("fw_mem", mem_dep.module("fw_mem"));
    mod.addImport("fw_core", core_dep.module("fw_core"));
}

fn addUnitObjects(
    b: *std.Build,
    library: *std.Build.Step.Compile,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    if_dep: *std.Build.Dependency,
    io_dep: *std.Build.Dependency,
    mem_dep: *std.Build.Dependency,
    core_dep: *std.Build.Dependency,
    options_mod: *std.Build.Module,
) void {
    const units = [_]struct { name: []const u8, path: []const u8 }{
        .{ .name = "ra8_posix_io_stream", .path = "src/io_stream_posix.zig" },
        .{ .name = "ra8_posix_fs", .path = "src/fs_posix_entry.zig" },
        .{ .name = "ra8_posix_host", .path = "src/host.zig" },
    };
    for (units) |unit| {
        const mod = b.createModule(.{
            .root_source_file = b.path(unit.path),
            .target = target,
            .optimize = optimize,
            .pic = true,
            .link_libc = true,
        });
        wireZigDeps(mod, if_dep, io_dep, mem_dep, core_dep);
        mod.addImport("build_options", options_mod);
        const object = b.addObject(.{ .name = unit.name, .root_module = mod });
        object.bundle_compiler_rt = false;
        object.link_function_sections = true;
        object.link_data_sections = true;
        library.root_module.addObject(object);
    }
}

fn addPosixTestStep(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    posix_api_mod: *std.Build.Module,
    options_mod: *std.Build.Module,
    library: *std.Build.Step.Compile,
    if_lib: *std.Build.Step.Compile,
    mem_lib: *std.Build.Step.Compile,
    core_lib: *std.Build.Step.Compile,
) void {
    const test_mod = b.createModule(.{
        .root_source_file = b.path("src/posix_api.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    test_mod.addImport("fw_if_api", posix_api_mod.import_table.get("fw_if_api").?);
    test_mod.addImport("ra8_io", posix_api_mod.import_table.get("ra8_io").?);
    test_mod.addImport("fw_mem", posix_api_mod.import_table.get("fw_mem").?);
    test_mod.addImport("fw_core", posix_api_mod.import_table.get("fw_core").?);
    test_mod.addImport("build_options", options_mod);
    const posix_tests = b.addTest(.{ .root_module = test_mod });
    test_mod.linkLibrary(library);
    test_mod.linkLibrary(if_lib);
    test_mod.linkLibrary(mem_lib);
    test_mod.linkLibrary(core_lib);

    const common_inline_mod = b.createModule(.{
        .root_source_file = b.path("src/fs_posix_common.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    common_inline_mod.addImport("fw_if_api", posix_api_mod.import_table.get("fw_if_api").?);
    common_inline_mod.addImport("ra8_io", posix_api_mod.import_table.get("ra8_io").?);
    common_inline_mod.addImport("fw_mem", posix_api_mod.import_table.get("fw_mem").?);
    common_inline_mod.addImport("fw_core", posix_api_mod.import_table.get("fw_core").?);
    common_inline_mod.addImport("build_options", options_mod);
    const common_inline_tests = b.addTest(.{ .root_module = common_inline_mod });

    const run_tests = b.addRunArtifact(posix_tests);
    const test_step = b.step("test", "Run Zig libs/core/ra8_posix tests");
    test_step.dependOn(&b.addRunArtifact(common_inline_tests).step);
    test_step.dependOn(&run_tests.step);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const posix_test = b.option(bool, "posix_test", "Enable raw POSIX white-box directory-reader seam") orelse false;

    const options = b.addOptions();
    options.addOption(bool, "posix_test", posix_test);
    const options_mod = options.createModule();

    const if_dep = b.dependency("ra8_if", .{ .target = target, .optimize = optimize });
    const io_dep = b.dependency("ra8_io", .{ .target = target, .optimize = optimize });
    const mem_dep = b.dependency("fw_mem", .{ .target = target, .optimize = optimize });
    const core_dep = b.dependency("fw_core", .{ .target = target, .optimize = optimize });

    const if_lib = if_dep.artifact("if");
    const mem_lib = mem_dep.artifact("fw_mem");
    const core_lib = core_dep.artifact("fw_core");

    const posix_api_mod = b.addModule("ra8_posix", .{
        .root_source_file = b.path("src/posix_api.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    wireZigDeps(posix_api_mod, if_dep, io_dep, mem_dep, core_dep);
    posix_api_mod.addImport("build_options", options_mod);

    const root_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const library = b.addLibrary(.{
        .name = "ra8_posix",
        .linkage = .static,
        .root_module = root_mod,
    });
    library.bundle_compiler_rt = false;
    library.link_function_sections = true;
    library.link_data_sections = true;

    addUnitObjects(b, library, target, optimize, if_dep, io_dep, mem_dep, core_dep, options_mod);
    b.installArtifact(library);
    addPosixTestStep(b, target, optimize, posix_api_mod, options_mod, library, if_lib, mem_lib, core_lib);
    const fs_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
        .cpu_features_add = std.Target.arm.featureSet(&.{.fp_armv8d16sp}),
    });
    const fs_opts = b.addOptions();
    fs_opts.addOption(bool, "posix_test", false);
    const fs_io_mod = b.dependency("ra8_io", .{ .target = fs_target, .optimize = .ReleaseSmall }).module("ra8_io");
    const fs_mem_mod = b.dependency("fw_mem", .{ .target = fs_target, .optimize = .ReleaseSmall }).module("fw_mem");
    const fs_core_mod = b.dependency("fw_core", .{ .target = fs_target, .optimize = .ReleaseSmall }).module("fw_core");
    const fs_if_api_mod = fs_io_mod.import_table.get("fw_if").?.import_table.get("fw_if_api").?;
    const fs_mod = b.createModule(.{
        .root_source_file = b.path("src/posix_api.zig"),
        .target = fs_target,
        .optimize = .ReleaseSmall,
        .link_libc = false,
        .imports = &.{
            .{ .name = "fw_if_api", .module = fs_if_api_mod },
            .{ .name = "ra8_io", .module = fs_io_mod },
            .{ .name = "fw_mem", .module = fs_mem_mod },
            .{ .name = "fw_core", .module = fs_core_mod },
        },
    });
    fs_mod.addImport("build_options", fs_opts.createModule());
    addFreestandingCheck(b, "ra8_posix", fs_target, fs_mod);
}

fn addFreestandingCheck(
    b: *std.Build,
    name: []const u8,
    fs_target: std.Build.ResolvedTarget,
    target_mod: *std.Build.Module,
) void {
    const wf = b.addWriteFiles();
    const probe_src = wf.add("freestanding_probe.zig",
        \\const target_lib = @import("target_lib");
        \\
        \\fn isRuntimeType(comptime T: type) bool {
        \\    return switch (@typeInfo(T)) {
        \\        .type, .comptime_int, .comptime_float, .enum_literal, .undefined, .null => false,
        \\        else => true,
        \\    };
        \\}
        \\
        \\fn isRuntimeFn(comptime fn_info: @TypeOf(@typeInfo(fn () void).@"fn")) bool {
        \\    if (fn_info.is_generic) return false;
        \\    if (fn_info.attrs.@"callconv" == .@"inline") return false;
        \\    const ret = fn_info.return_type orelse return false;
        \\    if (!isRuntimeType(ret)) return false;
        \\    inline for (fn_info.param_types) |maybe_pt| {
        \\        const pt = maybe_pt orelse return false;
        \\        if (!isRuntimeType(pt)) return false;
        \\    }
        \\    return true;
        \\}
        \\
        \\fn refContainer(comptime T: type, comptime depth: usize) usize {
        \\    if (depth == 0) return 0;
        \\    const decls = switch (@typeInfo(T)) {
        \\        .@"struct" => |s| s.decl_names,
        \\        .@"union" => |u| u.decl_names,
        \\        .@"enum" => |e| e.decl_names,
        \\        .@"opaque" => |o| o.decl_names,
        \\        else => return 0,
        \\    };
        \\    var acc: usize = 0;
        \\    inline for (decls) |decl_name| {
        \\        if (comptime (decl_name.len == 10 and decl_name[0] == 't' and decl_name[4] == 'R') or
        \\            (decl_name.len == 8 and decl_name[0] == 't' and decl_name[4] == 'W')) continue;
        \\        const val = @field(T, decl_name);
        \\        const V = @TypeOf(val);
        \\        if (V == type) {
        \\            acc +%= refContainer(val, depth - 1);
        \\        } else {
        \\            switch (@typeInfo(V)) {
        \\                .@"fn" => |fn_info| {
        \\                    if (comptime isRuntimeFn(fn_info)) {
        \\                        acc ^= @intFromPtr(&@field(T, decl_name));
        \\                    }
        \\                },
        \\                else => {
        \\                    _ = &@field(T, decl_name);
        \\                },
        \\            }
        \\        }
        \\    }
        \\    return acc;
        \\}
        \\
        \\export fn _freestanding_probe() callconv(.c) usize {
        \\    @setEvalBranchQuota(500_000);
        \\    return refContainer(target_lib, 4);
        \\}
        \\
    );
    const probe_mod = b.createModule(.{
        .root_source_file = probe_src,
        .target = fs_target,
        .optimize = .ReleaseSmall,
        .unwind_tables = .none,
        .imports = &.{.{ .name = "target_lib", .module = target_mod }},
    });
    const obj = b.addObject(.{
        .name = b.fmt("{s}_freestanding_check", .{name}),
        .root_module = probe_mod,
    });
    obj.bundle_compiler_rt = false;
    _ = obj.getEmittedBin();
    const fs_step = b.step("freestanding-check", b.fmt("Verify {s} freestanding Cortex-M85 compilation", .{name}));
    fs_step.dependOn(&obj.step);
}
