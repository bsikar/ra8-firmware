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
        .imports = &.{ .{ .name = "debug", .module = exported_debug }, .{ .name = "fw_core", .module = core_mod }, .{ .name = "fw_box_core", .module = box_core_mod }, .{ .name = "fw_ui_core", .module = ui_core_mod } },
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

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/paint.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_module = b.createModule(.{
        .root_source_file = b.path("src/widget_paint.zig"),
        .target = target,
        .optimize = optimize,
    });

    const internal_test_module = b.createModule(.{
        .root_source_file = b.path("tests/internal.zig"),
        .target = target,
        .optimize = optimize,
    });
    internal_test_module.addImport("implementation", implementation_module);
    const internal_tests = b.addTest(.{ .root_module = internal_test_module });

    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("test_fw_core", test_core_mod);
    abi_test_module.addImport("abi", abi_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const label_module = b.createModule(.{
        .root_source_file = b.path("src/widget_label.zig"),
        .target = target,
        .optimize = optimize,
    });
    label_module.addImport("fw_core", test_core_mod);
    label_module.addImport("fw_box_core", box_core_mod);
    label_module.addImport("fw_ui_core", ui_core_mod);
    const label_test_module = b.createModule(.{
        .root_source_file = b.path("tests/label.zig"),
        .target = target,
        .optimize = optimize,
    });
    label_test_module.addImport("test_fw_core", test_core_mod);
    label_test_module.addImport("abi", label_module);
    const label_tests = b.addTest(.{ .root_module = label_test_module });

    const button_module = b.createModule(.{
        .root_source_file = b.path("src/widget_button.zig"),
        .target = target,
        .optimize = optimize,
    });
    button_module.addImport("fw_core", test_core_mod);
    button_module.addImport("fw_box_core", box_core_mod);
    button_module.addImport("fw_ui_core", ui_core_mod);
    const button_test_module = b.createModule(.{
        .root_source_file = b.path("tests/button.zig"),
        .target = target,
        .optimize = optimize,
    });
    button_test_module.addImport("test_fw_core", test_core_mod);
    button_test_module.addImport("abi", button_module);
    const button_tests = b.addTest(.{ .root_module = button_test_module });

    const host_paint_module = b.createModule(.{
        .root_source_file = b.path("src/host_paint.zig"),
        .target = target,
        .optimize = optimize,
    });
    const host_render_test_module = b.createModule(.{
        .root_source_file = b.path("tests/host_render.zig"),
        .target = target,
        .optimize = optimize,
    });
    host_paint_module.addImport("fw_gfx", gfx_module);
    host_render_test_module.addImport("host", host_paint_module);
    const host_render_abi_module = b.createModule(.{
        .root_source_file = b.path("src/fw_widget.zig"),
        .target = target,
        .optimize = optimize,
    });
    host_render_abi_module.addImport("fw_core", test_core_mod);
    host_render_abi_module.addImport("fw_box_core", box_core_mod);
    host_render_abi_module.addImport("fw_ui_core", ui_core_mod);
    host_render_abi_module.addImport("debug", debug_module);
    host_render_test_module.addImport("test_fw_core", test_core_mod);
    host_render_test_module.addImport("abi", host_render_abi_module);
    host_render_test_module.addImport("debug", debug_module);
    const host_render_tests = b.addTest(.{ .root_module = host_render_test_module });
    const icon_render_test_module = b.createModule(.{
        .root_source_file = b.path("tests/icon_render.zig"),
        .target = target,
        .optimize = optimize,
    });
    icon_render_test_module.addImport("host", host_paint_module);
    icon_render_test_module.addImport("test_fw_core", test_core_mod);
    icon_render_test_module.addImport("abi", host_render_abi_module);
    icon_render_test_module.addImport("debug", debug_module);
    const icon_render_tests = b.addTest(.{ .root_module = icon_render_test_module });
    const label_ui_size_render_test_module = b.createModule(.{
        .root_source_file = b.path("tests/label_ui_size_render.zig"),
        .target = target,
        .optimize = optimize,
    });
    label_ui_size_render_test_module.addImport("host", host_paint_module);
    label_ui_size_render_test_module.addImport("test_fw_core", test_core_mod);
    label_ui_size_render_test_module.addImport("abi", host_render_abi_module);
    const label_ui_size_render_tests = b.addTest(.{ .root_module = label_ui_size_render_test_module });
    const text_field_render_test_module = b.createModule(.{
        .root_source_file = b.path("tests/text_field_render.zig"),
        .target = target,
        .optimize = optimize,
    });
    text_field_render_test_module.addImport("host", host_paint_module);
    text_field_render_test_module.addImport("test_fw_core", test_core_mod);
    text_field_render_test_module.addImport("abi", host_render_abi_module);
    const text_field_render_tests = b.addTest(.{ .root_module = text_field_render_test_module });
    const panel_paint_module = b.createModule(.{
        .root_source_file = b.path("src/panel_paint.zig"),
        .target = target,
        .optimize = optimize,
    });
    panel_paint_module.addImport("fw_gfx", gfx_module);
    const surface_paint_module = b.createModule(.{
        .root_source_file = b.path("src/host_surface_paint.zig"),
        .target = target,
        .optimize = optimize,
    });
    surface_paint_module.addImport("fw_gfx", gfx_module);
    surface_paint_module.addImport("panel_paint", panel_paint_module);
    const eink_paint_module = b.createModule(.{
        .root_source_file = b.path("src/eink_panel_paint.zig"),
        .target = target,
        .optimize = optimize,
    });
    eink_paint_module.addImport("fw_gfx", gfx_module);
    eink_paint_module.addImport("panel_paint", panel_paint_module);
    const surface_render_test_module = b.createModule(.{
        .root_source_file = b.path("tests/surface_render.zig"),
        .target = target,
        .optimize = optimize,
    });
    surface_render_test_module.addImport("surface_paint", surface_paint_module);
    surface_render_test_module.addImport("fw_gfx", gfx_module);
    surface_render_test_module.addImport("test_fw_core", test_core_mod);
    surface_render_test_module.addImport("abi", host_render_abi_module);
    const surface_render_tests = b.addTest(.{ .root_module = surface_render_test_module });
    const eink_render_test_module = b.createModule(.{
        .root_source_file = b.path("tests/eink_render.zig"),
        .target = target,
        .optimize = optimize,
    });
    eink_render_test_module.addImport("eink_paint", eink_paint_module);
    eink_render_test_module.addImport("surface_paint", surface_paint_module);
    eink_render_test_module.addImport("fw_gfx", gfx_module);
    eink_render_test_module.addImport("test_fw_core", test_core_mod);
    eink_render_test_module.addImport("abi", host_render_abi_module);
    const eink_render_tests = b.addTest(.{ .root_module = eink_render_test_module });

    const host_pkg_module = b.createModule(.{
        .root_source_file = b.path("src/host_package.zig"),
        .target = target,
        .optimize = optimize,
    });
    host_pkg_module.addImport("fw_gfx", gfx_module);
    host_pkg_module.addImport("panel_paint", panel_paint_module);
    host_pkg_module.addImport("box", box_module);
    host_pkg_module.addImport("ui", ui_module);
    host_pkg_module.addImport("fw_widget", host_render_abi_module);
    const host_pkg_test_module = b.createModule(.{
        .root_source_file = b.path("tests/host_package.zig"),
        .target = target,
        .optimize = optimize,
    });
    host_pkg_test_module.addImport("host_pkg", host_pkg_module);
    const host_pkg_tests = b.addTest(.{ .root_module = host_pkg_test_module });
    const gfx_module_test_module = b.createModule(.{
        .root_source_file = b.path("tests/gfx_module.zig"),
        .target = target,
        .optimize = optimize,
    });
    gfx_module_test_module.addImport("fw_gfx", gfx_module);
    const gfx_module_tests = b.addTest(.{ .root_module = gfx_module_test_module });
    const toggle_module = b.createModule(.{
        .root_source_file = b.path("src/widget_toggle.zig"),
        .target = target,
        .optimize = optimize,
    });
    toggle_module.addImport("fw_core", test_core_mod);
    toggle_module.addImport("fw_box_core", box_core_mod);
    toggle_module.addImport("fw_ui_core", ui_core_mod);
    const toggle_test_module = b.createModule(.{
        .root_source_file = b.path("tests/toggle.zig"),
        .target = target,
        .optimize = optimize,
    });
    toggle_test_module.addImport("test_fw_core", test_core_mod);
    toggle_test_module.addImport("abi", toggle_module);
    const toggle_tests = b.addTest(.{ .root_module = toggle_test_module });

    const segmented_module = b.createModule(.{
        .root_source_file = b.path("src/widget_segmented.zig"),
        .target = target,
        .optimize = optimize,
    });
    segmented_module.addImport("fw_core", test_core_mod);
    segmented_module.addImport("fw_box_core", box_core_mod);
    segmented_module.addImport("fw_ui_core", ui_core_mod);
    const segmented_test_module = b.createModule(.{
        .root_source_file = b.path("tests/segmented.zig"),
        .target = target,
        .optimize = optimize,
    });
    segmented_test_module.addImport("test_fw_core", test_core_mod);
    segmented_test_module.addImport("abi", segmented_module);
    const segmented_tests = b.addTest(.{ .root_module = segmented_test_module });

    const progress_bar_module = b.createModule(.{
        .root_source_file = b.path("src/widget_progress_bar.zig"),
        .target = target,
        .optimize = optimize,
    });
    progress_bar_module.addImport("fw_core", test_core_mod);
    progress_bar_module.addImport("fw_box_core", box_core_mod);
    progress_bar_module.addImport("fw_ui_core", ui_core_mod);
    const progress_bar_test_module = b.createModule(.{
        .root_source_file = b.path("tests/progress_bar.zig"),
        .target = target,
        .optimize = optimize,
    });
    progress_bar_test_module.addImport("test_fw_core", test_core_mod);
    progress_bar_test_module.addImport("abi", progress_bar_module);
    const progress_bar_tests = b.addTest(.{ .root_module = progress_bar_test_module });

    const level_bar_module = b.createModule(.{
        .root_source_file = b.path("src/widget_level_bar.zig"),
        .target = target,
        .optimize = optimize,
    });
    level_bar_module.addImport("fw_core", test_core_mod);
    level_bar_module.addImport("fw_box_core", box_core_mod);
    level_bar_module.addImport("fw_ui_core", ui_core_mod);
    const level_bar_test_module = b.createModule(.{
        .root_source_file = b.path("tests/level_bar.zig"),
        .target = target,
        .optimize = optimize,
    });
    level_bar_test_module.addImport("test_fw_core", test_core_mod);
    level_bar_test_module.addImport("abi", level_bar_module);
    const level_bar_tests = b.addTest(.{ .root_module = level_bar_test_module });

    const status_bar_module = b.createModule(.{
        .root_source_file = b.path("src/widget_status_bar.zig"),
        .target = target,
        .optimize = optimize,
    });
    status_bar_module.addImport("fw_core", test_core_mod);
    status_bar_module.addImport("fw_box_core", box_core_mod);
    status_bar_module.addImport("fw_ui_core", ui_core_mod);
    const status_bar_test_module = b.createModule(.{
        .root_source_file = b.path("tests/status_bar.zig"),
        .target = target,
        .optimize = optimize,
    });
    status_bar_test_module.addImport("test_fw_core", test_core_mod);
    status_bar_test_module.addImport("abi", status_bar_module);
    const status_bar_tests = b.addTest(.{ .root_module = status_bar_test_module });

    const toolbar_module = b.createModule(.{
        .root_source_file = b.path("src/widget_toolbar.zig"),
        .target = target,
        .optimize = optimize,
    });
    toolbar_module.addImport("fw_core", test_core_mod);
    toolbar_module.addImport("fw_box_core", box_core_mod);
    toolbar_module.addImport("fw_ui_core", ui_core_mod);
    const toolbar_test_module = b.createModule(.{
        .root_source_file = b.path("tests/toolbar.zig"),
        .target = target,
        .optimize = optimize,
    });
    toolbar_test_module.addImport("test_fw_core", test_core_mod);
    toolbar_test_module.addImport("abi", toolbar_module);
    const toolbar_tests = b.addTest(.{ .root_module = toolbar_test_module });

    const keyboard_module = b.createModule(.{
        .root_source_file = b.path("src/widget_keyboard.zig"),
        .target = target,
        .optimize = optimize,
    });
    keyboard_module.addImport("fw_core", test_core_mod);
    keyboard_module.addImport("fw_box_core", box_core_mod);
    keyboard_module.addImport("fw_ui_core", ui_core_mod);
    const keyboard_test_module = b.createModule(.{
        .root_source_file = b.path("tests/keyboard.zig"),
        .target = target,
        .optimize = optimize,
    });
    keyboard_test_module.addImport("test_fw_core", test_core_mod);
    keyboard_test_module.addImport("abi", keyboard_module);
    const keyboard_tests = b.addTest(.{ .root_module = keyboard_test_module });

    const nav_bar_module = b.createModule(.{
        .root_source_file = b.path("src/widget_nav_bar.zig"),
        .target = target,
        .optimize = optimize,
    });
    nav_bar_module.addImport("fw_core", test_core_mod);
    nav_bar_module.addImport("fw_box_core", box_core_mod);
    nav_bar_module.addImport("fw_ui_core", ui_core_mod);
    const nav_bar_test_module = b.createModule(.{
        .root_source_file = b.path("tests/nav_bar.zig"),
        .target = target,
        .optimize = optimize,
    });
    nav_bar_test_module.addImport("test_fw_core", test_core_mod);
    nav_bar_test_module.addImport("abi", nav_bar_module);
    const nav_bar_tests = b.addTest(.{ .root_module = nav_bar_test_module });

    const panel_module = b.createModule(.{
        .root_source_file = b.path("src/widget_panel.zig"),
        .target = target,
        .optimize = optimize,
    });
    panel_module.addImport("fw_core", test_core_mod);
    panel_module.addImport("fw_box_core", box_core_mod);
    panel_module.addImport("fw_ui_core", ui_core_mod);
    if (optimize == .debug) panel_module.addImport("debug", debug_module);
    const panel_test_module = b.createModule(.{
        .root_source_file = b.path("tests/panel.zig"),
        .target = target,
        .optimize = optimize,
    });
    panel_test_module.addImport("test_fw_core", test_core_mod);
    panel_test_module.addImport("abi", panel_module);
    panel_test_module.addImport("debug", debug_module);
    const panel_tests = b.addTest(.{ .root_module = panel_test_module });

    const reflow_view_module = b.createModule(.{
        .root_source_file = b.path("src/widget_reflow_view.zig"),
        .target = target,
        .optimize = optimize,
    });
    reflow_view_module.addImport("fw_core", test_core_mod);
    reflow_view_module.addImport("fw_box_core", box_core_mod);
    reflow_view_module.addImport("fw_ui_core", ui_core_mod);
    const reflow_view_test_module = b.createModule(.{
        .root_source_file = b.path("tests/reflow_view.zig"),
        .target = target,
        .optimize = optimize,
    });
    reflow_view_test_module.addImport("test_fw_core", test_core_mod);
    reflow_view_test_module.addImport("abi", reflow_view_module);
    const reflow_view_tests = b.addTest(.{ .root_module = reflow_view_test_module });

    const pager_module = b.createModule(.{
        .root_source_file = b.path("src/widget_pager.zig"),
        .target = target,
        .optimize = optimize,
    });
    pager_module.addImport("fw_core", test_core_mod);
    pager_module.addImport("fw_box_core", box_core_mod);
    pager_module.addImport("fw_ui_core", ui_core_mod);
    const pager_test_module = b.createModule(.{
        .root_source_file = b.path("tests/pager.zig"),
        .target = target,
        .optimize = optimize,
    });
    pager_module.addImport("debug", debug_module);
    pager_test_module.addImport("test_fw_core", test_core_mod);
    pager_test_module.addImport("abi", pager_module);

    const core_module = b.createModule(.{
        .root_source_file = b.path("src/widget_core.zig"),
        .target = target,
        .optimize = optimize,
    });
    core_module.addImport("fw_core", test_core_mod);
    core_module.addImport("fw_box_core", box_core_mod);
    core_module.addImport("fw_ui_core", ui_core_mod);
    const core_test_module = b.createModule(.{
        .root_source_file = b.path("tests/core.zig"),
        .target = target,
        .optimize = optimize,
    });
    core_test_module.addImport("test_fw_core", test_core_mod);
    core_test_module.addImport("abi", core_module);
    const core_tests = b.addTest(.{ .root_module = core_test_module });
    const pager_tests = b.addTest(.{ .root_module = pager_test_module });

    const image_module = b.createModule(.{
        .root_source_file = b.path("src/widget_image.zig"),
        .target = target,
        .optimize = optimize,
    });
    image_module.addImport("fw_core", test_core_mod);
    image_module.addImport("fw_box_core", box_core_mod);
    image_module.addImport("fw_ui_core", ui_core_mod);
    const image_test_module = b.createModule(.{
        .root_source_file = b.path("tests/image.zig"),
        .target = target,
        .optimize = optimize,
    });
    image_test_module.addImport("image", image_module);
    const image_tests = b.addTest(.{ .root_module = image_test_module });
    const paint_ops_test_module = b.createModule(.{
        .root_source_file = b.path("tests/paint_ops.zig"),
        .target = target,
        .optimize = optimize,
    });
    paint_ops_test_module.addImport("ops", b.createModule(.{
        .root_source_file = b.path("src/paint_ops.zig"),
        .target = target,
        .optimize = optimize,
    }));
    const paint_ops_tests = b.addTest(.{ .root_module = paint_ops_test_module });

    const image_widget_module = b.createModule(.{
        .root_source_file = b.path("src/widget_image_widget.zig"),
        .target = target,
        .optimize = optimize,
    });
    image_widget_module.addImport("fw_core", test_core_mod);
    image_widget_module.addImport("fw_box_core", box_core_mod);
    image_widget_module.addImport("fw_ui_core", ui_core_mod);
    const image_widget_test_module = b.createModule(.{
        .root_source_file = b.path("tests/image_widget.zig"),
        .target = target,
        .optimize = optimize,
    });
    image_widget_test_module.addImport("test_fw_core", test_core_mod);
    image_widget_test_module.addImport("abi", image_widget_module);
    const image_widget_tests = b.addTest(.{ .root_module = image_widget_test_module });

    const book_module = b.createModule(.{
        .root_source_file = b.path("src/widget_book.zig"),
        .target = target,
        .optimize = optimize,
    });
    book_module.addImport("fw_core", test_core_mod);
    book_module.addImport("fw_box_core", box_core_mod);
    book_module.addImport("fw_ui_core", ui_core_mod);
    const book_test_module = b.createModule(.{
        .root_source_file = b.path("tests/book.zig"),
        .target = target,
        .optimize = optimize,
    });
    book_test_module.addImport("test_fw_core", test_core_mod);
    book_test_module.addImport("abi", book_module);
    const book_tests = b.addTest(.{ .root_module = book_test_module });

    const run_host_render_tests = b.addRunArtifact(host_render_tests);
    const list_module = b.createModule(.{
        .root_source_file = b.path("src/widget_list.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "fw_core", .module = test_core_mod },
            .{ .name = "fw_box_core", .module = box_core_mod },
            .{ .name = "fw_ui_core", .module = ui_core_mod },
        },
    });
    const list_test_module = b.createModule(.{ .root_source_file = b.path("tests/list.zig"), .target = target, .optimize = optimize });
    list_test_module.addImport("test_fw_core", test_core_mod);
    list_test_module.addImport("abi", list_module);
    const list_tests = b.addTest(.{ .root_module = list_test_module });

    const run_image_widget_tests = b.addRunArtifact(image_widget_tests);
    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const run_label_tests = b.addRunArtifact(label_tests);
    const run_button_tests = b.addRunArtifact(button_tests);
    const run_toggle_tests = b.addRunArtifact(toggle_tests);
    const run_segmented_tests = b.addRunArtifact(segmented_tests);
    const run_progress_bar_tests = b.addRunArtifact(progress_bar_tests);
    const run_level_bar_tests = b.addRunArtifact(level_bar_tests);
    const run_status_bar_tests = b.addRunArtifact(status_bar_tests);
    const run_toolbar_tests = b.addRunArtifact(toolbar_tests);
    const run_keyboard_tests = b.addRunArtifact(keyboard_tests);
    const run_nav_bar_tests = b.addRunArtifact(nav_bar_tests);
    const run_panel_tests = b.addRunArtifact(panel_tests);
    const run_reflow_view_tests = b.addRunArtifact(reflow_view_tests);
    const run_book_tests = b.addRunArtifact(book_tests);
    const run_image_tests = b.addRunArtifact(image_tests);
    const run_list_tests = b.addRunArtifact(list_tests);
    const run_core_tests = b.addRunArtifact(core_tests);
    const run_pager_tests = b.addRunArtifact(pager_tests);
    const test_step = b.step("test", "Run Zig fw_widget tests");
    test_step.dependOn(&run_host_render_tests.step);
    test_step.dependOn(&b.addRunArtifact(icon_render_tests).step);
    test_step.dependOn(&b.addRunArtifact(label_ui_size_render_tests).step);
    test_step.dependOn(&b.addRunArtifact(text_field_render_tests).step);
    test_step.dependOn(&b.addRunArtifact(gfx_module_tests).step);
    test_step.dependOn(&b.addRunArtifact(surface_render_tests).step);
    test_step.dependOn(&b.addRunArtifact(eink_render_tests).step);
    test_step.dependOn(&b.addRunArtifact(host_pkg_tests).step);
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_image_widget_tests.step);
    test_step.dependOn(&run_abi_tests.step);
    test_step.dependOn(&run_label_tests.step);
    test_step.dependOn(&run_button_tests.step);
    test_step.dependOn(&run_toggle_tests.step);
    test_step.dependOn(&run_segmented_tests.step);
    test_step.dependOn(&run_progress_bar_tests.step);
    test_step.dependOn(&run_status_bar_tests.step);
    test_step.dependOn(&run_level_bar_tests.step);
    test_step.dependOn(&run_toolbar_tests.step);
    test_step.dependOn(&run_keyboard_tests.step);
    test_step.dependOn(&run_nav_bar_tests.step);
    test_step.dependOn(&run_panel_tests.step);
    test_step.dependOn(&run_reflow_view_tests.step);
    test_step.dependOn(&run_book_tests.step);
    test_step.dependOn(&run_image_tests.step);
    test_step.dependOn(&b.addRunArtifact(paint_ops_tests).step);
    test_step.dependOn(&run_list_tests.step);
    test_step.dependOn(&run_core_tests.step);
    test_step.dependOn(&run_pager_tests.step);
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
