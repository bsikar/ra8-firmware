//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_board_ra8p1` (pure Zig RA8P1 board support package).
//!
//! `-Dabi-prefix` renames the exported C surface (default `ra8_`). The host
//! coverage suite builds a second archive with `-Dabi-prefix=ra8p1_test_` so it
//! can link this board layer alongside the default EK-RA8D2 objects without
//! duplicate definitions, the same mechanism `fw_core` uses for its
//! freestanding archive.
//!
//! The layer calls into the HAL (`ra8_gpio_*`, `ra8_pfs_route_peripheral`,
//! `ra8_icu_configure_irq_pin`, `ra8_isr_register`, `ra8_sci_*`,
//! `ra8_cgc_get_clock_hz`) as plain externs, resolved at link time by whichever
//! HAL the app or the host suite already links. Nothing here needs a vendored
//! header, so there is no `@cImport` and no off-target switch.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const abi_prefix = b.option(
        []const u8,
        "abi-prefix",
        "Prefix for the exported C symbols (\"ra8_\" for an image, \"ra8p1_test_\" for the host suite)",
    ) orelse "ra8_";

    const build_options = b.addOptions();
    build_options.addOption([]const u8, "abi_prefix", abi_prefix);

    const zig_api_mod = b.addModule("ra8_board_ra8p1", .{
        .imports = &.{.{ .name = "ra8_hal", .module = hal_mod }},
        .root_source_file = b.path("src/zig_api.zig"),
        .target = target,
        .optimize = optimize,
    });

    const library_module = b.createModule(.{
        .imports = &.{.{ .name = "ra8_hal", .module = hal_mod }},
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    library_module.addOptions("build_config", build_options);

    const library = b.addLibrary(.{
        .name = "ra8_board_ra8p1",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig ra8_board_ra8p1 tests");

    // One unit module per suite, rooted at the file under test, and the suite
    // reaches the vocabulary back through it. Keeps any internal file out of
    // two modules of the same test binary.
    const suites = [_]struct {
        name: []const u8,
        source: []const u8,
        root: []const u8,
    }{
        .{ .name = "pins", .source = "src/internal/pins.zig", .root = "tests/pins.zig" },
        .{ .name = "identity", .source = "src/internal/identity.zig", .root = "tests/identity.zig" },
        .{ .name = "console", .source = "src/internal/console.zig", .root = "tests/console.zig" },
    };
    for (suites) |suite| {
        const under_test = b.createModule(.{
            .root_source_file = b.path(suite.source),
            .target = target,
            .optimize = optimize,
        });
        const test_module = b.createModule(.{
            .root_source_file = b.path(suite.root),
            .target = target,
            .optimize = optimize,
        });
        test_module.addImport(suite.name, under_test);
        const tests = b.addTest(.{ .root_module = test_module });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }

    inline for (.{
        "src/internal/vocab.zig",
        "src/internal/identity.zig",
        "src/internal/pins.zig",
        "src/internal/workloads.zig",
        "src/internal/hooks.zig",
    }) |src_path| {
        const inline_mod = b.createModule(.{
            .root_source_file = b.path(src_path),
            .target = target,
            .optimize = optimize,
        });
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = inline_mod })).step);
    }

    const memmap_tmod = b.createModule(.{
        .root_source_file = b.path("tests/memmap.zig"),
        .target = target,
        .optimize = optimize,
    });
    const memmap_tests = b.addTest(.{ .root_module = memmap_tmod });
    const run_memmap = b.addRunArtifact(memmap_tests);
    run_memmap.setCwd(b.path("."));
    test_step.dependOn(&run_memmap.step);
    const zig_api_tests = b.addTest(.{ .root_module = zig_api_mod });
    test_step.dependOn(&b.addRunArtifact(zig_api_tests).step);
    const impl_test_mod = b.createModule(.{
        .imports = &.{.{ .name = "ra8_hal", .module = hal_mod }},
        .root_source_file = b.path("src/ra8_board_ra8p1.zig"),
        .target = target,
        .optimize = optimize,
    });
    const impl_tests = b.addTest(.{ .root_module = impl_test_mod });
    test_step.dependOn(&b.addRunArtifact(impl_tests).step);
}
