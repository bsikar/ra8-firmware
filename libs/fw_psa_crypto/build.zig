//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_psa_crypto`.
//!
//! One build option, `off-target`, selects which backend module the facade
//! imports: the software stand-ins in `src/internal/backend_fake.zig`, or the
//! real TF-PSA-Crypto binding in `src/internal/backend_psa.zig`. It defaults
//! from the target so hosted builds use stand-ins and freestanding builds use
//! the PSA backend.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    _ = b.addModule("fw_psa_crypto", .{
        .root_source_file = b.path("src/fw_psa_crypto.zig"),
        .target = target,
        .optimize = optimize,
    });

    const off_target = b.option(
        bool,
        "off-target",
        "Use the software crypto stand-ins instead of the vendored TF-PSA-Crypto",
    ) orelse (target.result.os.tag != .freestanding);

    const build_options = b.addOptions();
    build_options.addOption(bool, "off_target", off_target);

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/fw_psa_crypto_abi.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    library_module.addOptions("build_config", build_options);

    const library = b.addLibrary(.{
        .name = "fw_psa_crypto",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    library.link_function_sections = true;
    library.link_data_sections = true;
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig fw_psa_crypto tests");
    const facade_module = b.createModule(.{
        .root_source_file = b.path("src/internal/facade.zig"),
        .target = target,
        .optimize = optimize,
    });
    facade_module.addOptions("build_config", build_options);
    const facade_tests = b.addTest(.{ .root_module = facade_module });
    test_step.dependOn(&b.addRunArtifact(facade_tests).step);
}
