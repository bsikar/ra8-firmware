//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Isolated sub-package build graph for `ra8_eil` (RFC 0002 Rev 2 §1.2, §3, §4, §5.1).
//!
//! Key isolation & mixed-optimize guarantees:
//! - Holds the sole `ra8_emulator` pin so root `ra8-firmware` builds (`zig build arm`,
//!   `zig build test`, `star-hil`) never fetch or compile `ra8_emulator` or `zig_mcp`.
//! - Mixed-optimize: `ra8` compiles at `-Demu-optimize=ReleaseFast` by default
//!   (`ReleaseSafe` on `--test-only` & nightlies), while `ra8_eil`'s own assertions
//!   default to `ReleaseSafe` (and `-Dcpu=baseline` for cross-VM cache portability).
//! - Exposes `emu-cli-canary` (`-Dbuild-cli=true`) using the exact same `ra8_emulator` pin.

const std = @import("std");

fn parseOptimizeArg(raw: []const u8) std.builtin.OptimizeMode {
    if (std.mem.eql(u8, raw, "ReleaseFast") or std.mem.eql(u8, raw, "fast")) return .fast;
    if (std.mem.eql(u8, raw, "ReleaseSafe") or std.mem.eql(u8, raw, "safe")) return .safe;
    if (std.mem.eql(u8, raw, "ReleaseSmall") or std.mem.eql(u8, raw, "small")) return .small;
    if (std.mem.eql(u8, raw, "Debug") or std.mem.eql(u8, raw, "debug")) return .debug;
    @panic("invalid -Demu-optimize value (expected ReleaseFast|ReleaseSafe|ReleaseSmall|Debug)");
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = .{ .cpu_model = .baseline },
    });
    const harness_optimize = b.standardOptimizeOption(.{
        .preferred_optimize_mode = .safe,
    });
    const emu_opt_raw = b.option(
        []const u8,
        "emu-optimize",
        "Optimization mode for in-process ra8 emulator module (ReleaseFast|ReleaseSafe|ReleaseSmall|Debug; default: ReleaseFast)",
    ) orelse "ReleaseFast";
    const emu_optimize = parseOptimizeArg(emu_opt_raw);
    const build_cli = b.option(
        bool,
        "build-cli",
        "Also build ra8_emulator CLI artifact for emu-cli-canary",
    ) orelse false;

    // Zero-option leaf dependencies guaranteeing diamond pointer identity with ra8_emulator.
    const fw_rpc_mod = b.dependency("fw_rpc", .{}).module("fw_rpc");
    const target_model_mod = b.dependency("ra8_target_model", .{}).module("ra8_target_model");
    const ra8_dep = b.dependency("ra8_emulator", .{
        .target = target,
        .optimize = emu_optimize,
        .@"build-cli" = build_cli,
    });
    const ra8_mod = ra8_dep.module("ra8");

    const lib_module = b.addModule("eil_harness", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = harness_optimize,
        .link_libc = true,
    });
    lib_module.addImport("ra8", ra8_mod);
    lib_module.addImport("fw_rpc", fw_rpc_mod);
    lib_module.addImport("ra8_target_model", target_model_mod);

    const exe_module = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = harness_optimize,
        .link_libc = true,
    });
    exe_module.addImport("eil_harness", lib_module);
    exe_module.addImport("ra8", ra8_mod);
    exe_module.addImport("fw_rpc", fw_rpc_mod);
    exe_module.addImport("ra8_target_model", target_model_mod);

    const exe = b.addExecutable(.{
        .name = "ra8_eil",
        .root_module = exe_module,
    });
    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();
    b.step("run", "Run the ra8_eil supervisor/worker CLI").dependOn(&run_cmd.step);

    const test_module = b.createModule(.{
        .root_source_file = b.path("tests/eil_harness_test.zig"),
        .target = target,
        .optimize = harness_optimize,
        .link_libc = true,
    });
    test_module.addImport("eil_harness", lib_module);
    test_module.addImport("ra8", ra8_mod);
    test_module.addImport("fw_rpc", fw_rpc_mod);
    test_module.addImport("ra8_target_model", target_model_mod);

    const unit_tests = b.addTest(.{
        .root_module = test_module,
    });
    const run_tests = b.addRunArtifact(unit_tests);
    run_tests.step.dependOn(b.getInstallStep());
    const paths = b.addOptions();
    paths.addOptionPath("ra8_eil_bin", exe.getEmittedBin());
    test_module.addOptions("build_paths", paths);
    b.step("test", "Run ra8_eil unit, CoW, forensic bundle, and supervisor isolation tests").dependOn(&run_tests.step);

    // Optional bump-PR / nightly CLI compatibility canary using the exact same ra8_emulator pin.
    const canary_step = b.step("emu-cli-canary", "Build ra8_emulator CLI canary artifact (requires -Dbuild-cli=true)");
    if (build_cli) {
        const cli_exe = ra8_dep.artifact("ra8_emulator");
        const install_cli = b.addInstallArtifact(cli_exe, .{});
        canary_step.dependOn(&install_cli.step);
    }
}
