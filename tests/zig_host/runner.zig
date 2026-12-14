// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Consolidated and standalone host C unit-test executable builders.
//!
//! Consolidated modules generate a lightweight C dispatcher (matching
//! `tests/cmake/module_main.c.in`) that forks once per logical test case so
//! per-test global state stays isolated while avoiding hundreds of redundant
//! static links. Standalone tests that require linker `--wrap=<sym>` flags are
//! linked through `zig cc` so every host test builds with zero external
//! toolchain dependency.

const std = @import("std");
const core_hal = @import("core_hal.zig");
const fs_glob = @import("fs_glob.zig");
const paths = @import("paths.zig");
const test_catalog = @import("test_catalog.zig");

pub const RunnerOptions = struct {
    target: std.Build.ResolvedTarget,
    c_optimize: std.lang.Optimize,
    zig_optimize: std.lang.Optimize = .safe,
    consolidate: bool,
    repo_root: []const u8,
};

fn compileExtraZigObject(
    b: *std.Build,
    opts: RunnerOptions,
    src: []const u8,
) *std.Build.Step.Compile {
    const zig_mod = b.createModule(.{
        .root_source_file = b.path(src),
        .target = opts.target,
        .optimize = opts.zig_optimize,
        .pic = true,
    });
    return b.addObject(.{
        .name = b.fmt("extra_zig_{s}", .{std.fs.path.stem(src)}),
        .root_module = zig_mod,
    });
}

fn addModuleExtraSource(
    b: *std.Build,
    mod: *std.Build.Module,
    opts: RunnerOptions,
    flags: []const []const u8,
    src: []const u8,
) void {
    if (std.mem.endsWith(u8, src, ".zig")) {
        mod.addObject(compileExtraZigObject(b, opts, src));
    } else {
        mod.addCSourceFile(.{ .file = b.path(src), .flags = flags });
    }
}

/// Wire all selected standard unit tests onto `build_step` and `run_step`.
/// Returns the number of logical tests wired.
pub fn wireStandardTests(
    b: *std.Build,
    bundle: core_hal.CoreHalBundle,
    entries: []const test_catalog.TestEntry,
    opts: RunnerOptions,
    build_step: *std.Build.Step,
    run_step: *std.Build.Step,
) usize {
    if (entries.len == 0) return 0;

    if (!opts.consolidate) {
        for (entries) |entry| {
            wireStandalone(b, bundle, entry, opts, build_step, run_step);
        }
        return entries.len;
    }

    // Group non-standalone entries by consolidated module name, preserving order.
    var mod_order: std.ArrayList([]const u8) = .empty;
    var mod_groups = std.StringHashMap(std.ArrayList(test_catalog.TestEntry)).init(b.allocator);

    for (entries) |entry| {
        if (entry.standalone or entry.wrap_symbols.len > 0) {
            wireStandalone(b, bundle, entry, opts, build_step, run_step);
            continue;
        }
        const gop = mod_groups.getOrPut(entry.module) catch @panic("OOM");
        if (!gop.found_existing) {
            gop.value_ptr.* = .empty;
            mod_order.append(b.allocator, entry.module) catch @panic("OOM");
        }
        gop.value_ptr.append(b.allocator, entry) catch @panic("OOM");
    }

    for (mod_order.items) |mod_name| {
        const group = mod_groups.get(mod_name).?.items;
        wireConsolidatedModule(b, bundle, mod_name, group, opts, build_step, run_step);
    }

    return entries.len;
}

