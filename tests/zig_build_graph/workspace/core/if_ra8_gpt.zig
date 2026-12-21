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
const ws = @import("../workspace.zig");

pub fn build(pb: *ws.PkgBuilder) void {
    const b = pb.b;
    const target = pb.target;
    const optimize = pb.optimize;
    _ = pb.addModule("if_ra8_gpt", .{
        .root_source_file = pb.path("src/if_ra8_gpt.zig"),
        .target = target,
        .optimize = optimize,
    });
    const fw_if_api_mod = pb.dependency("if", .{ .target = target, .optimize = optimize }).module("fw_if_api");
    const ra8_hal_mod = pb.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");

    const err = b.createModule(.{ .root_source_file = pb.path("src/err.zig"), .target = target, .optimize = optimize });
    const claim = b.createModule(.{ .root_source_file = pb.path("src/internal/claim.zig"), .target = target, .optimize = optimize });
    claim.addImport("err", err);

    const timer_abi = b.createModule(.{ .imports = &.{.{ .name = "fw_if_api", .module = fw_if_api_mod }}, .root_source_file = pb.path("src/timer_ra8.zig"), .target = target, .optimize = optimize });
    const pwm_abi = b.createModule(.{ .imports = &.{.{ .name = "fw_if_api", .module = fw_if_api_mod }}, .root_source_file = pb.path("src/pwm_ra8.zig"), .target = target, .optimize = optimize });
    for ([_]*std.Build.Module{ timer_abi, pwm_abi }) |abi| {
        abi.addImport("err", err);
        abi.addImport("claim", claim);
        abi.addImport("ra8_hal", ra8_hal_mod);
    }

    const root_module = b.createModule(.{ .root_source_file = pb.path("src/root.zig"), .target = target, .optimize = optimize });
    root_module.addImport("timer_ra8", timer_abi);
    root_module.addImport("pwm_ra8", pwm_abi);

    root_module.addImport("claim", claim);

    const test_step = pb.addStep("test", "Run Zig if_ra8_gpt tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = claim })).step);

    const library = pb.addLibrary(.{ .name = "if_ra8_gpt", .linkage = .static, .root_module = root_module });
    // Bundle compiler_rt on hosted builds so standalone host test binaries
    // have Zig runtime helpers without shadowing newlib on Cortex-M.
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
}
