//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_widget`, which is now Zig end to end. The library's
//! public C ABI (`fw_widget`) is unchanged; this archive carries the
//! module-private paint helpers that `src/fw_widget_internal.h` declares,
//! nine leaf widgets, the container panel that nests them into a tree, and
//! the flat container ops every one of them dispatches through. No C
//! translation unit is left in `libs/os/fw_widget/src`.
//! The `test` step verifies the pure geometry and each membrane, and compiles
//! the library for cortex_m85 so a 32-bit C-layout break fails it too.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const debug_record_cap = b.option(usize, "widget-debug-record-cap", "Maximum number of widget-tree records published in a debug build") orelse 256;
    if (debug_record_cap == 0 or debug_record_cap > 256) {
        @panic("widget-debug-record-cap must be between 1 and 256");
    }
    const debug_build_options = b.addOptions();
    debug_build_options.addOption(usize, "widget_debug_record_cap", debug_record_cap);

    const exported_debug = b.addModule("debug", .{
        .root_source_file = b.path("src/widget_debug.zig"),
    });
    exported_debug.addOptions("build_options", debug_build_options);

    const core_dep = b.dependency("fw_core", .{ .target = target, .optimize = optimize });
    const gfx_dep = b.dependency("fw_gfx", .{ .target = target, .optimize = optimize });
    const box_dep = b.dependency("fw_box", .{ .target = target, .optimize = optimize });
    const ui_dep = b.dependency("fw_ui", .{ .target = target, .optimize = optimize });
    const core_mod = core_dep.module("fw_core");
    const test_core_mod = b.createModule(.{
        .root_source_file = b.path("tests/test_fw_core.zig"),
        .target = target,
        .optimize = optimize,
    });
    const gfx_module = gfx_dep.module("fw_gfx");
    const box_module = box_dep.module("fw_box");
    const ui_module = ui_dep.module("fw_ui");
    const box_core_mod = box_dep.module("core");
    const ui_core_mod = ui_dep.module("core");

    const exported_widget = b.addModule("fw_widget", .{
        .root_source_file = b.path("src/fw_widget.zig"),
        .imports = &.{
            .{ .name = "debug", .module = exported_debug },
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_box_core", .module = box_core_mod },
            .{ .name = "fw_ui_core", .module = ui_core_mod },
        },
    });
    const exported_panel_paint = b.addModule("panel_paint", .{
        .root_source_file = b.path("src/panel_paint.zig"),
        .imports = &.{.{ .name = "fw_gfx", .module = gfx_module }},
    });
    _ = b.addModule("widget_paint_abi", .{
        .root_source_file = b.path("src/widget_paint.zig"),
    });
    _ = b.addModule("fw_widget_host", .{
        .root_source_file = b.path("src/host_package.zig"),
        .imports = &.{
            .{ .name = "fw_gfx", .module = gfx_module },
            .{ .name = "panel_paint", .module = exported_panel_paint },
            .{ .name = "box", .module = box_module },
            .{ .name = "ui", .module = ui_module },
            .{ .name = "fw_widget", .module = exported_widget },
        },
    });

    const debug_module = b.createModule(.{
        .root_source_file = b.path("src/widget_debug.zig"),
        .target = target,
        .optimize = optimize,
    });
    debug_module.addOptions("build_options", debug_build_options);

    const test_step = b.step("test", "Run Zig fw_widget tests");

    const pure_roots = [_][]const u8{
        "src/internal/paint.zig",
        "src/widget_paint.zig",
        "src/paint_ops.zig",
    };
    for (pure_roots) |root_path| {
        const mod = b.createModule(.{
            .root_source_file = b.path(root_path),
            .target = target,
            .optimize = optimize,
        });
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
    }

    const widget_roots = [_][]const u8{
        "src/widget_core.zig",
        "src/widget_label.zig",
        "src/widget_button.zig",
        "src/widget_toggle.zig",
        "src/widget_segmented.zig",
        "src/widget_progress_bar.zig",
        "src/widget_level_bar.zig",
        "src/widget_status_bar.zig",
        "src/widget_toolbar.zig",
        "src/widget_keyboard.zig",
        "src/widget_nav_bar.zig",
        "src/widget_reflow_view.zig",
        "src/widget_image.zig",
        "src/widget_image_widget.zig",
        "src/widget_list.zig",
    };
    for (widget_roots) |root_path| {
        const mod = b.createModule(.{
            .root_source_file = b.path(root_path),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "fw_core", .module = test_core_mod },
                .{ .name = "fw_box_core", .module = box_core_mod },
                .{ .name = "fw_ui_core", .module = ui_core_mod },
            },
        });
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
    }

    const panel_module = b.createModule(.{
        .root_source_file = b.path("src/widget_panel.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "fw_core", .module = test_core_mod },
            .{ .name = "fw_box_core", .module = box_core_mod },
            .{ .name = "fw_ui_core", .module = ui_core_mod },
            .{ .name = "debug", .module = debug_module },
        },
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = panel_module })).step);

    const host_render_abi_module = b.createModule(.{
        .root_source_file = b.path("src/fw_widget.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "fw_core", .module = test_core_mod },
            .{ .name = "fw_box_core", .module = box_core_mod },
            .{ .name = "fw_ui_core", .module = ui_core_mod },
            .{ .name = "debug", .module = debug_module },
        },
    });

    const host_paint_module = b.createModule(.{
        .root_source_file = b.path("src/host_paint.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_gfx", .module = gfx_module }},
    });
    const host_paint_test_module = b.createModule(.{
        .root_source_file = b.path("src/host_paint.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "fw_gfx", .module = gfx_module },
            .{ .name = "fw_widget", .module = host_render_abi_module },
        },
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = host_paint_test_module })).step);

    const panel_paint_module = b.createModule(.{
        .root_source_file = b.path("src/panel_paint.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_gfx", .module = gfx_module }},
    });
    const surface_paint_module = b.createModule(.{
        .root_source_file = b.path("src/host_surface_paint.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "fw_gfx", .module = gfx_module },
            .{ .name = "panel_paint", .module = panel_paint_module },
        },
    });
    const eink_paint_test_module = b.createModule(.{
        .root_source_file = b.path("src/eink_panel_paint.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "fw_gfx", .module = gfx_module },
            .{ .name = "panel_paint", .module = panel_paint_module },
            .{ .name = "surface_paint", .module = surface_paint_module },
            .{ .name = "fw_widget", .module = host_render_abi_module },
        },
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = eink_paint_test_module })).step);

    const host_pkg_module = b.createModule(.{
        .root_source_file = b.path("src/host_package.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "fw_gfx", .module = gfx_module },
            .{ .name = "panel_paint", .module = panel_paint_module },
            .{ .name = "box", .module = box_module },
            .{ .name = "ui", .module = ui_module },
            .{ .name = "fw_widget", .module = host_render_abi_module },
        },
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = host_pkg_module })).step);

    const host_render_test_module = b.createModule(.{
        .root_source_file = b.path("tests/host_render.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "host", .module = host_paint_module },
            .{ .name = "test_fw_core", .module = test_core_mod },
            .{ .name = "abi", .module = host_render_abi_module },
            .{ .name = "debug", .module = debug_module },
        },
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = host_render_test_module })).step);

    const icon_render_test_module = b.createModule(.{
        .root_source_file = b.path("tests/icon_render.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "host", .module = host_paint_module },
            .{ .name = "test_fw_core", .module = test_core_mod },
            .{ .name = "abi", .module = host_render_abi_module },
            .{ .name = "debug", .module = debug_module },
        },
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = icon_render_test_module })).step);

    const text_field_render_test_module = b.createModule(.{
        .root_source_file = b.path("tests/text_field_render.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "host", .module = host_paint_module },
            .{ .name = "test_fw_core", .module = test_core_mod },
            .{ .name = "abi", .module = host_render_abi_module },
        },
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = text_field_render_test_module })).step);

    const surface_render_test_module = b.createModule(.{
        .root_source_file = b.path("tests/surface_render.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "surface_paint", .module = surface_paint_module },
            .{ .name = "fw_gfx", .module = gfx_module },
            .{ .name = "test_fw_core", .module = test_core_mod },
            .{ .name = "abi", .module = host_render_abi_module },
        },
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = surface_render_test_module })).step);

    addArmLayoutCheck(b, test_step, gfx_module);
}

