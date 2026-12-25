//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root build-graph wiring for first-party host tools (`ra8_gen`, `ra8_dev`,
//! `ra8_ci_tools`, `ra8_emu_hil`, `ra8_dfu_tool`), standalone `tools/*`
//! aggregation (`zig build tools`), and host test graph forwarding.

const std = @import("std");
const host_graph = @import("../tests/zig_host/graph.zig");

pub const host_tests = struct {
    pub const shard = @import("../tests/zig_host/shard.zig");
    pub const affected = @import("../tests/zig_host/affected.zig");
    pub const step_description = host_graph.step_description;

    pub fn add(
        b: *std.Build,
        step: *std.Build.Step,
        shard_filter: ?[]const u8,
        changed_filter: ?[]const u8,
    ) void {
        host_graph.add(b, step, shard_filter, changed_filter);
    }
};

pub const host_tools = struct {
    pub const step_description = "Build and test every developer tool with a build.zig";
    pub const ToolTarget = struct { name: []const u8, dir: []const u8 };

    pub const targets = [_]ToolTarget{
        .{ .name = "firmware_fingerprint", .dir = "tools/firmware_fingerprint" },
        .{ .name = "firmware_pipeline", .dir = "tools/firmware_pipeline" },
        .{ .name = "firmware_report", .dir = "tools/firmware_report" },
        .{ .name = "reg_gen", .dir = "tools/reg_gen" },
        .{ .name = "check_rtos_module_relocs", .dir = "tools/check_rtos_module_relocs" },
        .{ .name = "exfat_mkimage", .dir = "tools/exfat_mkimage" },
        .{ .name = "font_to_c", .dir = "tools/font_to_c" },
        .{ .name = "gen_jlink_w4", .dir = "tools/gen_jlink_w4" },
        .{ .name = "glyph_bench", .dir = "tools/glyph_bench" },
        .{ .name = "list_tests", .dir = "tools/list_tests" },
        .{ .name = "marian_zig_runner", .dir = "tools/marian_conv/zig_runner" },
        .{ .name = "merge_ihex", .dir = "tools/merge_ihex" },
        .{ .name = "mkfontimg", .dir = "tools/mkfontimg" },
        .{ .name = "translate_eval", .dir = "tools/translate_eval" },
        .{ .name = "translate_models", .dir = "tools/translate_models" },
        .{ .name = "host_ar", .dir = "tools/host_ar" },
    };

    pub fn add(b: *std.Build, tools_step: *std.Build.Step, tool_filter: ?[]const u8) void {
        var matched: usize = 0;
        for (targets) |entry| {
            if (tool_filter) |wanted| {
                if (!std.mem.eql(u8, wanted, entry.name) and !std.mem.eql(u8, wanted, entry.dir)) continue;
            }
            matched += 1;
            const cmd = b.addSystemCommand(&.{ b.graph.zig_exe, "build", "install", "test" });
            cmd.setName(b.fmt("tools {s}", .{entry.dir}));
            cmd.setCwd(b.path(entry.dir));
            tools_step.dependOn(&cmd.step);
        }
        if (tool_filter != null and matched == 0) {
            tools_step.dependOn(&b.addFail(b.fmt("ra8: -Dtool={s} is not in host_tools", .{tool_filter.?})).step);
        }
    }
};

pub const gen_tool_desc = "Build and install the native Zig generator tool (ra8_gen)";
pub const gen_check_desc = "Run native Zig generator checks (sbom, driver-status, bluenoise-mask, pinouts, chapter-map, atlas-verify)";
pub const dfu_step_desc = "Verify native Zig DFU signing, encryption, and slot-staging tool";

