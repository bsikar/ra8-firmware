//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone Tier-2 white-box EIL & CoW fuzz regression build graph
//! (`tests/eil/`, RA8FW-1938 / RFC 0002 Rev 2 Section 3.3).
//!
//! Exports `eil_kit` and provides named verification steps:
//! - `zig build test`              (all Tier-2 white-box suites + `eil_kit`)
//! - `zig build test-eil-rtos`     (MSPLIM/PSPLIM, MPU containment, RTOS stack HWM, dual-core IPC)
//! - `zig build test-eil-security` (TrustZone SAU/IDAU, hardware-truth counters, MRAM anti-rollback)
//! - `zig build test-eil-faults`   (CoW I2C/SPI/UART sweeps, SD power-cut rollback, `.ra8bundle`)
//! - `zig build test-fuzz-regress` (`ra8.session.fuzz.engine.Engine` + `EdgeBitmap` replay/merge)

const std = @import("std");

fn parseOptimizeArg(raw: []const u8) std.builtin.OptimizeMode {
    if (std.mem.eql(u8, raw, "ReleaseFast") or std.mem.eql(u8, raw, "fast")) return .fast;
    if (std.mem.eql(u8, raw, "ReleaseSafe") or std.mem.eql(u8, raw, "safe")) return .safe;
    if (std.mem.eql(u8, raw, "ReleaseSmall") or std.mem.eql(u8, raw, "small")) return .small;
    if (std.mem.eql(u8, raw, "Debug") or std.mem.eql(u8, raw, "debug")) return .debug;
    @panic("invalid -Demu-optimize value (expected ReleaseFast|ReleaseSafe|ReleaseSmall|Debug)");
}

fn addSuiteTest(
    b: *std.Build,
    name: []const u8,
    root_file: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    eil_kit_mod: *std.Build.Module,
    ra8_mod: *std.Build.Module,
    fw_rpc_mod: *std.Build.Module,
    target_model_mod: *std.Build.Module,
) *std.Build.Step.Run {
    const mod = b.createModule(.{
        .root_source_file = b.path(root_file),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    mod.addImport("eil_kit", eil_kit_mod);
    mod.addImport("ra8", ra8_mod);
    mod.addImport("fw_rpc", fw_rpc_mod);
    mod.addImport("ra8_target_model", target_model_mod);

    const t = b.addTest(.{
        .name = name,
        .root_module = mod,
    });
    return b.addRunArtifact(t);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = .{ .cpu_model = .baseline },
    });
    const suite_optimize = b.standardOptimizeOption(.{
        .preferred_optimize_mode = .safe,
    });
    const emu_opt_raw = b.option(
        []const u8,
        "emu-optimize",
        "Optimization mode for in-process ra8 emulator module (default: ReleaseFast)",
    ) orelse "ReleaseFast";
    const emu_optimize = parseOptimizeArg(emu_opt_raw);

    // Zero-option leaf deps guaranteeing comptime diamond pointer identity with ra8_emulator.
    const fw_rpc_mod = b.dependency("fw_rpc", .{}).module("fw_rpc");
    const target_model_mod = b.dependency("ra8_target_model", .{}).module("ra8_target_model");
    const ra8_mod = b.dependency("ra8_emulator", .{
        .target = target,
        .optimize = emu_optimize,
    }).module("ra8");

    const eil_kit_mod = b.addModule("eil_kit", .{
        .root_source_file = b.path("eil_kit.zig"),
        .target = target,
        .optimize = suite_optimize,
        .link_libc = true,
    });
    eil_kit_mod.addImport("ra8", ra8_mod);
    eil_kit_mod.addImport("fw_rpc", fw_rpc_mod);
    eil_kit_mod.addImport("ra8_target_model", target_model_mod);

    if (b.dep_prefix.len != 0) return;

    const run_kit = b.addRunArtifact(b.addTest(.{
        .name = "eil_kit_test",
        .root_module = eil_kit_mod,
    }));
    const run_rtos = addSuiteTest(
        b,
        "test-eil-rtos",
        "test_eil_rtos.zig",
        target,
        suite_optimize,
        eil_kit_mod,
        ra8_mod,
        fw_rpc_mod,
        target_model_mod,
    );
    const run_security = addSuiteTest(
        b,
        "test-eil-security",
        "test_eil_security.zig",
        target,
        suite_optimize,
        eil_kit_mod,
        ra8_mod,
        fw_rpc_mod,
        target_model_mod,
    );
    const run_faults = addSuiteTest(
        b,
        "test-eil-faults",
        "test_eil_faults.zig",
        target,
        suite_optimize,
        eil_kit_mod,
        ra8_mod,
        fw_rpc_mod,
        target_model_mod,
    );
    const run_fuzz = addSuiteTest(
        b,
        "test-fuzz-regress",
        "test_fuzz_regress.zig",
        target,
        suite_optimize,
        eil_kit_mod,
        ra8_mod,
        fw_rpc_mod,
        target_model_mod,
    );

    b.step("test-eil-rtos", "Run Tier-2 RTOS/MPU/stack-limit/dual-core EIL tests").dependOn(&run_rtos.step);
    b.step("test-eil-security", "Run Tier-2 TrustZone/SAU/hardware-truth/MRAM security EIL tests").dependOn(&run_security.step);
    b.step("test-eil-faults", "Run Tier-2 CoW bus-fault/SD power-cut/forensic-bundle EIL tests").dependOn(&run_faults.step);
    b.step("test-fuzz-regress", "Run Tier-2 deterministic CoW fuzz regression & EdgeBitmap tests").dependOn(&run_fuzz.step);

    const all_step = b.step("test", "Run all Tier-2 white-box EIL & CoW fuzz regression suites");
    all_step.dependOn(&run_kit.step);
    all_step.dependOn(&run_rtos.step);
    all_step.dependOn(&run_security.step);
    all_step.dependOn(&run_faults.step);
    all_step.dependOn(&run_fuzz.step);
}
