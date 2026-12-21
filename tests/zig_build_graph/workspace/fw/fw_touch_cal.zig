//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_touch_cal`: installs the static ABI archive and runs
//! the inline unit tests covering both the affine solver and the exported API.

const std = @import("std");
const ws = @import("../workspace.zig");

pub fn build(pb: *ws.PkgBuilder) void {
    const b = pb.b;
    const target = pb.target;
    const optimize = pb.optimize;

    _ = pb.addModule("fw_touch_cal", .{
        .root_source_file = pb.path("src/internal/root.zig"),
    });

    const library_module = b.createModule(.{
        .root_source_file = pb.path("src/fw_touch_cal.zig"),
        .target = target,
        .optimize = optimize,
    });
    const library = pb.addLibrary(.{
        .name = "fw_touch_cal",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;

    const test_module = b.createModule(.{
        .root_source_file = pb.path("src/fw_touch_cal.zig"),
        .target = target,
        .optimize = optimize,
    });
    const unit_tests = b.addTest(.{ .root_module = test_module });
    const run_unit_tests = b.addRunArtifact(unit_tests);
    const test_step = pb.addStep("test", "Run Zig fw_touch_cal tests");
    test_step.dependOn(&run_unit_tests.step);
}
