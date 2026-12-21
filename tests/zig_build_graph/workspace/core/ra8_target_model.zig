//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_target_model`. The library is a pure-Zig module with
//! no C ABI and no archive to install; consumers import the `ra8_target_model`
//! module directly.

const std = @import("std");
const ws = @import("../workspace.zig");

pub fn build(pb: *ws.PkgBuilder) void {
    const b = pb.b;
    const target = pb.target;
    const optimize = pb.optimize;

    _ = pb.addModule("ra8_target_model", .{
        .root_source_file = pb.path("src/root.zig"),
    });

    const test_step = pb.addStep("test", "Run Zig ra8_target_model tests");

    const test_module = b.createModule(.{
        .root_source_file = pb.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const tests = b.addTest(.{ .root_module = test_module });
    test_step.dependOn(&b.addRunArtifact(tests).step);
}