/// Compile the library for the cortex_m85 image target as part of `test`.
/// Host tests only build for 64-bit, so a C-layout assert that holds there
/// but not at 32 bits (RA8FW-913) would otherwise pass the gate and break
/// every ARM image that links fw_widget.
fn addArmLayoutCheck(b: *std.Build, test_step: *std.Build.Step, arm_gfx_mod: *std.Build.Module) void {
    const arm = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const arm_core_mod = b.dependency("fw_core", .{ .target = arm, .optimize = .small }).module("fw_core");
    const arm_box_core_mod = b.dependency("fw_box", .{ .target = arm, .optimize = .small }).module("core");
    const arm_ui_core_mod = b.dependency("fw_ui", .{ .target = arm, .optimize = .small }).module("core");
    const arm_library = b.addLibrary(.{
        .name = "fw_widget_arm_layout",
        .linkage = .static,
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/fw_widget.zig"),
            .target = arm,
            .optimize = .small,
            .imports = &.{
                .{ .name = "fw_core", .module = arm_core_mod },
                .{ .name = "fw_box_core", .module = arm_box_core_mod },
                .{ .name = "fw_ui_core", .module = arm_ui_core_mod },
            },
        }),
    });
    test_step.dependOn(&arm_library.step);

    const arm_panel_paint_mod = b.createModule(.{
        .root_source_file = b.path("src/panel_paint.zig"),
        .target = arm,
        .optimize = .small,
    });
    arm_panel_paint_mod.addImport("fw_gfx", arm_gfx_mod);
    const arm_eink_mod = b.createModule(.{
        .root_source_file = b.path("src/eink_panel_paint.zig"),
        .target = arm,
        .optimize = .small,
    });
    arm_eink_mod.addImport("fw_gfx", arm_gfx_mod);
    arm_eink_mod.addImport("panel_paint", arm_panel_paint_mod);
    const arm_eink_obj = b.addObject(.{
        .name = "fw_widget_eink_arm",
        .root_module = arm_eink_mod,
    });
    test_step.dependOn(&arm_eink_obj.step);
}
