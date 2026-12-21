//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_num`.
//!
//! No build options and no link-time seams: the library is a pure computation
//! and the archive resolves every symbol it names.

const std = @import("std");
const ws = @import("../workspace.zig");

pub fn build(pb: *ws.PkgBuilder) void {
    const b = pb.b;
    const target = pb.target;
    const optimize = pb.optimize;

    _ = pb.addModule("fw_num", .{
        .root_source_file = pb.path("src/internal/decimal.zig"),
    });

    const library_module = b.createModule(.{
        .root_source_file = pb.path("src/fw_num.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    const library = pb.addLibrary(.{
        .name = "fw_num",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;

    const test_step = pb.addStep("test", "Run Zig fw_num tests");
    const test_module = b.createModule(.{
        .root_source_file = pb.path("src/fw_num.zig"),
        .target = target,
        .optimize = optimize,
    });
    const tests = b.addTest(.{ .root_module = test_module });
    test_step.dependOn(&b.addRunArtifact(tests).step);
}
