//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig build graph for `libs/core/if`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const api_mod = b.addModule("fw_if_api", .{
        .root_source_file = b.path("src/fw_if_api.zig"),
    });

    _ = b.addModule("fw_if", .{
        .root_source_file = b.path("src/facade.zig"),
        .imports = &.{.{ .name = "fw_if_api", .module = api_mod }},
    });

    _ = b.addModule("drv_bus", .{
        .root_source_file = b.path("src/drv_bus.zig"),
        .imports = &.{.{ .name = "fw_if_api", .module = api_mod }},
    });

    const library_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_if_api", .module = api_mod }},
        .root_source_file = b.path("src/fw_if_fs.zig"),
        .target = target,
        .optimize = optimize,
    });

    // Archive name matches the directory (`libif.a`) so consumers linking
    // `if` find it consistently.
    const library = b.addLibrary(.{
        .name = "if",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    // Split functions and data so --gc-sections can discard unused Zig code
    // from the single-object archive in firmware images.
    library.link_function_sections = true;
    library.link_data_sections = true;
    library.root_module.pic = true;
    b.installArtifact(library);

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_if_api", .module = api_mod }},
        .root_source_file = b.path("src/fw_if_fs.zig"),
        .target = target,
        .optimize = optimize,
    });
    const policy_module = b.createModule(.{
        .root_source_file = b.path("src/internal/path.zig"),
        .target = target,
        .optimize = optimize,
    });
    const fw_os_module = b.createModule(.{
        .root_source_file = b.path("src/fw_os.zig"),
        .target = target,
        .optimize = optimize,
    });
    const seams_test_module = b.createModule(.{
        .root_source_file = b.path("src/facade.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_if_api", .module = api_mod }},
    });
    const blockdev_inline_mod = b.createModule(.{
        .root_source_file = b.path("src/blockdev.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_if_api", .module = api_mod }},
    });
    const drv_bus_inline_mod = b.createModule(.{
        .root_source_file = b.path("src/drv_bus.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_if_api", .module = api_mod }},
    });
    const api_test_mod = b.createModule(.{
        .root_source_file = b.path("src/fw_if_api.zig"),
        .target = target,
        .optimize = optimize,
    });

    const test_step = b.step("test", "Run Zig fw_if_fs tests");
    for ([_]*std.Build.Module{
        seams_test_module,
        implementation_module,
        policy_module,
        abi_module,
        fw_os_module,
        blockdev_inline_mod,
        drv_bus_inline_mod,
        api_test_mod,
    }) |m| {
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = m })).step);
    }

    const periph_roots = [_][]const u8{
        "src/internal/clock.zig",
        "src/internal/timer.zig",
        "src/internal/pwm.zig",
        "src/internal/rng.zig",
        "src/internal/gpio.zig",
        "src/internal/uart.zig",
        "src/internal/spi.zig",
        "src/internal/i2c.zig",
        "src/internal/dma.zig",
    };
    for (periph_roots) |root_path| {
        const mod = b.createModule(.{
            .root_source_file = b.path(root_path),
            .target = target,
            .optimize = optimize,
        });
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
    }
}
