//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_mem`: the slab allocator, page cache, byte-stream
//! adapter, glyph atlas, tile cache, object-source registry, and init-time
//! bump arena.

const std = @import("std");
const ws = @import("../workspace.zig");

pub fn build(pb: *ws.PkgBuilder) void {
    const b = pb.b;
    const target = pb.target;
    const optimize = pb.optimize;

    const fw_mem_mod = pb.addModule("fw_mem", .{
        .root_source_file = pb.path("src/fw_mem.zig"),
        .target = target,
        .optimize = optimize,
    });

    const library_module = b.createModule(.{
        .root_source_file = pb.path("src/mem.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const library = pb.addLibrary(.{
        .name = "fw_mem",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;

    const test_step = pb.addStep("test", "Run Zig fw_mem tests");
    const tests = b.addTest(.{ .root_module = fw_mem_mod });
    test_step.dependOn(&b.addRunArtifact(tests).step);
}
