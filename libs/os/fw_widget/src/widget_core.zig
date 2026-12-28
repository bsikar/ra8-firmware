//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exported API for the flat container ops of `fw_widget`: the core
//! every widget in this library dispatches through. Five published entry
//! points live here, `fw_widget_layout_stack`, `_dispatch`, `_invalidate`,
//! `_damage` and `_render_dirty`, and nothing else does.

const types = @import("widget_abi_types.zig");
const core_ops = @import("internal/core_ops.zig");

pub const Rect = core_ops.Rect;
pub const Widget = core_ops.Widget;
pub const Vtable = core_ops.Vtable;
pub const Event = core_ops.Event;
pub const EventKind = core_ops.EventKind;
pub const Refresh = core_ops.Refresh;
pub const err = core_ops.err;
pub const Axis = core_ops.Axis;
pub const limits = core_ops.limits;
pub const box = core_ops.box;
pub const Box = core_ops.Box;
pub const BoxTree = core_ops.BoxTree;
pub const RealSeams = core_ops.RealSeams;
pub const For = core_ops.For;
pub const rectEmpty = core_ops.rectEmpty;
pub const rectUnion = core_ops.rectUnion;
pub const visibleCount = core_ops.visibleCount;
pub const measuredExtent = core_ops.measuredExtent;

const tag = core_ops.tag;
const prod = core_ops.prod;

pub export fn fw_widget_layout_stack(
    widgets: ?[*]Widget,
    count: u16,
    frame: ?*const Rect,
    axis: Axis,
    gap: i16,
    pad: i16,
    box_scratch: ?[*]Box,
    box_cap: u16,
) callconv(.c) u16 {
    return prod.fw_widget_layout_stack(widgets, count, frame, axis, gap, pad, box_scratch, box_cap);
}

pub export fn fw_widget_dispatch(
    widgets: ?[*]Widget,
    count: u16,
    ev: ?*const Event,
    out_handled: ?*bool,
) callconv(.c) u16 {
    return prod.fw_widget_dispatch(widgets, count, ev, out_handled);
}

pub export fn fw_widget_invalidate(w: ?*Widget, refresh: Refresh) callconv(.c) u16 {
    const wg = w orelse return types.refuseNull(tag, "w must not be nullptr");
    return types.fw_widget_invalidate(wg, refresh);
}

/// `fw_widget_damage`: bounding rect, strongest refresh hint and count of the
/// visible dirty widgets.
pub export fn fw_widget_damage(
    widgets: ?[*]const Widget,
    count: u16,
    out_rect: ?*Rect,
    out_hint: ?*Refresh,
    out_count: ?*u16,
) callconv(.c) u16 {
    const rect = out_rect orelse return types.refuseNull(tag, "out_rect must not be nullptr");
    const hint_out = out_hint orelse return types.refuseNull(tag, "out_hint must not be nullptr");
    const count_out = out_count orelse
        return types.refuseNull(tag, "out_count must not be nullptr");
    if (count > 0 and widgets == null) return err.null_ptr;

    const wids: []const Widget = if (widgets) |p| p[0..count] else &.{};
    return core_ops.damageSlice(wids, rect, hint_out, count_out);
}

/// `fw_widget_render_dirty`: render every visible dirty widget, then clear
/// its dirty flag and refresh hint.
pub export fn fw_widget_render_dirty(widgets: ?[*]Widget, count: u16) callconv(.c) u16 {
    if (count > 0 and widgets == null) return err.null_ptr;

    const wids = widgets orelse return err.ok;
    return core_ops.renderDirtySlice(wids[0..count]);
}