pub fn addGenTools(
    b: *std.Build,
    gen_tool_step: *std.Build.Step,
    gen_check_step: *std.Build.Step,
    zig_test_step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) void {
    const lib_mod = b.createModule(.{
        .root_source_file = b.path("tools/ra8_gen/src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const exe = b.addExecutable(.{
        .name = "ra8_gen",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/ra8_gen/src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    gen_tool_step.dependOn(&b.addInstallArtifact(exe, .{}).step);

    const check_cmds: []const []const []const u8 = &.{
        &.{ "sbom", "--selftest" },
        &.{ "sbom", "--check" },
        &.{ "driver-status", "--selftest" },
        &.{ "driver-status", "--check" },
        &.{ "bluenoise-mask", "--check" },
        &.{ "pinouts", "--selftest" },
        &.{ "pinouts", "--check" },
        &.{ "chapter-map", "--check" },
        &.{"atlas-verify"},
    };
    for (check_cmds) |argv| {
        const run = b.addRunArtifact(exe);
        for (argv) |a| run.addArg(a);
        gen_check_step.dependOn(&run.step);
    }
    const test_mod = b.createModule(.{
        .root_source_file = b.path("tools/ra8_gen/tests/core_gen.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "ra8_gen", .module = lib_mod }},
    });
    zig_test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_mod })).step);
}

fn addCliToolSuite(
    b: *std.Build,
    zig_test_step: *std.Build.Step,
    optimize: std.builtin.OptimizeMode,
    name: []const u8,
    dir: []const u8,
    test_file: []const u8,
    pass_tool_exe: bool,
) void {
    const host = b.graph.host;
    const lib_mod = b.createModule(.{
        .root_source_file = b.path(b.fmt("{s}/src/root.zig", .{dir})),
        .target = host,
        .optimize = optimize,
    });
    const exe = b.addExecutable(.{
        .name = name,
        .root_module = b.createModule(.{
            .root_source_file = b.path(b.fmt("{s}/src/main.zig", .{dir})),
            .target = host,
            .optimize = optimize,
            .imports = &.{.{ .name = name, .module = lib_mod }},
        }),
    });
    const test_mod = b.createModule(.{
        .root_source_file = b.path(b.fmt("{s}/{s}", .{ dir, test_file })),
        .target = host,
        .optimize = optimize,
        .imports = &.{.{ .name = name, .module = lib_mod }},
    });
    if (pass_tool_exe) {
        const opts = b.addOptions();
        opts.addOptionPath("tool_exe", exe.getEmittedBin());
        test_mod.addOptions("tool_options", opts);
    }
    const run_tests = b.addRunArtifact(b.addTest(.{ .root_module = test_mod }));
    run_tests.setCwd(b.path("."));
    zig_test_step.dependOn(&run_tests.step);

    const run_self = b.addRunArtifact(exe);
    run_self.addArg("--selftest");
    run_self.setCwd(b.path("."));
    run_self.expectExitCode(0);
    zig_test_step.dependOn(&run_self.step);
}

pub fn addCoreToolTests(b: *std.Build, zig_test_step: *std.Build.Step, optimize: std.builtin.OptimizeMode) void {
    addCliToolSuite(b, zig_test_step, optimize, "ra8_dev", "tools/ra8_dev", "tests/dev_tools.zig", false);
    addCliToolSuite(b, zig_test_step, optimize, "ra8_ci_tools", "tools/ra8_ci_tools", "tests/ci_tools.zig", false);
    addCliToolSuite(b, zig_test_step, optimize, "ra8_emu_hil", "tools/ra8_emu_hil", "tests/emu_hil.zig", true);
}

pub fn addDfuTool(
    b: *std.Build,
    dfu_step: *std.Build.Step,
    zig_test_step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) void {
    const lib_mod = b.createModule(.{
        .root_source_file = b.path("tools/ra8_dfu_tool/src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const exe = b.addExecutable(.{
        .name = "ra8_dfu_tool",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/ra8_dfu_tool/src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const run = b.addRunArtifact(exe);
    run.addArg("selftest");
    dfu_step.dependOn(&run.step);

    const test_mod = b.createModule(.{
        .root_source_file = b.path("tools/ra8_dfu_tool/tests/dfu_tool.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "dfu_tool", .module = lib_mod }},
    });
    const run_tests = b.addRunArtifact(b.addTest(.{ .root_module = test_mod }));
    dfu_step.dependOn(&run_tests.step);
    zig_test_step.dependOn(&run_tests.step);
}
