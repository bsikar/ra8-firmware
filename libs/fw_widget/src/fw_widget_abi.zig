//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive root for `fw_widget`: lists every widget ABI membrane published
//! by this library while keeping each widget in its own single-purpose file.

/// The widget tree's shared published C types, mirrored once.
pub const types = @import("widget_abi_types.zig");

/// The module-private paint helpers of `src/fw_widget_internal.h`.
pub const paint = @import("widget_paint_abi.zig");

/// Shared Paint dispatch, text sizing, and capability helpers.
pub const ops = @import("paint_ops.zig");

/// The CPU greyscale-image renderer.
pub const image = @import("widget_image.zig");

/// The greyscale image leaf widget.
pub const image_widget = @import("widget_image_abi.zig");

/// Generated greyscale icon atlas and painter.
pub const icons = @import("widget_icons.zig");

/// The text-label leaf widget: `fw_widget_label_vtable` / `_init`.
pub const label = @import("widget_label_abi.zig");

/// The push-button leaf widget: `fw_widget_button_vtable` / `_init`.
pub const button = @import("widget_button_abi.zig");

/// The checkbox toggle leaf widget: `fw_widget_toggle_vtable` / `_init`.
pub const toggle = @import("widget_toggle_abi.zig");

/// The one-of-N segmented leaf widget: `fw_widget_segmented_vtable` / `_init`.
pub const segmented = @import("widget_segmented_abi.zig");

/// The progress-bar leaf widget: `fw_widget_progress_bar_vtable` / `_init`.
pub const progress_bar = @import("widget_progress_bar_abi.zig");

/// The signed 13-cell equalizer level bar.
pub const level_bar = @import("widget_level_bar_abi.zig");

/// The status-bar leaf widget: `fw_widget_status_bar_vtable` / `_init`.
pub const status_bar = @import("widget_status_bar_abi.zig");

/// The toolbar leaf widget: `fw_widget_toolbar_vtable` / `_init`.
pub const toolbar = @import("widget_toolbar_abi.zig");

/// The on-screen-keyboard leaf widget: `fw_widget_keyboard_vtable` / `_init`.
pub const keyboard = @import("widget_keyboard_abi.zig");

/// The caller-buffer-backed single-line text-entry leaf widget.
pub const text_field = @import("widget_text_field_abi.zig");

/// The navigation-strip leaf widget: `fw_widget_nav_bar_vtable` / `_init`.
pub const nav_bar = @import("widget_nav_bar_abi.zig");

/// The Previous/Next page-count leaf widget.
pub const pager = @import("widget_pager_abi.zig");

/// The container panel: `fw_widget_panel_vtable` / `_init` / `_compose`.
pub const panel = @import("widget_panel_abi.zig");

/// The reflowed-reading-body leaf widget: `fw_widget_reflow_view_vtable` /
/// `_init`.
pub const reflow_view = @import("widget_reflow_view_abi.zig");

/// The book-grid leaf widget: `fw_widget_book_grid_vtable` / `_init`.
pub const book = @import("widget_book_abi.zig");

/// The settings/list screen leaf widget.
pub const list = @import("widget_list_abi.zig");

/// The flat container ops: `fw_widget_layout_stack`, `_dispatch`,
/// `_invalidate`, `_damage`, `_render_dirty`.
pub const core = @import("widget_core_abi.zig");

// A `pub const` import is analysed only when something refers to it, and
// nothing in this archive does, so on their own the declarations above leave
// every membrane's `export fn` uncompiled and the archive empty. Referring to
// each one here is what makes its exports land in the library.
comptime {
    _ = types;
    _ = image;
    _ = image_widget;
    _ = icons;
    _ = paint;
    _ = label;
    _ = button;
    _ = toggle;
    _ = segmented;
    _ = progress_bar;
    _ = level_bar;
    _ = status_bar;
    _ = toolbar;
    _ = keyboard;
    _ = text_field;
    _ = nav_bar;
    _ = pager;
    _ = panel;
    _ = reflow_view;
    _ = book;
    _ = list;
    _ = core;
}
