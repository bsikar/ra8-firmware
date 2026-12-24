//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_display_pal`: the dispatcher, page-turn refresh
//! policy, GLCDC/LCD backend, and IT8951 e-ink backend. The `test` step
//! covers the pure decision logic and the exported API.
//!
//! Two options, both for the LCD backend, because one archive per CPU is
//! linked into every app and the C carried these as per-app preprocessor
//! flags: `off-target` drops the ARM barrier for the host, and
//! `boot-enable-cache-mpu` keeps the D-cache clean a cacheable framebuffer
//! needs before the GLCDC scans it.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const board_mod = b.dependency("ra8_board_ek_ra8d2", .{ .target = target, .optimize = optimize }).module("ra8_board_ek_ra8d2");
    const pal_imports = &[_]std.Build.Module.Import{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "ra8_hal", .module = hal_mod },
        .{ .name = "ra8_board_ek_ra8d2", .module = board_mod },
    };

    const off_target = b.option(
        bool,
        "off-target",
        "Skip the ARM DSB the GLCDC's AXI master needs, for the host build",
    ) orelse (target.result.os.tag != .freestanding);

    // Safe direction by default: cleaning the D-cache when no cache is enabled
    // costs cycles, while skipping it when one is shows stale pixels.
    const boot_enable_cache_mpu = b.option(
        bool,
        "boot-enable-cache-mpu",
        "Clean painted framebuffer rows out of the write-back L1 D-cache on flush and clear",
    ) orelse (target.result.os.tag == .freestanding);

    const build_options = b.addOptions();
    build_options.addOption(bool, "off_target", off_target);
    build_options.addOption(bool, "boot_enable_cache_mpu", boot_enable_cache_mpu);

    _ = b.addModule("ra8_display_pal", .{
        .root_source_file = b.path("src/facade.zig"),
    });

    const library_module = b.createModule(.{
        .imports = pal_imports,
        .root_source_file = b.path("src/ra8_display_pal.zig"),
        .target = target,
        .optimize = optimize,
    });
    library_module.addOptions("build_config", build_options);

    const library = b.addLibrary(.{
        .name = "ra8_display_pal",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    library.link_function_sections = true;
    library.link_data_sections = true;

    // The backlight module is a separate member of the same archive, so a link
    // naming display_backlight_* does not pull in GLCDC/IT8951 HAL symbols.
    const backlight_obj = b.addObject(.{
        .name = "ra8_display_pal_backlight",
        .root_module = b.createModule(.{
            .imports = pal_imports,
            .root_source_file = b.path("src/ra8_display_pal_backlight.zig"),
            .target = target,
            .optimize = optimize,
            .pic = true,
        }),
    });
    backlight_obj.link_function_sections = true;
    backlight_obj.link_data_sections = true;
    library.root_module.addObject(backlight_obj);

    b.installArtifact(library);

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_module = b.createModule(.{
        .imports = pal_imports,
        .root_source_file = b.path("src/ra8_display_pal.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_module.addOptions("build_config", build_options);
    const lcd_module = b.createModule(.{
        .root_source_file = b.path("src/internal/lcd.zig"),
        .target = target,
        .optimize = optimize,
    });
    const eink_module = b.createModule(.{
        .root_source_file = b.path("src/internal/eink.zig"),
        .target = target,
        .optimize = optimize,
    });

    const internal_test_module = b.createModule(.{
        .root_source_file = b.path("tests/internal_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    internal_test_module.addImport("implementation", implementation_module);
    const internal_tests = b.addTest(.{ .root_module = internal_test_module });

    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const lcd_tests = b.addTest(.{ .root_module = lcd_module });

    const eink_tests = b.addTest(.{ .root_module = eink_module });

    const backlight_module = b.createModule(.{
        .root_source_file = b.path("src/internal/backlight.zig"),
        .target = target,
        .optimize = optimize,
    });
    const backlight_tests = b.addTest(.{ .root_module = backlight_module });

    const backlight_abi_module = b.createModule(.{
        .imports = pal_imports,
        .root_source_file = b.path("src/ra8_display_pal_backlight.zig"),
        .target = target,
        .optimize = optimize,
    });
    const backlight_abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/backlight_abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    backlight_abi_test_module.addImport("backlight_abi", backlight_abi_module);
    const backlight_abi_tests = b.addTest(.{ .root_module = backlight_abi_test_module });

    const lcd_abi_options = b.addOptions();
    lcd_abi_options.addOption(bool, "off_target", true);
    lcd_abi_options.addOption(bool, "boot_enable_cache_mpu", true);
    const lcd_abi_module = b.createModule(.{
        .imports = pal_imports,
        .root_source_file = b.path("src/ra8_display_pal_lcd.zig"),
        .target = target,
        .optimize = optimize,
    });
    lcd_abi_module.addOptions("build_config", lcd_abi_options);
    const lcd_abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/lcd_abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    lcd_abi_test_module.addImport("lcd_abi", lcd_abi_module);
    const lcd_abi_tests = b.addTest(.{ .root_module = lcd_abi_test_module });
    lcd_abi_tests.pie = false;

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_lcd_tests = b.addRunArtifact(lcd_tests);
    const run_eink_tests = b.addRunArtifact(eink_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const run_backlight_tests = b.addRunArtifact(backlight_tests);
    const run_backlight_abi_tests = b.addRunArtifact(backlight_abi_tests);
    const run_lcd_abi_tests = b.addRunArtifact(lcd_abi_tests);
    const test_step = b.step("test", "Run Zig ra8_display_pal tests");
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_lcd_tests.step);
    test_step.dependOn(&run_eink_tests.step);
    test_step.dependOn(&run_abi_tests.step);
    test_step.dependOn(&run_backlight_tests.step);
    test_step.dependOn(&run_backlight_abi_tests.step);
    test_step.dependOn(&run_lcd_abi_tests.step);
}