fn wireStandalone(
    b: *std.Build,
    bundle: core_hal.CoreHalBundle,
    entry: test_catalog.TestEntry,
    opts: RunnerOptions,
    build_step: *std.Build.Step,
    run_step: *std.Build.Step,
) void {
    if (entry.wrap_symbols.len > 0) {
        wireWrappedStandalone(b, bundle, entry, opts, build_step, run_step);
        return;
    }

    const mod = b.createModule(.{
        .target = opts.target,
        .optimize = opts.c_optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    if (entry.unit_inc_dir) |inc| mod.addIncludePath(b.path(inc));
    for (entry.extra_include_dirs) |inc| mod.addIncludePath(b.path(inc));
    paths.addCommonIncludes(b, mod, bundle.esp_hosted);

    const flags = buildTestFlags(b, opts.repo_root, null, entry.extra_defines);
    mod.addCSourceFile(.{ .file = b.path(entry.source_path), .flags = flags });
    for (entry.extra_sources) |src| {
        addModuleExtraSource(b, mod, opts, flags, src);
    }

    const exe = b.addExecutable(.{
        .name = entry.name,
        .root_module = mod,
    });
    if (entry.needs_ra8_posix_test) {
        exe.root_module.linkLibrary(bundle.zig_archives.ra8_posix_test);
    } else if (entry.needs_ra8_posix) {
        exe.root_module.linkLibrary(bundle.zig_archives.ra8_posix);
    }
    bundle.attach(exe, opts.target);
    if (entry.needs_ra8p1_prefixed) {
        exe.root_module.linkLibrary(bundle.zig_archives.board_ra8p1_prefixed);
    }
    if (entry.needs_fw_os_support) {
        exe.root_module.linkLibrary(bundle.support_fw_os);
    }
    if (entry.needs_fw_if_fs_support) {
        exe.root_module.linkLibrary(bundle.support_fw_if_fs);
    }

    build_step.dependOn(&exe.step);
    const run = b.addRunArtifact(exe);
    run_step.dependOn(&run.step);
}

/// Compile a standalone test into an object and link with `zig cc -Wl,--wrap=...`.
fn wireWrappedStandalone(
    b: *std.Build,
    bundle: core_hal.CoreHalBundle,
    entry: test_catalog.TestEntry,
    opts: RunnerOptions,
    build_step: *std.Build.Step,
    run_step: *std.Build.Step,
) void {
    const obj_mod = b.createModule(.{
        .target = opts.target,
        .optimize = opts.c_optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    if (entry.unit_inc_dir) |inc| obj_mod.addIncludePath(b.path(inc));
    for (entry.extra_include_dirs) |inc| obj_mod.addIncludePath(b.path(inc));
    paths.addCommonIncludes(b, obj_mod, bundle.esp_hosted);

    const flags = buildTestFlags(b, opts.repo_root, null, entry.extra_defines);
    obj_mod.addCSourceFile(.{ .file = b.path(entry.source_path), .flags = flags });
    var extra_zig_objs: std.ArrayList(*std.Build.Step.Compile) = .empty;
    for (entry.extra_sources) |src| {
        if (std.mem.endsWith(u8, src, ".zig")) {
            extra_zig_objs.append(b.allocator, compileExtraZigObject(b, opts, src)) catch @panic("OOM");
        } else {
            obj_mod.addCSourceFile(.{ .file = b.path(src), .flags = flags });
        }
    }

    const test_obj = b.addObject(.{
        .name = b.fmt("{s}_obj", .{entry.name}),
        .root_module = obj_mod,
    });

    const link_cmd = b.addSystemCommand(&.{ b.graph.zig_exe, "cc" });
    if (opts.target.result.os.tag == .linux) {
        link_cmd.addArgs(&.{ "-no-pie", "-Wl,--image-base=0x70000000" });
    }
    for (entry.wrap_symbols) |sym| {
        link_cmd.addArg(b.fmt("-Wl,--wrap={s}", .{sym}));
    }
    link_cmd.addArg("-o");
    const out_bin = link_cmd.addOutputFileArg(entry.name);
    link_cmd.addArtifactArg(test_obj);
    for (extra_zig_objs.items) |zobj| {
        link_cmd.addArtifactArg(zobj);
    }
    link_cmd.addArtifactArg(bundle.fake_mmap_obj);
    for (bundle.fixture_objs) |fobj| link_cmd.addArtifactArg(fobj);
    if (opts.target.result.os.tag == .linux) {
        link_cmd.addArg("-Wl,--start-group");
    }
    if (bundle.lib) |lib| link_cmd.addArtifactArg(lib);
    if (entry.needs_ra8_posix_test) {
        link_cmd.addArtifactArg(bundle.zig_archives.ra8_posix_test);
    } else if (entry.needs_ra8_posix) {
        link_cmd.addArtifactArg(bundle.zig_archives.ra8_posix);
    }
    link_cmd.addArtifactArg(bundle.mocks_lib);
    if (entry.needs_fw_os_support) {
        link_cmd.addArtifactArg(bundle.support_fw_os);
    }
    if (entry.needs_fw_if_fs_support) {
        link_cmd.addArtifactArg(bundle.support_fw_if_fs);
    }
    if (entry.needs_ra8p1_prefixed) {
        link_cmd.addArtifactArg(bundle.zig_archives.board_ra8p1_prefixed);
    }
    for (bundle.zig_archives.standard) |archive| {
        link_cmd.addArtifactArg(archive);
    }
    if (opts.target.result.os.tag == .linux) {
        link_cmd.addArg("-Wl,--end-group");
    }
    link_cmd.addArg("-lm");

    build_step.dependOn(&link_cmd.step);

    const run_cmd = std.Build.Step.Run.create(b, b.fmt("run {s}", .{entry.name}));
    run_cmd.addFileArg(out_bin);
    run_step.dependOn(&run_cmd.step);
}

fn wireConsolidatedModule(
    b: *std.Build,
    bundle: core_hal.CoreHalBundle,
    mod_name: []const u8,
    group: []const test_catalog.TestEntry,
    opts: RunnerOptions,
    build_step: *std.Build.Step,
    run_step: *std.Build.Step,
) void {
    const main_src = generateModuleMain(b, mod_name, group);
    const wf = b.addWriteFiles();
    const main_file = wf.add(b.fmt("{s}_main.c", .{mod_name}), main_src);

    const mod = b.createModule(.{
        .target = opts.target,
        .optimize = opts.c_optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });

    // Collect deduplicated extra include dirs and extra sources for the module.
    var seen_incs = std.StringHashMap(void).init(b.allocator);
    var seen_srcs = std.StringHashMap(void).init(b.allocator);

    for (group) |entry| {
        if (entry.unit_inc_dir) |inc| {
            if (!seen_incs.contains(inc)) {
                seen_incs.put(inc, {}) catch @panic("OOM");
                mod.addIncludePath(b.path(inc));
            }
        }
        for (entry.extra_include_dirs) |inc| {
            if (!seen_incs.contains(inc)) {
                seen_incs.put(inc, {}) catch @panic("OOM");
                mod.addIncludePath(b.path(inc));
            }
        }
    }
    paths.addCommonIncludes(b, mod, bundle.esp_hosted);

    const base_flags = buildTestFlags(b, opts.repo_root, null, &.{});
    mod.addCSourceFile(.{ .file = main_file, .flags = base_flags });

    for (group) |entry| {
        const entry_sym = b.fmt("-Dmain=ra8_test_entry_{s}", .{entry.name});
        const t_flags = buildTestFlags(b, opts.repo_root, entry_sym, entry.extra_defines);
        mod.addCSourceFile(.{ .file = b.path(entry.source_path), .flags = t_flags });

        for (entry.extra_sources) |src| {
            if (!seen_srcs.contains(src)) {
                seen_srcs.put(src, {}) catch @panic("OOM");
                addModuleExtraSource(b, mod, opts, base_flags, src);
            }
        }
    }

    const exe = b.addExecutable(.{
        .name = mod_name,
        .root_module = mod,
    });
    var linked_fw_os = false;
    var linked_fw_if_fs = false;
    for (group) |entry| {
        if (entry.needs_fw_os_support and !linked_fw_os) {
            linked_fw_os = true;
            exe.root_module.linkLibrary(bundle.support_fw_os);
        }
        if (entry.needs_fw_if_fs_support and !linked_fw_if_fs) {
            linked_fw_if_fs = true;
            exe.root_module.linkLibrary(bundle.support_fw_if_fs);
        }
    }
    bundle.attach(exe, opts.target);

    build_step.dependOn(&exe.step);
    const run = b.addRunArtifact(exe);
    run.addArg("--all");
    run_step.dependOn(&run.step);
}

fn buildTestFlags(
    b: *std.Build,
    repo_root: []const u8,
    main_rename: ?[]const u8,
    extra_defines: []const []const u8,
) []const []const u8 {
    var flags: std.ArrayList([]const u8) = .empty;
    flags.appendSlice(b.allocator, &paths.unit_test_c_flags) catch @panic("OOM");
    flags.append(b.allocator, b.fmt("-DRA8_TEST_REPO_ROOT=\"{s}\"", .{repo_root})) catch @panic("OOM");
    if (main_rename) |rename| {
        flags.append(b.allocator, rename) catch @panic("OOM");
    }
    flags.appendSlice(b.allocator, extra_defines) catch @panic("OOM");
    return flags.toOwnedSlice(b.allocator) catch @panic("OOM");
}

fn generateModuleMain(
    b: *std.Build,
    mod_name: []const u8,
    group: []const test_catalog.TestEntry,
) []const u8 {
    var out: std.ArrayList(u8) = .empty;

    out.print(b.allocator,
        \\/* Auto-generated consolidated host unit-test runner for {s}. */
        \\#define _POSIX_C_SOURCE 200809L
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include <sys/types.h>
        \\#include <sys/wait.h>
        \\#include <unistd.h>
        \\
        \\
    , .{mod_name}) catch @panic("OOM");

    for (group) |entry| {
        out.print(b.allocator, "int ra8_test_entry_{s}(void);\n", .{entry.name}) catch @panic("OOM");
    }

    out.appendSlice(b.allocator,
        \\
        \\typedef struct {
        \\  const char* name;
        \\  int (*fn)(void);
        \\} ra8_mod_test_t;
        \\
        \\static const ra8_mod_test_t k_ra8_mod_tests[] = {
        \\
    ) catch @panic("OOM");

    for (group) |entry| {
        out.print(b.allocator, "  {{\"{s}\", ra8_test_entry_{s}}},\n", .{ entry.name, entry.name }) catch @panic("OOM");
    }

    out.appendSlice(b.allocator,
        \\};
        \\
        \\static int run_one_forked(const ra8_mod_test_t* t)
        \\{
        \\  fflush(stdout);
        \\  fflush(stderr);
        \\  pid_t pid = fork();
        \\  if (pid < 0) {
        \\    perror("fork");
        \\    return 1;
        \\  }
        \\  if (pid == 0) {
        \\    _exit(t->fn());
        \\  }
        \\  int status = 0;
        \\  if (waitpid(pid, &status, 0) < 0) {
        \\    perror("waitpid");
        \\    return 1;
        \\  }
        \\  if (WIFEXITED(status)) {
        \\    return WEXITSTATUS(status);
        \\  }
        \\  return 1;
        \\}
        \\
        \\int main(int argc, char** argv)
        \\{
        \\  const size_t count = sizeof(k_ra8_mod_tests) / sizeof(k_ra8_mod_tests[0]);
        \\  if (argc >= 2 && strcmp(argv[1], "--list") == 0) {
        \\    for (size_t i = 0; i < count; ++i) {
        \\      puts(k_ra8_mod_tests[i].name);
        \\    }
        \\    return 0;
        \\  }
        \\  if (argc >= 3 && strcmp(argv[1], "--test") == 0) {
        \\    for (size_t i = 0; i < count; ++i) {
        \\      if (strcmp(argv[2], k_ra8_mod_tests[i].name) == 0) {
        \\        return k_ra8_mod_tests[i].fn();
        \\      }
        \\    }
        \\    fprintf(stderr, "unknown test: %s\n", argv[2]);
        \\    return 2;
        \\  }
        \\  if (argc == 1 || (argc >= 2 && strcmp(argv[1], "--all") == 0)) {
        \\    for (size_t i = 0; i < count; ++i) {
        \\      int rc = run_one_forked(&k_ra8_mod_tests[i]);
        \\      if (rc != 0) {
        \\        fprintf(stderr, "[FAIL] %s (rc=%d)\n", k_ra8_mod_tests[i].name, rc);
        \\        return rc;
        \\      }
        \\    }
        \\    return 0;
        \\  }
        \\  fprintf(stderr, "usage: %s [--list | --all | --test <name>]\n", argv[0]);
        \\  return 2;
        \\}
        \\
    ) catch @panic("OOM");

    return out.toOwnedSlice(b.allocator) catch @panic("OOM");
}
