//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The widget tree's published C types, mirrored once for every leaf-widget
//! membrane in this archive: the widget instance, its vtable, the input event,
//! the refresh hint, and the two `ra8_err` values a bind guard answers with.
//!
//! Each concrete widget owns its own descriptor struct in its own file; what
//! lives here is only what all of them share, so porting the next translation
//! unit does not re-declare `fw_widget` a tenth time.

const std = @import("std");
const builtin = @import("builtin");
const fw_core = @import("fw_core");
const paint_abi = @import("widget_paint.zig");

/// Rectangle of the published ABI.
pub const Rect = paint_abi.Rect;
/// Alignment selector of the published ABI.
pub const Alignment = paint_abi.Alignment;
/// Pixel format selector of the published ABI.
pub const PixelFormat = paint_abi.PixelFormat;
/// Per-canvas capability descriptor of the published ABI.
pub const CanvasCaps = paint_abi.CanvasCaps;
/// Draw backend of the published ABI.
pub const Paint = paint_abi.Paint;

/// The `ra8_err` values these membranes answer with.
pub const err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const null_ptr: u16 = 0x504;
};

/// Test-only observer hook for unit tests that assert null-guard diagnostics.
/// Dead-code eliminated in all non-test builds.
pub const LogErrorObserver = *const fn ([]const u8, []const u8) void;
var test_log_error_observer: ?LogErrorObserver = null;

pub fn setTestLogErrorObserver(cb: ?LogErrorObserver) void {
    if (builtin.is_test) {
        test_log_error_observer = cb;
    }
}

/// `RA8_CHECK_NULL_PTR(ptr, s_tag, message)`: log under the caller's tag, then
/// answer null_ptr.
pub fn refuseNull(tag: [*:0]const u8, message: [*:0]const u8) u16 {
    if (builtin.is_test) {
        if (test_log_error_observer) |cb| cb(std.mem.span(tag), std.mem.span(message));
        return err.null_ptr;
    }
    fw_core.log.emitError(tag, message);
    return err.null_ptr;
}

/// E-ink-style refresh hint of the published ABI.
pub const Refresh = enum(u8) {
    none = 0,
    fast = 1,
    quality = 2,
};

/// Input event kind of the published ABI.
pub const EventKind = enum(u8) {
    touch = 0,
    button = 1,
};

/// Semantic action supplied by the keyboard model to an editable field.
pub const KeyAction = enum(u8) { character = 0, space = 1, backspace = 2, enter = 3, other = 4 };

/// One input event of the published ABI.
pub const Event = extern struct {
    kind: EventKind,
    reserved: u8,
    button_id: u16,
    x: i32,
    y: i32,
};

/// Behaviour table of the published ABI. Every member
/// is optional because a vtable leaves out whatever its widget does not do.
pub const Vtable = extern struct {
    measure: ?*const fn (
        w: *Widget,
        avail_w: i32,
        avail_h: i32,
        out_w: *i32,
        out_h: *i32,
    ) void,
    render: ?*const fn (w: *Widget) void,
    on_input: ?*const fn (w: *Widget, event: *const Event) bool,
};

/// Widget instance of the published ABI.
pub const Widget = extern struct {
    vt: ?*const Vtable = null,
    ctx: ?*anyopaque = null,
    rect: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    fixed: i16 = 0,
    flex: u16 = 0,
    action_id: u16 = 0,
    refresh: u8 = 0,
    visible: bool = false,
    dirty: bool = false,
};

/// Test-only observer hook for unit tests that assert invalidation counts/order.
/// Dead-code eliminated in all non-test builds.
pub const InvalidateObserver = *const fn (w: *Widget, refresh: Refresh) void;
pub var test_invalidate_observer: ?InvalidateObserver = null;

/// Mark `w` dirty and fold `refresh` upward in strength.
pub fn fw_widget_invalidate(w: *Widget, refresh: Refresh) u16 {
    if (builtin.is_test) {
        if (test_invalidate_observer) |obs| obs(w, refresh);
    }
    if (refresh == .none) return err.invalid_arg;
    w.dirty = true;
    const hint = @backingInt(refresh);
    if (hint > w.refresh) w.refresh = hint;
    return err.ok;
}

comptime {
    const ptr = @sizeOf(usize);

    if (@sizeOf(Event) != 12) @compileError("Event size");
    if (@alignOf(Event) != 4) @compileError("Event alignment");
    if (@offsetOf(Event, "kind") != 0) @compileError("Event kind offset");
    if (@offsetOf(Event, "button_id") != 2) @compileError("Event button_id offset");
    if (@offsetOf(Event, "x") != 4) @compileError("Event x offset");
    if (@offsetOf(Event, "y") != 8) @compileError("Event y offset");

    if (@sizeOf(EventKind) != 1) @compileError("EventKind width");
    if (@backingInt(EventKind.touch) != 0) @compileError("EventKind touch value");
    if (@backingInt(EventKind.button) != 1) @compileError("EventKind button value");

    if (@sizeOf(Refresh) != 1) @compileError("Refresh width");
    if (@backingInt(Refresh.fast) != 1) @compileError("Refresh fast value");
    if (@backingInt(Refresh.quality) != 2) @compileError("Refresh quality value");

    if (@sizeOf(Vtable) != 3 * ptr) @compileError("Vtable size");
    if (@offsetOf(Vtable, "measure") != 0) @compileError("Vtable measure offset");
    if (@offsetOf(Vtable, "render") != ptr) @compileError("Vtable render offset");
    if (@offsetOf(Vtable, "on_input") != 2 * ptr) @compileError("Vtable on_input offset");

    if (@alignOf(Widget) != @alignOf(usize)) @compileError("Widget alignment");
    if (@offsetOf(Widget, "vt") != 0) @compileError("Widget vt offset");
    if (@offsetOf(Widget, "ctx") != ptr) @compileError("Widget ctx offset");
    if (@offsetOf(Widget, "rect") != 2 * ptr) @compileError("Widget rect offset");
    if (@offsetOf(Widget, "fixed") != 2 * ptr + 16) @compileError("Widget fixed offset");
    if (@offsetOf(Widget, "flex") != 2 * ptr + 18) @compileError("Widget flex offset");
    if (@offsetOf(Widget, "action_id") != 2 * ptr + 20) @compileError("Widget action_id offset");
    if (@offsetOf(Widget, "refresh") != 2 * ptr + 22) @compileError("Widget refresh offset");
    if (@offsetOf(Widget, "visible") != 2 * ptr + 23) @compileError("Widget visible offset");
    if (@offsetOf(Widget, "dirty") != 2 * ptr + 24) @compileError("Widget dirty offset");
}
