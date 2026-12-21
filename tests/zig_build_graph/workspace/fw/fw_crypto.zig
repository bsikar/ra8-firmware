//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_crypto`.
//!
//! One build option, `off-target`, selects which backend module the facade
//! imports: the software stand-ins in `src/internal/backend_fake.zig`, or the
//! real TF-PSA-Crypto binding in `src/internal/backend_psa.zig`. It defaults
//! from the target so hosted builds use stand-ins and freestanding builds use
//! the PSA backend.

const std = @import("std");
const ws = @import("../workspace.zig");

pub fn build(pb: *ws.PkgBuilder) void {
    const b = pb.b;
    const target = pb.target;
    const optimize = pb.optimize;
    _ = pb.addModule("fw_crypto", .{
        .root_source_file = pb.path("src/fw_crypto.zig"),
        .target = target,
        .optimize = optimize,
    });

    const off_target = pb.opts.off_target orelse (target.result.os.tag != .freestanding);

    const build_options = b.addOptions();
    build_options.addOption(bool, "off_target", off_target);

    const library_module = b.createModule(.{
        .root_source_file = pb.path("src/psa_crypto.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    library_module.addOptions("build_config", build_options);

    const library = pb.addLibrary(.{
        .name = "fw_crypto",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    library.link_function_sections = true;
    library.link_data_sections = true;

    const test_step = pb.addStep("test", "Run Zig fw_crypto tests");
    const facade_module = b.createModule(.{
        .root_source_file = pb.path("src/internal/facade.zig"),
        .target = target,
        .optimize = optimize,
    });
    facade_module.addOptions("build_config", build_options);
    const facade_tests = b.addTest(.{ .root_module = facade_module });
    test_step.dependOn(&b.addRunArtifact(facade_tests).step);
}
