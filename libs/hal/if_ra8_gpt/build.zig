//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `if_ra8_gpt`, the RA8 GPT32 adapters behind the neutral
//! `fw_if_timer` and `fw_if_pwm` ports.
//!
//! Both adapters share one channel-ownership table (`internal/claim.zig`), the
//! only part that runs on the host without a GPT block, so it is the part with
//! a Zig test here. The ops reach `ra8_gpt_*` and `fw_timer_bind` /
//! `fw_pwm_bind` as externs resolved at link time, covered by the host
//! integration suites in `tests/if/`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const fw_if_api_mod = b.dependency("if", .{ .target = target, .optimize = optimize }).module("fw_if_api");
    const gpt_mod = b.addModule("if_ra8_gpt", .{
        .root_source_file = b.path("src/if_ra8_gpt.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_if_api", .module = fw_if_api_mod }},
    });
    const ra8_hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");

    const err = b.createModule(.{ .root_source_file = b.path("src/err.zig"), .target = target, .optimize = optimize });
    const claim = b.createModule(.{ .root_source_file = b.path("src/internal/claim.zig"), .target = target, .optimize = optimize });
    claim.addImport("err", err);

    const timer_abi = b.createModule(.{ .imports = &.{.{ .name = "fw_if_api", .module = fw_if_api_mod }}, .root_source_file = b.path("src/timer_ra8.zig"), .target = target, .optimize = optimize });
    const pwm_abi = b.createModule(.{ .imports = &.{.{ .name = "fw_if_api", .module = fw_if_api_mod }}, .root_source_file = b.path("src/pwm_ra8.zig"), .target = target, .optimize = optimize });
    for ([_]*std.Build.Module{ timer_abi, pwm_abi }) |abi| {
        abi.addImport("err", err);
        abi.addImport("claim", claim);
        abi.addImport("ra8_hal", ra8_hal_mod);
    }
    gpt_mod.addImport("timer_ra8", timer_abi);
    gpt_mod.addImport("pwm_ra8", pwm_abi);

    const root_module = b.createModule(.{ .root_source_file = b.path("src/root.zig"), .target = target, .optimize = optimize });
    root_module.addImport("timer_ra8", timer_abi);
    root_module.addImport("pwm_ra8", pwm_abi);

    root_module.addImport("claim", claim);

    const test_step = b.step("test", "Run Zig if_ra8_gpt tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = claim })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = err })).step);
    const timer_capture_mod = b.createModule(.{
        .root_source_file = b.path("src/timer_capture.zig"),
        .target = target,
        .optimize = optimize,
    });
    timer_capture_mod.addImport("err", err);
    timer_capture_mod.addImport("claim", claim);
    timer_capture_mod.addImport("ra8_hal", ra8_hal_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = timer_capture_mod })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = timer_abi })).step);

    const library = b.addLibrary(.{ .name = "if_ra8_gpt", .linkage = .static, .root_module = root_module });
    // Bundle compiler_rt on hosted builds so standalone host test binaries
    // have Zig runtime helpers without shadowing newlib on Cortex-M.
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    b.installArtifact(library);
}
