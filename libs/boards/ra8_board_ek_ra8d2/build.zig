//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_board_ek_ra8d2` (pure Zig EK-RA8D2 board support package).
//!
//! Calls the HAL, chip clock binding, and io-stream sink through their
//! Zig modules and extern ABI links with zero `@cImport` dependencies.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const if_mod = b.dependency("if", .{ .target = target, .optimize = optimize }).module("fw_if_api");
    const if_cgc_mod = b.dependency("if_ra8_cgc", .{ .target = target, .optimize = optimize }).module("if_ra8_cgc");
    const if_gpt_mod = b.dependency("if_ra8_gpt", .{ .target = target, .optimize = optimize }).module("if_ra8_gpt");
    const board_imports = &[_]std.Build.Module.Import{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "ra8_hal", .module = hal_mod },
        .{ .name = "fw_if_api", .module = if_mod },
        .{ .name = "if_ra8_cgc", .module = if_cgc_mod },
        .{ .name = "if_ra8_gpt", .module = if_gpt_mod },
    };
    // The boot MPU marks the CPU0 <-> CPU1 window Normal non-cacheable only
    // under RA8_BOOT_ENABLE_CACHE_MPU, and the shared-RAM descriptor reports
    // the flag the running build carries rather than a constant.
    const boot_cache_mpu = b.option(
        bool,
        "boot-cache-mpu",
        "Build with RA8_BOOT_ENABLE_CACHE_MPU, so the shared window is Normal non-cacheable",
    ) orelse false;

    const build_options = b.addOptions();
    build_options.addOption(bool, "boot_cache_mpu", boot_cache_mpu);

    const facade_mod = b.addModule("ra8_board_ek_ra8d2", .{
        .root_source_file = b.path("src/ra8_board_ek_ra8d2.zig"),
        .target = target,
        .optimize = optimize,
    });

    const library_module = b.createModule(.{
        .imports = board_imports,
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    library_module.addOptions("build_config", build_options);

    const library = b.addLibrary(.{
        .name = "ra8_board_ek_ra8d2",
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

    const test_step = b.step("test", "Run Zig ra8_board_ek_ra8d2 tests");

    // One unit module per suite, rooted at the file under test, so no internal
    // file lands in two modules of the same test binary. Each suite defines
    // the extern seam its unit calls.
    const suites = [_]struct {
        name: []const u8,
        source: []const u8,
        root: ?[]const u8,
        needs_config: bool,
    }{
        .{
            .name = "dualcore",
            .source = "src/internal/dualcore.zig",
            .root = null,
            .needs_config = true,
        },
        .{
            .name = "usb_port",
            .source = "src/internal/usb_port.zig",
            .root = "tests/usb_port.zig",
            .needs_config = false,
        },
        .{
            .name = "bringup",
            .source = "src/internal/bringup.zig",
            .root = "tests/bringup.zig",
            .needs_config = false,
        },
        .{
            .name = "clock_profile",
            .source = "src/internal/clock_profile.zig",
            .root = "tests/clock_profile.zig",
            .needs_config = false,
        },
        .{
            .name = "clocks",
            .source = "src/internal/clocks.zig",
            .root = "tests/clocks.zig",
            .needs_config = false,
        },
        .{
            .name = "uart_console",
            .source = "src/internal/uart_console.zig",
            .root = "tests/uart_console.zig",
            .needs_config = false,
        },
        .{
            .name = "camera",
            .source = "src/internal/camera.zig",
            .root = "tests/camera.zig",
            .needs_config = false,
        },
        .{
            .name = "camera_xclk",
            .source = "src/internal/camera_xclk.zig",
            .root = "tests/camera_xclk.zig",
            .needs_config = false,
        },
        .{
            .name = "audio",
            .source = "src/internal/audio.zig",
            .root = "tests/audio.zig",
            .needs_config = false,
        },
        .{
            .name = "audio_word",
            .source = "src/internal/audio_word.zig",
            .root = null,
            .needs_config = false,
        },
        .{
            .name = "io_expander",
            .source = "src/internal/io_expander.zig",
            .root = "tests/io_expander.zig",
            .needs_config = false,
        },
        .{
            .name = "io_exp_bus",
            .source = "src/internal/io_exp_bus.zig",
            .root = "tests/io_exp_bus.zig",
            .needs_config = false,
        },
        .{
            .name = "usbhs",
            .source = "src/internal/usbhs.zig",
            .root = "tests/usbhs.zig",
            .needs_config = false,
        },
        .{
            .name = "pdm_mic",
            .source = "src/internal/pdm_mic.zig",
            .root = null,
            .needs_config = false,
        },
        .{
            .name = "pdm_pins",
            .source = "src/internal/pdm_pins.zig",
            .root = "tests/pdm_pins.zig",
            .needs_config = false,
        },
        .{
            .name = "touch",
            .source = "src/internal/touch.zig",
            .root = "tests/touch.zig",
            .needs_config = false,
        },
        .{
            .name = "camera_mode",
            .source = "src/internal/camera_mode.zig",
            .root = null,
            .needs_config = false,
        },
        .{
            .name = "eth_phy",
            .source = "src/internal/eth_phy.zig",
            .root = "tests/eth_phy.zig",
            .needs_config = false,
        },
        .{
            .name = "ethernet",
            .source = "src/internal/ethernet.zig",
            .root = "tests/ethernet.zig",
            .needs_config = false,
        },
        .{
            .name = "leds",
            .source = "src/internal/leds.zig",
            .root = "tests/leds.zig",
            .needs_config = false,
        },
        .{
            .name = "switches",
            .source = "src/internal/switches.zig",
            .root = "tests/switches.zig",
            .needs_config = false,
        },
        .{
            .name = "glcdc_pins",
            .source = "src/internal/glcdc_pins.zig",
            .root = null,
            .needs_config = false,
        },
        .{
            .name = "backdrop",
            .source = "src/internal/backdrop.zig",
            .root = "tests/backdrop.zig",
            .needs_config = false,
        },
        .{
            .name = "panel",
            .source = "src/internal/panel.zig",
            .root = "tests/panel.zig",
            .needs_config = false,
        },
        .{
            .name = "mipi_panel",
            .source = "src/internal/mipi_panel.zig",
            .root = "tests/mipi_panel.zig",
            .needs_config = false,
        },
        .{
            .name = "xspi_pins",
            .source = "src/internal/xspi_pins.zig",
            .root = "tests/xspi_pins.zig",
            .needs_config = false,
        },
        .{
            .name = "sdhi_pins",
            .source = "src/internal/sdhi_pins.zig",
            .root = "tests/sdhi_pins.zig",
            .needs_config = false,
        },
        .{
            .name = "arduino",
            .source = "src/internal/arduino.zig",
            .root = "tests/arduino.zig",
            .needs_config = false,
        },
        .{
            .name = "board_info",
            .source = "src/internal/board_info.zig",
            .root = null,
            .needs_config = false,
        },
        .{
            .name = "gpt_profile",
            .source = "src/internal/gpt_profile.zig",
            .root = "tests/gpt_profile.zig",
            .needs_config = false,
        },
        .{
            .name = "console_stream",
            .source = "src/internal/console_stream.zig",
            .root = "tests/console_stream.zig",
            .needs_config = false,
        },
        .{
            .name = "hooks",
            .source = "src/internal/hooks.zig",
            .root = null,
            .needs_config = false,
        },
    };
    for (suites) |suite| {
        const under_test = b.createModule(.{
            .imports = board_imports,
            .root_source_file = b.path(suite.source),
            .target = target,
            .optimize = optimize,
        });
        if (suite.needs_config) under_test.addOptions("build_config", build_options);
        const test_module = if (suite.root) |test_root| blk: {
            const tm = b.createModule(.{
                .root_source_file = b.path(test_root),
                .target = target,
                .optimize = optimize,
            });
            tm.addImport(suite.name, under_test);
            break :blk tm;
        } else under_test;
        const tests = b.addTest(.{ .root_module = test_module });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }

    const facade_tests = b.addTest(.{
        .root_module = facade_mod,
    });
    test_step.dependOn(&b.addRunArtifact(facade_tests).step);
    const board_api_mod = b.createModule(.{
        .imports = board_imports,
        .root_source_file = b.path("src/board_api.zig"),
        .target = target,
        .optimize = optimize,
    });
    board_api_mod.addOptions("build_config", build_options);
    const board_api_tests = b.addTest(.{ .root_module = board_api_mod });
    test_step.dependOn(&b.addRunArtifact(board_api_tests).step);
}
